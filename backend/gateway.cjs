'use strict';

const express = require('express');
const WebSocket = require('ws');
const dgram = require('dgram');
const http = require('http');
const https = require('https');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const net = require('net');
const { execFile } = require('child_process');
const { discoverSsdp, discoverMdns } = require('./gateway/ssdp-mdns.cjs');
const { GoogleTvSessionManager } = require('./gateway/googletv-remote.cjs');

const DEFAULT_KEY_FILE = path.join(process.cwd(), '.elly-gateway-keys.json');
const DEFAULT_AUTH_FILE = path.join(process.cwd(), '.elly-gateway-auth.json');

function writePrivateJson(filePath, data) {
  fs.writeFileSync(filePath, JSON.stringify(data, null, 2), { mode: 0o600 });
  try { fs.chmodSync(filePath, 0o600); } catch {}
}

function tightenFilePermissions(filePath) {
  try {
    if (fs.existsSync(filePath)) fs.chmodSync(filePath, 0o600);
  } catch {}
}

function loadOrCreateAuthPin(authFile, explicitToken) {
  if (explicitToken) return String(explicitToken).trim();
  if (process.env.ELLY_GATEWAY_TOKEN) return String(process.env.ELLY_GATEWAY_TOKEN).trim();
  if (authFile && fs.existsSync(authFile)) {
    tightenFilePermissions(authFile);
    try {
      const parsed = JSON.parse(fs.readFileSync(authFile, 'utf8'));
      if (parsed?.pin) return String(parsed.pin);
    } catch {}
  }
  const pin = String(crypto.randomInt(100000, 999999));
  if (authFile) {
    try {
      writePrivateJson(authFile, { pin, createdAt: new Date().toISOString() });
    } catch {}
  }
  return pin;
}

function isLoopbackAddress(remoteAddress) {
  const addr = String(remoteAddress || '');
  return addr === '127.0.0.1' || addr === '::1' || addr === '::ffff:127.0.0.1';
}

function safeTokenEquals(a, b) {
  const bufA = Buffer.from(String(a || ''), 'utf8');
  const bufB = Buffer.from(String(b || ''), 'utf8');
  if (bufA.length === 0 || bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function isPrivateOrLocalHost(hostname) {
  if (!hostname) return false;
  if (hostname === 'localhost' || hostname === '127.0.0.1' || hostname === '::1') return true;
  if (hostname.endsWith('.local')) return true;
  if (!net.isIPv4(hostname)) return false;
  if (/^10\./.test(hostname)) return true;
  if (/^192\.168\./.test(hostname)) return true;
  const m = hostname.match(/^172\.(\d{1,3})\./);
  if (m) {
    const oct = parseInt(m[1], 10);
    if (oct >= 16 && oct <= 31) return true;
  }
  return false;
}

function lookupArpMac(ip) {
  return new Promise((resolve) => {
    if (!net.isIPv4(ip) || !isPrivateOrLocalHost(ip)) return resolve(null);
    const args = process.platform === 'win32' ? ['-a', ip] : ['-n', ip];
    execFile('arp', args, { timeout: 2000 }, (err, stdout) => {
      if (err || !stdout) return resolve(null);
      const line = String(stdout).split(/\r?\n/).find((l) => l.includes(ip));
      if (!line) return resolve(null);
      const m = line.match(/([0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}/);
      return resolve(m ? m[0].replace(/-/g, ':').toUpperCase() : null);
    });
  });
}

function lgRequestPromise(client, uri, payload) {
  return new Promise((resolve, reject) => {
    const cb = (err, res) => (err ? reject(err) : resolve(res));
    if (payload !== undefined) client.request(uri, payload, cb);
    else client.request(uri, cb);
  });
}

class GatewayStore {
  constructor(filePath = DEFAULT_KEY_FILE) {
    this.filePath = filePath;
    this.data = { lg: {}, samsung: {}, googletv: {} };
    this.load();
  }

  load() {
    if (fs.existsSync(this.filePath)) {
      tightenFilePermissions(this.filePath);
      try {
        const parsed = JSON.parse(fs.readFileSync(this.filePath, 'utf8'));
        this.data = {
          lg: parsed.lg || {},
          samsung: parsed.samsung || {},
          googletv: parsed.googletv || {},
        };
      } catch {}
    }
  }

  save() {
    try { writePrivateJson(this.filePath, this.data); } catch {}
  }

  getLgKey(ip) { return this.data.lg[ip] || null; }
  setLgKey(ip, key) { this.data.lg[ip] = key; this.save(); }
  getSamsungToken(ip) { return this.data.samsung[ip] || null; }
  setSamsungToken(ip, token) { this.data.samsung[ip] = token; this.save(); }
  getGoogleTvIdentity(ip) { return this.data.googletv[ip]?.identity || null; }
  setGoogleTvIdentity(ip, identity) {
    this.data.googletv[ip] = { ...(this.data.googletv[ip] || {}), identity };
    this.save();
  }
  isGoogleTvPaired(ip) { return Boolean(this.data.googletv[ip]?.paired); }
  setGoogleTvPaired(ip, paired) {
    this.data.googletv[ip] = { ...(this.data.googletv[ip] || {}), paired };
    this.save();
  }
}

function sendWakeOnLanPacket(macAddress, ipAddress) {
  return new Promise((resolve, reject) => {
    const clean = String(macAddress || '').replace(/[^a-fA-F0-9]/g, '');
    if (clean.length !== 12) {
      return reject(new Error('Invalid MAC address (expected 12 hex characters).'));
    }
    const macBuf = Buffer.from(clean, 'hex');
    const magic = Buffer.alloc(6 + 16 * 6, 0xff);
    for (let i = 0; i < 16; i++) macBuf.copy(magic, 6 + i * 6);

    const targets = ['255.255.255.255'];
    if (ipAddress) {
      if (!isPrivateOrLocalHost(ipAddress)) {
        return reject(new Error(`Blocked non-LAN host: ${ipAddress}`));
      }
      if (/^(\d{1,3}\.){3}\d{1,3}$/.test(ipAddress)) {
        const parts = ipAddress.split('.');
        targets.unshift(`${parts[0]}.${parts[1]}.${parts[2]}.255`);
      }
    }

    const socket = dgram.createSocket('udp4');
    socket.on('error', (err) => {
      try { socket.close(); } catch {}
      reject(err);
    });
    socket.bind(0, () => {
      socket.setBroadcast(true);
      let pending = targets.length;
      for (const target of targets) {
        socket.send(magic, 0, magic.length, 9, target, () => {
          pending -= 1;
          if (pending <= 0) {
            try { socket.close(); } catch {}
            resolve(true);
          }
        });
      }
    });
  });
}

function httpRequest({ url, method = 'GET', headers = {}, body, insecureTls = false, timeoutMs = 4000 }) {
  return new Promise((resolve, reject) => {
    const parsed = new URL(url);
    if (!isPrivateOrLocalHost(parsed.hostname)) {
      return reject(new Error(`Blocked non-LAN host: ${parsed.hostname}`));
    }
    const mod = parsed.protocol === 'https:' ? https : http;
    const req = mod.request(
      parsed,
      {
        method,
        headers,
        timeout: timeoutMs,
        ...(parsed.protocol === 'https:' && insecureTls ? { rejectUnauthorized: false } : {}),
      },
      (res) => {
        let data = '';
        res.on('data', (chunk) => { data += chunk.toString('utf8'); });
        res.on('end', () => resolve({ status: res.statusCode || 500, body: data }));
      },
    );
    req.on('error', reject);
    req.on('timeout', () => req.destroy(new Error('LAN HTTP proxy timeout')));
    if (body !== undefined && body !== null) {
      req.write(typeof body === 'string' ? body : JSON.stringify(body));
    }
    req.end();
  });
}

function sendSamsungWsPayload({ ip, port, payload, token, store }) {
  return new Promise((resolve) => {
    const appName = Buffer.from('ELLY Home Intelligence').toString('base64');
    const savedToken = token || store.getSamsungToken(ip);
    const tryPorts = port
      ? [`wss://${ip}:${port}/api/v2/channels/samsung.remote.control?name=${appName}${savedToken ? `&token=${encodeURIComponent(savedToken)}` : ''}`]
      : [
          `wss://${ip}:8002/api/v2/channels/samsung.remote.control?name=${appName}${savedToken ? `&token=${encodeURIComponent(savedToken)}` : ''}`,
          `ws://${ip}:8001/api/v2/channels/samsung.remote.control?name=${appName}`,
        ];

    const attempt = (idx) => {
      if (idx >= tryPorts.length) return resolve({ ok: false, error: 'Samsung TV unreachable on 8002/8001' });
      const ws = new WebSocket(tryPorts[idx], { rejectUnauthorized: false });
      let done = false;
      const finish = (result) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        try { ws.close(); } catch {}
        resolve(result);
      };
      const timer = setTimeout(() => finish({ ok: false, error: 'Samsung WS timeout' }), 4500);
      const dispatchPayload = () => ws.send(JSON.stringify(payload));

      ws.on('open', () => {
        if (savedToken || idx === 1) {
          dispatchPayload();
          setTimeout(() => finish({ ok: true }), 250);
        }
      });
      ws.on('message', (raw) => {
        try {
          const msg = JSON.parse(raw.toString('utf8'));
          if (msg.event === 'ms.channel.connect') {
            if (msg.data?.token) store.setSamsungToken(ip, msg.data.token);
            if (!savedToken && idx === 0) {
              dispatchPayload();
              setTimeout(() => finish({ ok: true, token: msg.data?.token }), 250);
            }
          } else if (msg.event === 'ms.channel.unauthorized') {
            finish({ ok: false, error: 'Samsung TV pairing denied by user on TV.' });
          } else if (msg.event === 'ms.channel.timeOut') {
            finish({ ok: false, error: 'Samsung TV pairing prompt timed out. Try again.' });
          }
        } catch {}
      });
      ws.on('error', () => {
        if (!done) {
          clearTimeout(timer);
          done = true;
          attempt(idx + 1);
        }
      });
    };
    attempt(0);
  });
}

async function verifyCandidate(dev) {
  const ip = dev.ipAddress;
  const get = async (port, reqPath, method = 'GET', body, headers) => {
    try {
      return await httpRequest({ url: `http://${ip}:${port}${reqPath}`, method, body, headers, timeoutMs: 2500 });
    } catch {
      return null;
    }
  };
  if (dev.brand === 'roku') {
    const r = await get(8060, '/query/device-info');
    return Boolean(r && r.status === 200 && r.body.includes('<device-info'));
  }
  if (dev.brand === 'samsung') {
    const r = await get(8001, '/api/v2/');
    if (!r || r.status !== 200) return false;
    try { return /tv/i.test(String(JSON.parse(r.body)?.device?.type || '')); } catch { return false; }
  }
  if (dev.brand === 'sony') {
    const r = await get(
      80,
      '/sony/system',
      'POST',
      JSON.stringify({ method: 'getInterfaceInformation', id: 1, params: [], version: '1.0' }),
      { 'Content-Type': 'application/json' },
    );
    if (!r || r.status !== 200) return false;
    try { return /tv/i.test(String(JSON.parse(r.body)?.result?.[0]?.productCategory || '')); } catch { return false; }
  }
  if (dev.brand === 'panasonic') {
    const r = await get(55000, '/nrc/sdd_0000.xml');
    return Boolean(r && r.status === 200);
  }
  return null;
}

function createGatewayRouter({
  keyFile = DEFAULT_KEY_FILE,
  authFile = DEFAULT_AUTH_FILE,
  authToken,
  requireAuthOnLoopback = false,
  pinMaxAttempts = 5,
  pinLockoutMs = 60_000,
} = {}) {
  const router = express.Router();
  const createLgtv = require('lgtv2');
  const store = new GatewayStore(keyFile);
  const gatewayPin = loadOrCreateAuthPin(authFile, authToken);
  const pinFailures = new Map();
  const pinCleanupTimer = setInterval(() => {
    const now = Date.now();
    for (const [ip, entry] of pinFailures.entries()) {
      if (entry.lockedUntil <= now && now - (entry.lastAttemptAt || 0) > 10 * 60_000) {
        pinFailures.delete(ip);
      }
    }
  }, 5 * 60_000);
  pinCleanupTimer.unref?.();

  const googleTv = new GoogleTvSessionManager(store);
  const lgConnections = new Map();
  const lgMuteState = new Map();
  const lgInputState = new Map();
  const vizioChallenges = new Map();

  const getLgClient = (ip, explicitKey, port = 3001) => {
    const connKey = `${ip}:${port}`;
    const existing = lgConnections.get(connKey);
    if (existing && existing.connected) return Promise.resolve(existing.client);

    return new Promise((resolve, reject) => {
      const initialKey = explicitKey || store.getLgKey(ip);
      const client = createLgtv({
        url: `wss://${ip}:${port}`,
        clientKey: initialKey,
        wsconfig: { tlsOptions: { rejectUnauthorized: false } },
        reconnect: false,
        saveKey: (newKey, cb) => {
          store.setLgKey(ip, newKey);
          if (typeof cb === 'function') cb();
        },
      });
      let settled = false;
      const timer = setTimeout(() => {
        if (!settled) {
          settled = true;
          try { client.disconnect(); } catch {}
          reject(new Error(`Timed out connecting to LG TV at ${ip}:${port}`));
        }
      }, 9000);
      client.on('connect', () => {
        lgConnections.set(connKey, { client, connected: true });
        if (!settled) { settled = true; clearTimeout(timer); resolve(client); }
      });
      client.on('close', () => lgConnections.delete(connKey));
      client.on('error', (err) => {
        if (!settled) { settled = true; clearTimeout(timer); reject(err); }
      });
    });
  };

  router.get('/auth/info', (req, res) => {
    if (!isLoopbackAddress(req.socket?.remoteAddress)) {
      return res.status(403).json({ ok: false, error: 'PIN lookup is allowed only from the gateway PC.' });
    }
    return res.json({ ok: true, pin: gatewayPin });
  });

  // Require X-ELLY-Token for non-loopback LAN clients on /tv/* routes
  router.use('/tv', (req, res, next) => {
    const clientIp = String(req.socket?.remoteAddress || 'unknown');
    const isLocal = isLoopbackAddress(clientIp);
    if (isLocal && !requireAuthOnLoopback) return next();

    const now = Date.now();
    const state = pinFailures.get(clientIp);
    if (state && state.lockedUntil > now) {
      const waitSec = Math.ceil((state.lockedUntil - now) / 1000);
      res.set('Retry-After', String(waitSec));
      return res.status(429).json({
        ok: false,
        authRequired: true,
        error: `Too many wrong PIN attempts. Wait ${waitSec}s before trying again.`,
      });
    }

    const provided = req.headers['x-elly-token'] || '';
    if (safeTokenEquals(provided, gatewayPin)) {
      pinFailures.delete(clientIp);
      return next();
    }

    const prevCount = state && state.lockedUntil > 0 && state.lockedUntil <= now ? 0 : state?.count || 0;
    const count = prevCount + 1;
    if (count >= pinMaxAttempts) {
      pinFailures.set(clientIp, { count, lockedUntil: now + pinLockoutMs, lastAttemptAt: now });
      const waitSec = Math.ceil(pinLockoutMs / 1000);
      res.set('Retry-After', String(waitSec));
      return res.status(429).json({
        ok: false,
        authRequired: true,
        error: `Too many wrong PIN attempts. Locked for ${waitSec}s.`,
      });
    }
    pinFailures.set(clientIp, { count, lockedUntil: 0, lastAttemptAt: now });
    return res.status(401).json({
      ok: false,
      authRequired: true,
      error: 'Enter the 6-digit LAN Gateway PIN (shown in the PC gateway window or Settings) to connect from another device.',
    });
  });

  router.post('/tv/arp-mac', async (req, res) => {
    const ip = String(req.body?.ip || '').trim();
    if (!net.isIPv4(ip) || !isPrivateOrLocalHost(ip)) {
      return res.status(400).json({ ok: false, error: 'Provide a valid LAN IPv4 address.' });
    }
    const macAddress = await lookupArpMac(ip);
    if (!macAddress) return res.json({ ok: false, macAddress: null });
    return res.json({ ok: true, macAddress });
  });

  router.get('/tv/discover', async (_req, res) => {
    try {
      const [ssdp, mdns] = await Promise.all([discoverSsdp(4000), discoverMdns(3500)]);
      const merged = new Map();
      for (const dev of [...ssdp, ...mdns]) {
        const key = `${dev.brand}:${dev.ipAddress}`;
        if (!merged.has(key)) merged.set(key, dev);
      }
      const checked = await Promise.all(
        Array.from(merged.values()).map(async (dev) => {
          const verdict = await verifyCandidate(dev);
          return verdict === false ? null : { ...dev, confirmed: verdict === true };
        }),
      );
      res.json({ ok: true, devices: checked.filter(Boolean) });
    } catch (err) {
      res.status(500).json({ ok: false, error: err.message, devices: [] });
    }
  });

  router.post('/tv/wol', async (req, res) => {
    try {
      const { macAddress, ipAddress } = req.body || {};
      if (ipAddress && !isPrivateOrLocalHost(ipAddress)) {
        return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
      }
      await sendWakeOnLanPacket(macAddress, ipAddress);
      res.json({ ok: true });
    } catch (err) {
      res.status(400).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/panasonic/command', async (req, res) => {
    const { ip, keyCommand } = req.body || {};
    if (!ip || !keyCommand) return res.status(400).json({ ok: false, error: 'Missing ip or keyCommand' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    const xml = `<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
 <s:Body>
  <u:X_SendKey xmlns:u="urn:panasonic-com:service:p00NetworkControl:1">
   <X_KeyEvent>${keyCommand}</X_KeyEvent>
  </u:X_SendKey>
 </s:Body>
</s:Envelope>`;
    try {
      const result = await httpRequest({
        url: `http://${ip}:55000/nrc/control_0`,
        method: 'POST',
        headers: {
          'Content-Type': 'text/xml; charset="utf-8"',
          SOAPACTION: '"urn:panasonic-com:service:p00NetworkControl:1#X_SendKey"',
        },
        body: xml,
      });
      if (result.status === 200) return res.json({ ok: true });
      return res.status(502).json({ ok: false, error: `Panasonic HTTP ${result.status}` });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/samsung/command', async (req, res) => {
    const { ip, port, keyCommand, token } = req.body || {};
    if (!ip || !keyCommand) return res.status(400).json({ ok: false, error: 'Missing ip or keyCommand' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    const out = await sendSamsungWsPayload({
      ip, port, token, store,
      payload: {
        method: 'ms.remote.control',
        params: { Cmd: 'Click', DataOfCmd: keyCommand, Option: 'false', TypeOfRemote: 'SendRemoteKey' },
      },
    });
    if (out.ok) return res.json({ ok: true, token: out.token || store.getSamsungToken(ip) });
    return res.status(502).json(out);
  });

  router.post('/tv/samsung/info', async (req, res) => {
    const { ip, port = 8001 } = req.body || {};
    if (!ip || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Invalid Samsung TV IP' });
    try {
      const r = await httpRequest({ url: `http://${ip}:${port}/api/v2/`, method: 'GET', timeoutMs: 3000 });
      if (r.status < 200 || r.status >= 300) return res.status(502).json({ ok: false, error: `Samsung HTTP ${r.status}` });
      const parsed = JSON.parse(r.body || '{}');
      const dev = parsed.device || {};
      return res.json({
        ok: true,
        model: dev.modelName || parsed.name || '',
        name: parsed.name || dev.name || '',
        os: dev.OS || 'Tizen',
        power: dev.PowerState || 'on',
        mac: dev.wifiMac && dev.wifiMac !== 'none' ? dev.wifiMac : undefined,
      });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/samsung/launch', async (req, res) => {
    const { ip, port = 8001, wsPort, appId, token } = req.body || {};
    if (!ip || !appId || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Missing Samsung ip or appId' });
    const tryWs = () => sendSamsungWsPayload({
      ip, port: wsPort || 8002, token, store,
      payload: { method: 'ms.channel.emit', params: { event: 'ed.apps.launch', to: 'host', data: { action_type: 'NATIVE_LAUNCH', appId: String(appId), metaTag: '' } } },
    });
    try {
      const r = await httpRequest({ url: `http://${ip}:${port}/api/v2/applications/${encodeURIComponent(String(appId))}`, method: 'POST', timeoutMs: 3500 });
      if (r.status >= 200 && r.status < 300) return res.json({ ok: true });
      if (wsPort || port === 8001) {
        const wsRes = await tryWs();
        if (wsRes.ok) return res.json({ ok: true, token: wsRes.token || store.getSamsungToken(ip) });
      }
      return res.status(502).json({ ok: false, error: `Samsung launch returned HTTP ${r.status}` });
    } catch (err) {
      if (wsPort || port === 8001) {
        const wsRes = await tryWs();
        if (wsRes.ok) return res.json({ ok: true, token: wsRes.token || store.getSamsungToken(ip) });
      }
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/pair', async (req, res) => {
    const { ip, port } = req.body || {};
    if (!ip) return res.status(400).json({ ok: false, error: 'Missing LG TV IP' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    try {
      await getLgClient(ip, undefined, port);
      return res.json({ ok: true, clientKey: store.getLgKey(ip) });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/info', async (req, res) => {
    const { ip, port, clientKey } = req.body || {};
    if (!ip || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Invalid LG TV IP' });
    try {
      const client = await getLgClient(ip, clientKey, port);
      const safe = async (uri) => { try { return await lgRequestPromise(client, uri); } catch { return null; } };
      const [sys, vol, fg, appsRes, inputsRes] = await Promise.all([
        safe('ssap://system/getSystemInfo'),
        safe('ssap://audio/getVolume'),
        safe('ssap://com.webos.applicationManager/getForegroundAppInfo'),
        safe('ssap://com.webos.applicationManager/listLaunchPoints'),
        safe('ssap://tv/getExternalInputList'),
      ]);
      const apps = Array.isArray(appsRes?.launchPoints)
        ? appsRes.launchPoints.filter((a) => a.id && a.title).slice(0, 18).map((a) => ({ id: a.id, name: a.title }))
        : [];
      const inputs = Array.isArray(inputsRes?.devices)
        ? inputsRes.devices.filter((d) => d.id && d.label).map((d) => ({ id: d.id, label: d.label }))
        : [];
      if (typeof vol?.muted === 'boolean') lgMuteState.set(ip, vol.muted);
      const activeAppObj = apps.find((a) => a.id === fg?.appId);
      return res.json({
        ok: true,
        model: sys?.modelName || '',
        software: sys?.receiverType || '',
        volume: typeof vol?.volume === 'number' ? vol.volume : undefined,
        muted: typeof vol?.muted === 'boolean' ? vol.muted : undefined,
        activeApp: activeAppObj?.name || fg?.appId || undefined,
        apps,
        inputs,
      });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/launch', async (req, res) => {
    const { ip, port, appId, clientKey } = req.body || {};
    if (!ip || !appId || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Missing LG ip or appId' });
    try {
      const client = await getLgClient(ip, clientKey, port);
      await lgRequestPromise(client, 'ssap://system.launcher/launch', { id: String(appId) });
      return res.json({ ok: true });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/input', async (req, res) => {
    const { ip, port, inputId, clientKey } = req.body || {};
    if (!ip || !inputId || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Missing LG ip or inputId' });
    try {
      const client = await getLgClient(ip, clientKey, port);
      await lgRequestPromise(client, 'ssap://tv/switchInput', { inputId: String(inputId) });
      lgInputState.set(ip, String(inputId));
      return res.json({ ok: true });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/text', async (req, res) => {
    const { ip, port, text, clientKey } = req.body || {};
    if (!ip || typeof text !== 'string' || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Missing LG ip or text' });
    try {
      const client = await getLgClient(ip, clientKey, port);
      await lgRequestPromise(client, 'ssap://com.webos.service.ime/insertText', { text, replace: 0 });
      return res.json({ ok: true });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/toast', async (req, res) => {
    const { ip, port, message, clientKey } = req.body || {};
    if (!ip || !message || !isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Missing LG ip or message' });
    try {
      const client = await getLgClient(ip, clientKey, port);
      await lgRequestPromise(client, 'ssap://system.notifications/createToast', { message: String(message).slice(0, 120) });
      return res.json({ ok: true });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/lg/command', async (req, res) => {
    const { ip, port, action, clientKey } = req.body || {};
    if (!ip || !action) return res.status(400).json({ ok: false, error: 'Missing ip or action' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    try {
      const client = await getLgClient(ip, clientKey, port);
      if (action.kind === 'button' && action.button) {
        await new Promise((resolve, reject) => {
          client.getSocket('ssap://com.webos.service.networkinput/getPointerInputSocket', (err, sock) => {
            if (err) return reject(err);
            sock.send('button', { name: action.button });
            resolve();
          });
        });
        return res.json({ ok: true });
      }
      if (action.kind === 'pointer_move') {
        await new Promise((resolve, reject) => {
          client.getSocket('ssap://com.webos.service.networkinput/getPointerInputSocket', (err, sock) => {
            if (err) return reject(err);
            sock.send('move', { dx: Number(action.dx || 0), dy: Number(action.dy || 0), down: 0 });
            resolve();
          });
        });
        return res.json({ ok: true });
      }
      if (action.kind === 'pointer_click') {
        await new Promise((resolve, reject) => {
          client.getSocket('ssap://com.webos.service.networkinput/getPointerInputSocket', (err, sock) => {
            if (err) return reject(err);
            sock.send('click', {});
            resolve();
          });
        });
        return res.json({ ok: true });
      }
      if (action.kind === 'ssap_toggle_mute' || action.uri === 'ssap://audio/setMute') {
        let currentMuted = lgMuteState.get(ip) || false;
        try {
          const vol = await lgRequestPromise(client, 'ssap://audio/getVolume');
          if (typeof vol?.muted === 'boolean') currentMuted = vol.muted;
        } catch {}
        const nextMute = !currentMuted;
        await lgRequestPromise(client, 'ssap://audio/setMute', { mute: nextMute });
        lgMuteState.set(ip, nextMute);
        return res.json({ ok: true, muted: nextMute });
      }
      if (action.kind === 'ssap_cycle_input') {
        const listRes = await lgRequestPromise(client, 'ssap://tv/getExternalInputList');
        const devices = Array.isArray(listRes?.devices) ? listRes.devices.filter((d) => d.id) : [];
        if (devices.length === 0) return res.status(502).json({ ok: false, error: 'No external inputs reported by LG TV.' });
        const lastId = lgInputState.get(ip);
        const curIdx = devices.findIndex((d) => d.id === lastId);
        const next = devices[(curIdx + 1) % devices.length];
        await lgRequestPromise(client, 'ssap://tv/switchInput', { inputId: next.id });
        lgInputState.set(ip, next.id);
        return res.json({ ok: true, inputId: next.id, label: next.label || next.id });
      }
      if (action.uri) {
        await lgRequestPromise(client, action.uri, action.payload || {});
        return res.json({ ok: true });
      }
      return res.status(400).json({ ok: false, error: 'Invalid LG action' });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/googletv/pair-start', async (req, res) => {
    const { ip, port } = req.body || {};
    if (!ip) return res.status(400).json({ ok: false, error: 'Missing ip' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    const out = await googleTv.pairStart(ip, port || 6467);
    return res.status(out.ok ? 200 : 502).json(out);
  });

  router.post('/tv/googletv/pair-finish', async (req, res) => {
    const { ip, pin } = req.body || {};
    if (!ip || !pin) return res.status(400).json({ ok: false, error: 'Missing ip or pin' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    const out = await googleTv.pairFinish(ip, pin);
    return res.status(out.ok ? 200 : 400).json(out);
  });

  router.post('/tv/googletv/command', async (req, res) => {
    const { ip, keyCode, port } = req.body || {};
    if (!ip || keyCode === undefined) return res.status(400).json({ ok: false, error: 'Missing ip or keyCode' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    const out = await googleTv.sendKey(ip, Number(keyCode), port || 6466);
    return res.status(out.ok ? 200 : out.needsPairing ? 401 : 502).json(out);
  });

  router.post('/tv/googletv/launch', async (req, res) => {
    const { ip, appLink, port } = req.body || {};
    if (!ip || !appLink) return res.status(400).json({ ok: false, error: 'Missing ip or appLink' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    const out = await googleTv.launchApp(ip, String(appLink), port || 6466);
    return res.status(out.ok ? 200 : out.needsPairing ? 401 : 502).json(out);
  });

  router.post('/tv/vizio/pair-start', async (req, res) => {
    const { ip, port = 7345 } = req.body || {};
    if (!ip) return res.status(400).json({ ok: false, error: 'Missing ip' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    try {
      const result = await httpRequest({
        url: `https://${ip}:${port}/pairing/start`,
        method: 'PUT',
        insecureTls: true,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ DEVICE_NAME: 'ELLY Home', DEVICE_ID: 'elly-home-01' }),
      });
      const parsed = JSON.parse(result.body || '{}');
      const token = parsed?.ITEM?.PAIRING_REQ_TOKEN;
      if (token) vizioChallenges.set(ip, token);
      return res.status(result.status < 300 ? 200 : 502).json({ ok: result.status < 300, data: parsed });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/vizio/pair-finish', async (req, res) => {
    const { ip, port = 7345, pin } = req.body || {};
    if (!ip || !pin) return res.status(400).json({ ok: false, error: 'Missing ip or pin' });
    if (!isPrivateOrLocalHost(ip)) return res.status(400).json({ ok: false, error: 'Blocked non-LAN host' });
    try {
      const challengeToken = vizioChallenges.get(ip);
      const result = await httpRequest({
        url: `https://${ip}:${port}/pairing/pair`,
        method: 'PUT',
        insecureTls: true,
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          DEVICE_ID: 'elly-home-01',
          CHALLENGE_TYPE: 1,
          RESPONSE_VALUE: String(pin).trim(),
          ...(challengeToken ? { PAIRING_REQ_TOKEN: challengeToken } : {}),
        }),
      });
      const parsed = JSON.parse(result.body || '{}');
      const authToken = parsed?.ITEM?.AUTH_TOKEN;
      if (authToken) {
        vizioChallenges.delete(ip);
        return res.json({ ok: true, authToken });
      }
      return res.status(400).json({ ok: false, error: parsed?.STATUS?.DETAIL || 'Vizio pairing failed' });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.post('/tv/http-proxy', async (req, res) => {
    const { url, method = 'GET', headers = {}, body, insecureTls = false } = req.body || {};
    if (!url) return res.status(400).json({ ok: false, error: 'Missing url' });
    try {
      const result = await httpRequest({ url, method, headers, body, insecureTls });
      const ok = result.status >= 200 && result.status < 300;
      return res.status(ok ? 200 : 502).json({ ok, status: result.status, body: result.body });
    } catch (err) {
      return res.status(502).json({ ok: false, error: err.message });
    }
  });

  router.gatewayPin = gatewayPin;
  router.closeAllSessions = () => {
    clearInterval(pinCleanupTimer);
    pinFailures.clear();
    for (const entry of lgConnections.values()) {
      try { entry.client?.disconnect?.(); } catch {}
    }
    lgConnections.clear();
    for (const sock of googleTv.pairingSessions?.values?.() || []) {
      try { sock?.socket?.destroy?.(); } catch {}
    }
    googleTv.pairingSessions?.clear?.();
    for (const sock of googleTv.remoteConnections?.values?.() || []) {
      try { sock?.socket?.destroy?.(); } catch {}
    }
    googleTv.remoteConnections?.clear?.();
  };

  return router;
}

module.exports = {
  createGatewayRouter,
  GatewayStore,
  sendWakeOnLanPacket,
  isPrivateOrLocalHost,
  verifyCandidate,
};
