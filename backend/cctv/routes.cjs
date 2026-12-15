'use strict';

const express = require('express');
const C = require('./constants.cjs');
const { catalog } = require('./providers.cjs');
const {
  TtlLruCache,
  createRateLimiter,
  fetchPinned,
  readResponseBytesCapped,
  readResponseJsonCapped,
  readResponseTextCapped,
  safeCancelBody,
  stableShortToken,
  validatePublicHttpUrl,
} = require('./security.cjs');

const frameCache = new TtlLruCache({ maxEntries: 600, defaultTtlMs: 30000 });
const geocodeCache = new TtlLruCache({ maxEntries: 300, defaultTtlMs: 10 * 60 * 1000 });
const streetLevelCache = new TtlLruCache({ maxEntries: 200, defaultTtlMs: 5 * 60 * 1000 });
const streetImageTokenCache = new TtlLruCache({ maxEntries: 800, defaultTtlMs: 30 * 60 * 1000 });
const hlsTokenCache = new TtlLruCache({ maxEntries: 1500, defaultTtlMs: 5 * 60 * 1000 });

const INDIA_COVERAGE_NOTICE =
  'Official public traffic CCTV feeds are not publicly exposed by Indian traffic police or transport authorities (e.g., Bengaluru BTP, Mumbai ICCC, Delhi Police). No fabricated CCTV feeds are shown. Where available, crowdsourced Street-Level Imagery from KartaView and Panoramax is displayed separately.';

function isInsideIndia(lat, lon) {
  return Number.isFinite(lat) && Number.isFinite(lon) && lat >= 6.0 && lat <= 37.5 && lon >= 68.0 && lon <= 98.0;
}

function isValidImageSignature(buf, contentType) {
  if (!buf || buf.length < 64) return false;
  // JPEG FF D8 FF, PNG 89 50 4E 47, GIF 47 49 46, WebP RIFF....WEBP
  const isJpeg = buf[0] === 0xff && buf[1] === 0xd8 && buf[2] === 0xff;
  const isPng = buf[0] === 0x89 && buf[1] === 0x50 && buf[2] === 0x4e && buf[3] === 0x47;
  const isGif = buf[0] === 0x47 && buf[1] === 0x49 && buf[2] === 0x46;
  const isWebp = buf.length >= 12 && buf.toString('ascii', 0, 4) === 'RIFF' && buf.toString('ascii', 8, 12) === 'WEBP';
  if (isJpeg || isPng || isGif || isWebp) return true;
  return String(contentType || '').toLowerCase().startsWith('image/') && buf.length >= 512;
}

function allowedHlsHostsForCamera(cam) {
  try {
    const h = new URL(cam._upstreamUrl).hostname.toLowerCase();
    const set = new Set([h]);
    if (h.endsWith('.vegvesen.no')) {
      set.add('vegvesen.no');
    }
    return set;
  } catch {
    return new Set();
  }
}

function rewritePlaylist({ text, baseUrl, cameraId, inAssetDir }) {
  const allowedHosts = allowedHlsHostsForCamera({ _upstreamUrl: baseUrl });
  const lines = String(text || '').split(/\r?\n/);

  const registerUri = (rawUri, isVariantPlaylist) => {
    let resolved;
    try {
      resolved = new URL(rawUri.trim(), baseUrl);
    } catch {
      return null;
    }
    if (resolved.protocol !== 'https:' || resolved.username || resolved.password) {
      return null;
    }
    const host = resolved.hostname.toLowerCase();
    if (!allowedHosts.has(host) && !host.endsWith(`.${Array.from(allowedHosts)[0]}`)) {
      return null;
    }
    const isM3u8 = isVariantPlaylist || /\.m3u8(\?|$)/i.test(resolved.href);
    const ext = isM3u8 ? 'm3u8' : /\.mp4(\?|$)/i.test(resolved.href) ? 'mp4' : 'ts';
    const token = `${stableShortToken(`${cameraId}::${resolved.href}`)}.${ext}`;
    hlsTokenCache.set(`${cameraId}::${token}`, {
      url: resolved.href,
      cameraId,
      isPlaylist: isM3u8,
      allowedHosts,
    });
    return inAssetDir ? token : `asset/${token}`;
  };

  let previousWasStreamInf = false;
  const out = [];
  for (const line of lines) {
    const trimmed = line.trim();
    if (!trimmed) {
      out.push(line);
      continue;
    }
    if (trimmed.startsWith('#')) {
      previousWasStreamInf = trimmed.startsWith('#EXT-X-STREAM-INF');
      if (trimmed.includes('URI="')) {
        const replaced = line.replace(/URI="([^"]+)"/g, (full, uri) => {
          const proxied = registerUri(uri, false);
          return proxied ? `URI="${proxied}"` : full;
        });
        out.push(replaced);
      } else {
        out.push(line);
      }
      continue;
    }
    const proxied = registerUri(trimmed, previousWasStreamInf);
    previousWasStreamInf = false;
    out.push(proxied || '# invalid segment uri removed');
  }
  return out.join('\n');
}

function filterCameras(cameras, query) {
  const q = String(query.q || '').trim().toLowerCase();
  const country = String(query.country || '').trim().toLowerCase();
  const provider = String(query.provider || '').trim().toLowerCase();
  const feedFilter = String(query.feedType || 'all').trim().toLowerCase();
  const statusFilter = String(query.status || 'all').trim().toLowerCase();

  let bbox = null;
  if (query.bbox) {
    const parts = String(query.bbox).split(',').map(Number);
    if (parts.length === 4 && parts.every(Number.isFinite)) {
      bbox = { west: parts[0], south: parts[1], east: parts[2], north: parts[3] };
    }
  }

  const matched = [];
  for (const cam of cameras) {
    if (country && country !== 'all') {
      if (
        cam.country.toLowerCase() !== country &&
        cam.countryCode.toLowerCase() !== country
      ) {
        continue;
      }
    }
    if (provider && provider !== 'all' && cam.provider.toLowerCase() !== provider) {
      continue;
    }
    if (feedFilter && feedFilter !== 'all') {
      if (feedFilter === 'video' || feedFilter === 'live') {
        if (cam.feedType !== 'hls' && cam.feedType !== 'mp4') continue;
      } else if (feedFilter === 'still' || feedFilter === 'image') {
        if (cam.feedType !== 'image') continue;
      } else if (cam.feedType !== feedFilter) {
        continue;
      }
    }
    if (statusFilter && statusFilter !== 'all' && cam.status !== statusFilter) {
      continue;
    }
    if (bbox) {
      if (
        cam.lat < bbox.south ||
        cam.lat > bbox.north ||
        cam.lon < bbox.west ||
        cam.lon > bbox.east
      ) {
        continue;
      }
    }
    if (q) {
      const hay = `${cam.name} ${cam.street} ${cam.city} ${cam.state} ${cam.country} ${cam.provider}`.toLowerCase();
      if (!hay.includes(q)) continue;
    }
    matched.push(cam);
  }
  return matched;
}

function summarizeCounts(cameras) {
  let hls = 0;
  let mp4 = 0;
  let image = 0;
  let online = 0;
  let offline = 0;
  let unknown = 0;
  const countries = new Map();
  const providers = new Map();

  for (const cam of cameras) {
    if (cam.feedType === 'hls') hls += 1;
    else if (cam.feedType === 'mp4') mp4 += 1;
    else image += 1;

    if (cam.status === 'online') online += 1;
    else if (cam.status === 'offline') offline += 1;
    else unknown += 1;

    if (cam.country) {
      countries.set(cam.country, (countries.get(cam.country) || 0) + 1);
    }
    if (cam.provider) {
      providers.set(cam.provider, (providers.get(cam.provider) || 0) + 1);
    }
  }

  return {
    total: cameras.length,
    liveVideo: hls + mp4,
    hls,
    mp4,
    stillImage: image,
    online,
    offline,
    unknown,
    countries: Array.from(countries.entries())
      .map(([name, count]) => ({ name, count }))
      .sort((a, b) => b.count - a.count),
    providers: Array.from(providers.entries())
      .map(([name, count]) => ({ name, count }))
      .sort((a, b) => b.count - a.count),
  };
}

function createCctvRouter() {
  const router = express.Router();
  router.use(createRateLimiter({ windowMs: 60000, maxRequests: 300 }));

  router.get('/cctv/health', async (_req, res) => {
    try {
      await catalog.ensureLoaded();
      const summary = summarizeCounts(catalog.cameras);
      res.json({
        ok: true,
        loadedAt: catalog.loadedAt ? new Date(catalog.loadedAt).toISOString() : null,
        cacheAgeMs: catalog.loadedAt ? Date.now() - catalog.loadedAt : null,
        summary,
        packs: catalog.packStatuses,
        indiaCoverage: {
          hasOfficialPublicCctvApi: false,
          officialCameraCount: 0,
          streetLevelProviders: ['KartaView', 'Panoramax'],
          notice: INDIA_COVERAGE_NOTICE,
        },
      });
    } catch (err) {
      res.status(500).json({ ok: false, error: err?.message || 'Health check error' });
    }
  });

  router.get('/cctv/providers', async (_req, res) => {
    try {
      await catalog.ensureLoaded();
      const map = new Map();
      for (const cam of catalog.cameras) {
        let entry = map.get(cam.provider);
        if (!entry) {
          entry = {
            provider: cam.provider,
            license: cam.license,
            countries: new Set(),
            feedTypes: new Set(),
            total: 0,
            online: 0,
            offline: 0,
            unknown: 0,
          };
          map.set(cam.provider, entry);
        }
        entry.total += 1;
        if (cam.country) entry.countries.add(cam.country);
        entry.feedTypes.add(cam.feedType);
        entry[cam.status] = (entry[cam.status] || 0) + 1;
      }
      const list = Array.from(map.values())
        .map((e) => ({
          ...e,
          countries: Array.from(e.countries),
          feedTypes: Array.from(e.feedTypes),
        }))
        .sort((a, b) => b.total - a.total);
      res.json({ providers: list, packs: catalog.packStatuses });
    } catch (err) {
      res.status(500).json({ error: err?.message || 'Failed to list providers' });
    }
  });

  router.get('/cctv/sources', async (req, res) => {
    try {
      await catalog.ensureLoaded(req.query.refresh === '1');
      const matched = filterCameras(catalog.cameras, req.query);
      const limitRaw = Number(req.query.limit || 2500);
      const limit = Number.isFinite(limitRaw)
        ? Math.max(1, Math.min(10000, Math.floor(limitRaw)))
        : 2500;
      const catalogSummary = summarizeCounts(catalog.cameras);
      const matchedSummary = summarizeCounts(matched);

      res.json({
        totalInCatalog: catalog.cameras.length,
        matchedCount: matched.length,
        summary: matchedSummary,
        catalogSummary,
        cameras: matched.slice(0, limit).map((c) => catalog.toPublicDto(c)),
      });
    } catch (err) {
      res.status(500).json({ error: err?.message || 'Failed to load camera sources' });
    }
  });

  router.get('/cctv/nearby', async (req, res) => {
    try {
      const lat = C.toFiniteNumber(req.query.lat);
      const lon = C.toFiniteNumber(req.query.lon);
      if (!Number.isFinite(lat) || !Number.isFinite(lon)) {
        return res.status(400).json({ error: 'Valid lat and lon are required' });
      }
      await catalog.ensureLoaded();
      const radiusRaw = Number(req.query.radiusKm || 30);
      const radiusKm = Number.isFinite(radiusRaw)
        ? Math.max(0.5, Math.min(250, radiusRaw))
        : 30;
      const limitRaw = Number(req.query.limit || 50);
      const limit = Number.isFinite(limitRaw)
        ? Math.max(1, Math.min(200, Math.floor(limitRaw)))
        : 50;

      const filtered = filterCameras(catalog.cameras, req.query);
      const nearby = [];
      for (const cam of filtered) {
        const d = C.haversineKm(lat, lon, cam.lat, cam.lon);
        if (d <= radiusKm) {
          nearby.push({ cam, distanceKm: Math.round(d * 100) / 100 });
        }
      }
      nearby.sort((a, b) => a.distanceKm - b.distanceKm);

      let coverageNotice = null;
      if (nearby.length === 0) {
        coverageNotice = isInsideIndia(lat, lon)
          ? INDIA_COVERAGE_NOTICE
          : `No official public CCTV cameras are published within ${radiusKm} km of this location in the integrated open datasets.`;
      }

      return res.json({
        lat,
        lon,
        radiusKm,
        count: nearby.length,
        inIndia: isInsideIndia(lat, lon),
        coverageNotice,
        cameras: nearby
          .slice(0, limit)
          .map(({ cam, distanceKm }) => catalog.toPublicDto(cam, { distanceKm })),
      });
    } catch (err) {
      return res.status(500).json({ error: err?.message || 'Nearby query failed' });
    }
  });

  router.get('/cctv/camera/:id', async (req, res) => {
    await catalog.ensureLoaded();
    const cam = catalog.getById(req.params.id);
    if (!cam) return res.status(404).json({ error: 'Unknown camera id' });
    return res.json({ camera: catalog.toPublicDto(cam) });
  });

  // Still-image frame proxy (SSRF-safe, cached, NO synthetic fallback images)
  router.get('/cctv/frame/:id', async (req, res) => {
    await catalog.ensureLoaded();
    const cam = catalog.getById(req.params.id);
    if (!cam) return res.status(404).json({ error: 'Unknown camera id' });

    const upstreamUrl = cam._snapshotUrl || (cam.feedType === 'image' ? cam._upstreamUrl : '');
    if (!upstreamUrl) {
      return res.status(404).json({
        error: 'This camera exposes a video stream rather than a still frame endpoint',
        feedType: cam.feedType,
      });
    }

    const cached = frameCache.get(cam.id);
    const minAgeRespect = req.query.refresh === '1' && cached && Date.now() - cached.fetchedAt >= C.MIN_FRAME_REFRESH_MS;
    if (cached && !minAgeRespect) {
      res.setHeader('Content-Type', cached.contentType);
      res.setHeader('Cache-Control', 'public, max-age=15');
      res.setHeader('X-Camera-Status', 'online');
      res.setHeader('X-Camera-Updated-At', cam.lastUpdatedAt || '');
      return res.send(cached.body);
    }

    try {
      const { response } = await fetchPinned(upstreamUrl, {
        headers: {
          Accept: 'image/*,application/json',
          'User-Agent':
            cam.sourceKind === 'nsw-livetraffic' ? C.NSW_USER_AGENT : C.USER_AGENT,
        },
        timeoutMs: C.FRAME_FETCH_TIMEOUT_MS,
      });

      cam.lastCheckedAt = new Date().toISOString();
      if (!response.ok) {
        await safeCancelBody(response);
        cam.status = 'offline';
        cam.lastError = `Upstream HTTP ${response.status}`;
        return res.status(502).json({
          error: `Camera offline or unreachable (HTTP ${response.status})`,
          offline: true,
          status: cam.status,
          lastCheckedAt: cam.lastCheckedAt,
        });
      }

      const contentType = String(response.headers.get('content-type') || 'image/jpeg').split(';')[0].trim();
      let body;
      let resolvedType = contentType;

      if (cam.sourceKind === 'txdot-its' || contentType.includes('application/json')) {
        const json = await readResponseJsonCapped(response, Math.ceil((C.MAX_FRAME_BYTES * 4) / 3) + 4096);
        let snippet = typeof json?.snippet === 'string' ? json.snippet.trim() : '';
        snippet = snippet.replace(/^data:image\/[a-z+]+;base64,/i, '');
        if (!snippet || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(snippet)) {
          cam.status = 'offline';
          cam.lastError = 'Invalid TxDOT snapshot payload';
          return res.status(502).json({ error: cam.lastError, offline: true });
        }
        body = Buffer.from(snippet, 'base64');
        resolvedType = 'image/jpeg';
      } else {
        body = await readResponseBytesCapped(response, C.MAX_FRAME_BYTES);
      }

      if (!isValidImageSignature(body, resolvedType)) {
        cam.status = 'offline';
        cam.lastError = 'Upstream returned invalid or empty image frame';
        return res.status(502).json({ error: cam.lastError, offline: true });
      }

      cam.status = 'online';
      cam.lastError = null;
      cam.lastUpdatedAt =
        response.headers.get('last-modified') || new Date().toISOString();

      frameCache.set(
        cam.id,
        { body, contentType: resolvedType, fetchedAt: Date.now() },
        cam.frameRefreshMs,
      );

      res.setHeader('Content-Type', resolvedType);
      res.setHeader('Cache-Control', 'public, max-age=15');
      res.setHeader('X-Camera-Status', 'online');
      res.setHeader('X-Camera-Updated-At', cam.lastUpdatedAt);
      return res.send(body);
    } catch (err) {
      cam.lastCheckedAt = new Date().toISOString();
      cam.status = 'offline';
      cam.lastError = err?.message || 'Camera request failed';
      return res.status(502).json({
        error: cam.lastError,
        offline: true,
        status: cam.status,
        lastCheckedAt: cam.lastCheckedAt,
      });
    }
  });

  // MP4 clip proxy (e.g., TfL JamCams MP4)
  router.get('/cctv/media/:id', async (req, res) => {
    await catalog.ensureLoaded();
    const cam = catalog.getById(req.params.id);
    if (!cam) return res.status(404).json({ error: 'Unknown camera id' });

    if (cam.feedType === 'hls') {
      return res.redirect(`/api/cctv/hls/${encodeURIComponent(cam.id)}/playlist.m3u8`);
    }
    if (cam.feedType !== 'mp4' || !cam._upstreamUrl) {
      return res.status(400).json({ error: 'Camera does not serve MP4 media' });
    }

    try {
      const headers = { 'User-Agent': C.USER_AGENT };
      if (req.headers.range) headers.Range = req.headers.range;
      const { response } = await fetchPinned(cam._upstreamUrl, {
        headers,
        timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
      });

      cam.lastCheckedAt = new Date().toISOString();
      if (!response.ok && response.status !== 206) {
        await safeCancelBody(response);
        cam.status = 'offline';
        cam.lastError = `Media HTTP ${response.status}`;
        return res.status(502).json({ error: cam.lastError, offline: true });
      }

      const buf = await readResponseBytesCapped(response, C.MAX_SEGMENT_BYTES);
      cam.status = 'online';
      cam.lastError = null;
      cam.lastUpdatedAt = response.headers.get('last-modified') || new Date().toISOString();

      res.status(response.status === 206 ? 206 : 200);
      res.setHeader('Content-Type', response.headers.get('content-type') || 'video/mp4');
      res.setHeader('Accept-Ranges', 'bytes');
      if (response.headers.get('content-range')) {
        res.setHeader('Content-Range', response.headers.get('content-range'));
      }
      res.setHeader('Content-Length', String(buf.length));
      return res.send(buf);
    } catch (err) {
      cam.lastCheckedAt = new Date().toISOString();
      cam.status = 'offline';
      cam.lastError = err?.message || 'MP4 fetch failed';
      return res.status(502).json({ error: cam.lastError, offline: true });
    }
  });

  // HLS master playlist proxy (rewrites URIs through server-side token map)
  router.get('/cctv/hls/:id/playlist.m3u8', async (req, res) => {
    await catalog.ensureLoaded();
    const cam = catalog.getById(req.params.id);
    if (!cam || cam.feedType !== 'hls') {
      return res.status(404).json({ error: 'Unknown HLS camera id' });
    }
    try {
      const { response, finalUrl } = await fetchPinned(cam._upstreamUrl, {
        headers: {
          Accept: 'application/vnd.apple.mpegurl,application/x-mpegURL,*/*',
          'User-Agent': C.USER_AGENT,
        },
        timeoutMs: C.FRAME_FETCH_TIMEOUT_MS,
      });
      cam.lastCheckedAt = new Date().toISOString();
      if (!response.ok) {
        await safeCancelBody(response);
        cam.status = 'offline';
        cam.lastError = `HLS HTTP ${response.status}`;
        return res.status(502).json({ error: cam.lastError, offline: true });
      }
      const text = await readResponseTextCapped(response, C.MAX_PLAYLIST_BYTES);
      if (!text.includes('#EXTM3U')) {
        cam.status = 'offline';
        cam.lastError = 'Invalid HLS playlist';
        return res.status(502).json({ error: cam.lastError, offline: true });
      }
      cam.status = 'online';
      cam.lastError = null;
      cam.lastUpdatedAt = new Date().toISOString();

      const rewritten = rewritePlaylist({
        text,
        baseUrl: finalUrl,
        cameraId: cam.id,
        inAssetDir: false,
      });
      res.setHeader('Content-Type', 'application/vnd.apple.mpegurl');
      res.setHeader('Cache-Control', 'no-cache, no-store, must-revalidate');
      return res.send(rewritten);
    } catch (err) {
      cam.lastCheckedAt = new Date().toISOString();
      cam.status = 'offline';
      cam.lastError = err?.message || 'HLS playlist error';
      return res.status(502).json({ error: cam.lastError, offline: true });
    }
  });

  // HLS variant playlists & TS/MP4 segments (token-authenticated via hlsTokenCache -> zero SSRF)
  router.get('/cctv/hls/:id/asset/:tokenFile', async (req, res) => {
    await catalog.ensureLoaded();
    const cam = catalog.getById(req.params.id);
    if (!cam || cam.feedType !== 'hls') {
      return res.status(404).json({ error: 'Unknown HLS camera id' });
    }
    const tokenKey = `${cam.id}::${req.params.tokenFile}`;
    const entry = hlsTokenCache.get(tokenKey);
    if (!entry) {
      return res.status(404).json({ error: 'Expired or unknown HLS asset token' });
    }
    try {
      const { response, finalUrl } = await fetchPinned(entry.url, {
        allowedHosts: entry.allowedHosts,
        headers: { 'User-Agent': C.USER_AGENT },
        timeoutMs: C.FRAME_FETCH_TIMEOUT_MS,
      });
      if (!response.ok) {
        await safeCancelBody(response);
        return res.status(502).json({ error: `HLS asset HTTP ${response.status}` });
      }
      if (entry.isPlaylist) {
        const text = await readResponseTextCapped(response, C.MAX_PLAYLIST_BYTES);
        const rewritten = rewritePlaylist({
          text,
          baseUrl: finalUrl,
          cameraId: cam.id,
          inAssetDir: true,
        });
        res.setHeader('Content-Type', 'application/vnd.apple.mpegurl');
        res.setHeader('Cache-Control', 'no-cache, no-store, must-revalidate');
        return res.send(rewritten);
      }
      const buf = await readResponseBytesCapped(response, C.MAX_SEGMENT_BYTES);
      res.setHeader('Content-Type', response.headers.get('content-type') || 'video/mp2t');
      res.setHeader('Cache-Control', 'public, max-age=10');
      return res.send(buf);
    } catch (err) {
      return res.status(502).json({ error: err?.message || 'HLS segment fetch failed' });
    }
  });

  // Geocoding (Photon + Nominatim fallback) for countries, states, cities, and streets
  router.get('/geocode', async (req, res) => {
    const q = String(req.query.q || '').trim();
    if (q.length < 2) {
      return res.json({ query: q, results: [] });
    }
    const limitRaw = Number(req.query.limit || 7);
    const limit = Number.isFinite(limitRaw) ? Math.max(1, Math.min(12, Math.floor(limitRaw))) : 7;
    const cacheKey = `${q.toLowerCase()}::${limit}`;
    const cached = geocodeCache.get(cacheKey);
    if (cached) {
      return res.json({ query: q, results: cached, cached: true });
    }

    const results = [];
    try {
      const url = `${C.PHOTON_URL}?q=${encodeURIComponent(q)}&limit=${limit}&lang=en`;
      const { response } = await fetchPinned(url, {
        headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
        timeoutMs: 8000,
      });
      if (response.ok) {
        const payload = await readResponseJsonCapped(response, 512 * 1024);
        for (const f of payload?.features || []) {
          const [lon, lat] = f?.geometry?.coordinates || [];
          const p = f?.properties || {};
          if (!Number.isFinite(lat) || !Number.isFinite(lon)) continue;
          const parts = [p.name, p.street, p.city || p.district || p.county, p.state, p.country].filter(Boolean);
          const uniqueParts = [...new Set(parts.map((s) => String(s).trim()))];
          results.push({
            name: String(p.name || uniqueParts[0] || q),
            label: uniqueParts.join(', '),
            city: String(p.city || p.district || p.town || ''),
            state: String(p.state || ''),
            country: String(p.country || ''),
            countryCode: String(p.countrycode || '').toUpperCase(),
            type: String(p.osm_value || p.type || 'place'),
            lat,
            lon,
          });
        }
      } else {
        await safeCancelBody(response);
      }
    } catch {
      // Fall through to Nominatim
    }

    if (results.length === 0) {
      try {
        const nomUrl = `${C.NOMINATIM_URL}?q=${encodeURIComponent(q)}&format=jsonv2&addressdetails=1&limit=${limit}`;
        const { response } = await fetchPinned(nomUrl, {
          headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
          timeoutMs: 8000,
        });
        if (response.ok) {
          const rows = await readResponseJsonCapped(response, 512 * 1024);
          for (const r of Array.isArray(rows) ? rows : []) {
            const lat = C.toFiniteNumber(r.lat);
            const lon = C.toFiniteNumber(r.lon);
            if (!Number.isFinite(lat) || !Number.isFinite(lon)) continue;
            const addr = r.address || {};
            results.push({
              name: String(r.name || String(r.display_name || '').split(',')[0] || q),
              label: String(r.display_name || q),
              city: String(addr.city || addr.town || addr.village || ''),
              state: String(addr.state || ''),
              country: String(addr.country || ''),
              countryCode: String(addr.country_code || '').toUpperCase(),
              type: String(r.type || 'place'),
              lat,
              lon,
            });
          }
        } else {
          await safeCancelBody(response);
        }
      } catch {
        // return empty list
      }
    }

    if (results.length > 0) {
      geocodeCache.set(cacheKey, results);
    }
    return res.json({ query: q, results });
  });

  // Street-level imagery (NOT CCTV!) via keyless Panoramax + KartaView
  router.get('/street-level/nearby', async (req, res) => {
    const lat = C.toFiniteNumber(req.query.lat);
    const lon = C.toFiniteNumber(req.query.lon);
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) {
      return res.status(400).json({ error: 'Valid lat and lon are required' });
    }
    const radiusRaw = Number(req.query.radiusM || 500);
    const radiusM = Number.isFinite(radiusRaw) ? Math.max(50, Math.min(500, Math.floor(radiusRaw))) : 500;
    const cacheKey = `${lat.toFixed(4)},${lon.toFixed(4)},${radiusM}`;
    const cached = streetLevelCache.get(cacheKey);
    if (cached) {
      return res.json({ ...cached, cached: true });
    }

    // Approximate degree delta for bounding box search in Panoramax (~1km box around point)
    const dLat = Math.max(0.008, radiusM / 111000);
    const dLon = Math.max(0.008, radiusM / (111000 * Math.max(0.2, Math.cos((lat * Math.PI) / 180))));
    const bbox = `${(lon - dLon).toFixed(5)},${(lat - dLat).toFixed(5)},${(lon + dLon).toFixed(5)},${(lat + dLat).toFixed(5)}`;

    const photos = [];
    const registerImage = (rawUrl) => {
      const safe = validatePublicHttpUrl(rawUrl, { allowHttp: false });
      if (!safe) return null;
      const tok = stableShortToken(safe);
      streetImageTokenCache.set(tok, safe);
      return `/api/street-level/image/${tok}`;
    };

    const [pmRes, kvRes] = await Promise.allSettled([
      (async () => {
        const { response } = await fetchPinned(`${C.PANORAMAX_URL}?bbox=${bbox}&limit=18`, {
          headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
          timeoutMs: 8000,
        });
        if (!response.ok) {
          await safeCancelBody(response);
          return [];
        }
        const json = await readResponseJsonCapped(response, 1024 * 1024);
        const list = [];
        for (const f of json?.features || []) {
          const [pLon, pLat] = f?.geometry?.coordinates || [];
          if (!Number.isFinite(pLat) || !Number.isFinite(pLon)) continue;
          const imgUrl = f?.assets?.sd?.href || f?.assets?.hd?.href || f?.assets?.thumb?.href;
          const thumbUrl = f?.assets?.thumb?.href || imgUrl;
          const proxiedImg = registerImage(imgUrl);
          const proxiedThumb = registerImage(thumbUrl);
          if (!proxiedImg) continue;
          const p = f?.properties || {};
          list.push({
            id: `pm-${f.id}`,
            provider: 'Panoramax',
            kind: 'street-level-imagery',
            isStreetLevel: true,
            isLiveCctv: false,
            lat: pLat,
            lon: pLon,
            distanceKm: Math.round(C.haversineKm(lat, lon, pLat, pLon) * 1000) / 1000,
            capturedAt: p.datetime || p.created || null,
            author: Array.isArray(p['geovisio:producer'])
              ? p['geovisio:producer'].join(', ')
              : p['geovisio:producer'] || 'Panoramax contributor',
            license: p.license || 'CC BY-SA 4.0',
            imagePath: proxiedImg,
            thumbPath: proxiedThumb || proxiedImg,
          });
        }
        return list;
      })(),
      (async () => {
        const kvUrl = `${C.KARTAVIEW_URL}?lat=${lat}&lng=${lon}&radius=${radiusM}&itemsPerPage=18`;
        const { response } = await fetchPinned(kvUrl, {
          headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
          timeoutMs: 8000,
        });
        if (!response.ok) {
          await safeCancelBody(response);
          return [];
        }
        const json = await readResponseJsonCapped(response, 1024 * 1024);
        const list = [];
        for (const item of json?.result?.data || []) {
          const pLat = C.toFiniteNumber(item.lat);
          const pLon = C.toFiniteNumber(item.lng);
          if (!Number.isFinite(pLat) || !Number.isFinite(pLon)) continue;
          const baseSrc = String(item.fileurlLTh || item.fileurlProc || item.fileurlTh || '').trim();
          if (!baseSrc) continue;
          const b64 = Buffer.from(baseSrc, 'utf8').toString('base64url');
          const rawImg = `https://cdn.kartaview.org/pr:sharp/rs:fit:1280:1280/${b64}`;
          const rawThumb = `https://cdn.kartaview.org/pr:sharp/rs:fit:480:480/${b64}`;
          const proxiedImg = registerImage(rawImg);
          const proxiedThumb = registerImage(rawThumb);
          if (!proxiedImg) continue;
          list.push({
            id: `kv-${item.id}`,
            provider: 'KartaView',
            kind: 'street-level-imagery',
            isStreetLevel: true,
            isLiveCctv: false,
            lat: pLat,
            lon: pLon,
            distanceKm: Math.round(C.haversineKm(lat, lon, pLat, pLon) * 1000) / 1000,
            capturedAt: item.shot_date || null,
            author: item.username || 'KartaView contributor',
            license: 'CC BY-SA 4.0 (KartaView)',
            imagePath: proxiedImg,
            thumbPath: proxiedThumb || proxiedImg,
          });
        }
        return list;
      })(),
    ]);

    if (pmRes.status === 'fulfilled') photos.push(...pmRes.value);
    if (kvRes.status === 'fulfilled') photos.push(...kvRes.value);
    photos.sort((a, b) => a.distanceKm - b.distanceKm);

    const payload = {
      lat,
      lon,
      radiusM,
      kind: 'street-level-imagery',
      disclaimer:
        'Crowdsourced street-level photographs (NOT live CCTV surveillance). Copyright & licenses belong to respective contributors.',
      count: photos.length,
      photos: photos.slice(0, 24),
    };
    streetLevelCache.set(cacheKey, payload);
    return res.json(payload);
  });

  // Safe image proxy for Panoramax/KartaView thumbnails & photos (token-pinned, zero SSRF)
  router.get('/street-level/image/:token', async (req, res) => {
    const targetUrl = streetImageTokenCache.get(req.params.token);
    if (!targetUrl) {
      return res.status(404).json({ error: 'Expired or unknown street-level image token' });
    }
    try {
      const allowedStreetHosts = new Set([
        'cdn.kartaview.org',
        'panoramax.openstreetmap.fr',
        'panoramax.ign.fr',
        'panoramax-storage-public-fast.s3.gra.perf.cloud.ovh.net',
        'panoramax.mapcomplete.org',
        'api.panoramax.xyz',
        new URL(targetUrl).hostname.toLowerCase(),
      ]);
      const { response } = await fetchPinned(targetUrl, {
        allowedHosts: allowedStreetHosts,
        headers: { Accept: 'image/*', 'User-Agent': C.USER_AGENT },
        timeoutMs: 10000,
      });
      if (!response.ok) {
        await safeCancelBody(response);
        return res.status(502).json({ error: `Street-level photo HTTP ${response.status}` });
      }
      const buf = await readResponseBytesCapped(response, C.MAX_FRAME_BYTES);
      res.setHeader('Content-Type', response.headers.get('content-type') || 'image/jpeg');
      res.setHeader('Cache-Control', 'public, max-age=600');
      return res.send(buf);
    } catch (err) {
      return res.status(502).json({ error: err?.message || 'Street-level fetch failed' });
    }
  });

  return router;
}

module.exports = { createCctvRouter };
