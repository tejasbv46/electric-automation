'use strict';

const crypto = require('node:crypto');
const net = require('node:net');

/**
 * Simple TTL + max-entry LRU cache to bound memory on the Node proxy.
 */
class TtlLruCache {
  constructor({ maxEntries = 500, defaultTtlMs = 30000 } = {}) {
    this.maxEntries = maxEntries;
    this.defaultTtlMs = defaultTtlMs;
    this.map = new Map();
  }

  get(key) {
    const entry = this.map.get(key);
    if (!entry) return null;
    if (Date.now() > entry.expiresAt) {
      this.map.delete(key);
      return null;
    }
    // Refresh recency
    this.map.delete(key);
    this.map.set(key, entry);
    return entry.value;
  }

  set(key, value, ttlMs = this.defaultTtlMs) {
    if (this.map.has(key)) {
      this.map.delete(key);
    } else if (this.map.size >= this.maxEntries) {
      const oldestKey = this.map.keys().next().value;
      if (oldestKey !== undefined) this.map.delete(oldestKey);
    }
    this.map.set(key, {
      value,
      expiresAt: Date.now() + Math.max(1000, ttlMs),
    });
  }

  clear() {
    this.map.clear();
  }
}

/**
 * Rejects localhost, private/link-local IPv4/IPv6 addresses, and embedded credentials.
 */
function isPublicHostname(hostname) {
  const host = String(hostname || '').trim().toLowerCase();
  if (!host) return false;
  if (
    host === 'localhost' ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    host.endsWith('.localhost')
  ) {
    return false;
  }
  const ipVersion = net.isIP(host.replace(/^\[|\]$/g, ''));
  if (ipVersion === 4) {
    const parts = host.split('.').map(Number);
    if (parts[0] === 10 || parts[0] === 127 || parts[0] === 0) return false;
    if (parts[0] === 169 && parts[1] === 254) return false;
    if (parts[0] === 192 && parts[1] === 168) return false;
    if (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31) return false;
    if (parts[0] === 100 && parts[1] >= 64 && parts[1] <= 127) return false;
  } else if (ipVersion === 6) {
    const clean = host.replace(/^\[|\]$/g, '');
    if (
      clean === '::1' ||
      clean === '::' ||
      clean.startsWith('fe80:') ||
      clean.startsWith('fc') ||
      clean.startsWith('fd')
    ) {
      return false;
    }
  }
  return true;
}

/**
 * Validate and normalize an upstream camera URL against a pinned origin prefix.
 * Prevents catalog payloads from injecting credentials or steering requests to another host.
 */
function pinnedCameraUrl(rawUrl, expectedOriginPrefix) {
  const raw = String(rawUrl || '').trim();
  const prefix = String(expectedOriginPrefix || '').trim();
  if (!raw || !prefix) return '';
  let parsed;
  let expected;
  try {
    parsed = new URL(raw);
    expected = new URL(prefix);
  } catch {
    return '';
  }
  if (parsed.protocol !== expected.protocol) return '';
  if (parsed.username || parsed.password) return '';
  if (parsed.hostname.toLowerCase() !== expected.hostname.toLowerCase()) return '';
  if (parsed.port !== expected.port) return '';
  if (!isPublicHostname(parsed.hostname)) return '';
  if (!parsed.href.startsWith(prefix)) return '';
  return parsed.href;
}

/**
 * Validate a public HTTP/HTTPS URL (no credentials, no loopback/private IPs).
 */
function validatePublicHttpUrl(rawUrl, { allowHttp = false } = {}) {
  let parsed;
  try {
    parsed = new URL(String(rawUrl || '').trim());
  } catch {
    return '';
  }
  if (parsed.protocol !== 'https:' && !(allowHttp && parsed.protocol === 'http:')) {
    return '';
  }
  if (parsed.username || parsed.password) return '';
  if (!isPublicHostname(parsed.hostname)) return '';
  return parsed.href;
}

/**
 * Safely cancel an unread fetch response body so sockets are not leaked.
 */
async function safeCancelBody(resp) {
  try {
    await resp?.body?.cancel();
  } catch {
    // ignore cleanup failure
  }
}

/**
 * Read a fetch response up to maxBytes to prevent memory exhaustion.
 */
async function readResponseBytesCapped(resp, maxBytes) {
  const lenHeader = Number(resp.headers.get('content-length'));
  if (Number.isFinite(lenHeader) && lenHeader > maxBytes) {
    await safeCancelBody(resp);
    throw new Error(`Upstream body exceeds cap (${lenHeader} > ${maxBytes})`);
  }
  if (!resp.body) {
    const ab = await resp.arrayBuffer();
    const buf = Buffer.from(ab);
    if (buf.byteLength > maxBytes) {
      throw new Error(`Upstream body exceeds cap (${buf.byteLength} > ${maxBytes})`);
    }
    return buf;
  }
  const reader = resp.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value && value.byteLength > 0) {
        total += value.byteLength;
        if (total > maxBytes) {
          await reader.cancel().catch(() => {});
          throw new Error(`Upstream body exceeds cap (> ${maxBytes})`);
        }
        chunks.push(Buffer.from(value));
      }
    }
  } finally {
    try {
      reader.releaseLock();
    } catch {
      // ignore
    }
  }
  return Buffer.concat(chunks, total);
}

async function readResponseTextCapped(resp, maxBytes) {
  const buf = await readResponseBytesCapped(resp, maxBytes);
  return buf.toString('utf8');
}

async function readResponseJsonCapped(resp, maxBytes) {
  const text = await readResponseTextCapped(resp, maxBytes);
  return JSON.parse(text);
}

/**
 * Fetch an upstream resource while guarding against cross-origin or downgrade redirects (SSRF defense).
 */
async function fetchPinned(urlStr, options = {}) {
  const {
    allowedHosts = null,
    allowSameHostRedirects = 2,
    timeoutMs = 12000,
    headers = {},
    method = 'GET',
  } = options;

  let current = new URL(urlStr);
  if (!isPublicHostname(current.hostname)) {
    throw new Error('Blocked non-public host');
  }
  if (allowedHosts && !allowedHosts.has(current.hostname.toLowerCase())) {
    throw new Error(`Host not in allowlist: ${current.hostname}`);
  }

  for (let hop = 0; hop <= allowSameHostRedirects; hop += 1) {
    const resp = await fetch(current.href, {
      method,
      headers,
      redirect: 'manual',
      signal: AbortSignal.timeout(timeoutMs),
    });

    if (resp.status >= 300 && resp.status < 400) {
      const loc = resp.headers.get('location');
      await safeCancelBody(resp);
      if (!loc || hop === allowSameHostRedirects) {
        throw new Error(`Redirect blocked (${resp.status})`);
      }
      const next = new URL(loc, current.href);
      // Never allow protocol downgrade or crossing to unapproved hosts
      if (current.protocol === 'https:' && next.protocol !== 'https:') {
        throw new Error('Blocked HTTPS->HTTP downgrade redirect');
      }
      if (!isPublicHostname(next.hostname)) {
        throw new Error('Blocked redirect to non-public host');
      }
      const sameHost = next.hostname.toLowerCase() === current.hostname.toLowerCase();
      const inAllowlist =
        allowedHosts && allowedHosts.has(next.hostname.toLowerCase());
      if (!sameHost && !inAllowlist) {
        throw new Error(`Blocked cross-host redirect to ${next.hostname}`);
      }
      if (next.username || next.password) {
        throw new Error('Blocked redirect containing credentials');
      }
      current = next;
      continue;
    }

    return { response: resp, finalUrl: current.href };
  }
  throw new Error('Too many redirects');
}

/**
 * Sliding-window per-IP rate limiter middleware for Express.
 */
function createRateLimiter({ windowMs = 60000, maxRequests = 120 } = {}) {
  const hits = new Map();
  return function rateLimitMiddleware(req, res, next) {
    const now = Date.now();
    const ip = req.ip || req.socket?.remoteAddress || 'local';
    let bucket = hits.get(ip);
    if (!bucket || now >= bucket.resetAt) {
      bucket = { count: 0, resetAt: now + windowMs };
      hits.set(ip, bucket);
    }
    bucket.count += 1;
    res.setHeader('X-RateLimit-Limit', String(maxRequests));
    res.setHeader(
      'X-RateLimit-Remaining',
      String(Math.max(0, maxRequests - bucket.count)),
    );
    if (bucket.count > maxRequests) {
      return res.status(429).json({
        error: 'Rate limit exceeded. Please slow down camera requests.',
      });
    }
    return next();
  };
}

function stableShortToken(input) {
  return crypto.createHash('sha256').update(String(input)).digest('base64url').slice(0, 20);
}

module.exports = {
  TtlLruCache,
  isPublicHostname,
  pinnedCameraUrl,
  validatePublicHttpUrl,
  safeCancelBody,
  readResponseBytesCapped,
  readResponseTextCapped,
  readResponseJsonCapped,
  fetchPinned,
  createRateLimiter,
  stableShortToken,
};
