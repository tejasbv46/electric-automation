'use strict';

// Public aviation and maritime position feeds. Keys stay on the server.
const DEFAULT_BOUNDS = { south: 6, west: 68, north: 37.5, east: 98 };

function parseBounds(query = {}) {
  const bounds = {};
  for (const key of Object.keys(DEFAULT_BOUNDS)) {
    const raw = query[key];
    if (raw !== undefined && (typeof raw !== 'string' || !raw.trim())) throw new Error('Invalid bounds');
    bounds[key] = raw === undefined ? DEFAULT_BOUNDS[key] : Number(raw);
  }
  const { south, west, north, east } = bounds;
  if (!Object.values(bounds).every(Number.isFinite) || south < -90 || north > 90 || west < -180 || east > 180 || south >= north || west >= east) throw new Error('Invalid bounds');
  return bounds;
}

function normalizeAircraft(states = []) {
  return states.filter(s => Array.isArray(s) && Number.isFinite(s[5]) && Number.isFinite(s[6]) && typeof s[0] === 'string')
    .map(s => ({ id: s[0], name: String(s[1] || '').trim() || s[0], lat: s[6], lon: s[5], altitudeM: s[7] ?? null, onGround: !!s[8], speedMps: s[9] ?? null, heading: s[10] ?? null, timestamp: s[3] ?? s[4] ?? null }));
}

function normalizeAdsbAircraft(ac = [], bounds = null) {
  return ac
    .filter(a => a && typeof a.hex === 'string' && Number.isFinite(a.lat) && Number.isFinite(a.lon) && Math.abs(a.lat) <= 90 && Math.abs(a.lon) <= 180)
    .filter(a => !bounds || (a.lat >= bounds.south && a.lat <= bounds.north && a.lon >= bounds.west && a.lon <= bounds.east))
    .map(a => {
      const id = a.hex.trim();
      const onGround = a.alt_baro === 'ground';
      const altitudeM = onGround ? 0 : (typeof a.alt_baro === 'number' && Number.isFinite(a.alt_baro) ? a.alt_baro * 0.3048 : null);
      const speedMps = typeof a.gs === 'number' && Number.isFinite(a.gs) ? a.gs * 0.514444 : null;
      const heading = typeof a.track === 'number' && Number.isFinite(a.track) ? a.track : null;
      return { id, name: String(a.flight || '').trim() || id, lat: a.lat, lon: a.lon, altitudeM, onGround, speedMps, heading, timestamp: Math.floor(Date.now() / 1000) };
    });
}

function boundsToPointRadiusNm(bounds) {
  const lat = (bounds.south + bounds.north) / 2;
  const lon = (bounds.west + bounds.east) / 2;
  const latNm = ((bounds.north - bounds.south) / 2) * 60;
  const lonNm = ((bounds.east - bounds.west) / 2) * 60 * Math.max(0.1, Math.cos(lat * Math.PI / 180));
  const radiusNm = Math.min(250, Math.max(25, Math.ceil(Math.hypot(latNm, lonNm))));
  return { lat: Number(lat.toFixed(4)), lon: Number(lon.toFixed(4)), radiusNm };
}

function normalizeShip(message) {
  if (!['PositionReport', 'StandardClassBPositionReport', 'ExtendedClassBPositionReport'].includes(message?.MessageType)) return null;
  const report = message.Message?.[message.MessageType];
  const meta = message.MetaData;
  if (!report || !meta || !Number.isFinite(report.Latitude) || !Number.isFinite(report.Longitude) || Math.abs(report.Latitude) > 90 || Math.abs(report.Longitude) > 180) return null;
  const id = String(meta.MMSI || report.UserID || '');
  if (!id) return null;
  return { id, name: String(meta.ShipName || '').trim() || id, lat: report.Latitude, lon: report.Longitude, speedKnots: report.Sog ?? null, heading: report.TrueHeading === 511 ? null : report.TrueHeading ?? null };
}

function normalizeOpenWatersShip(message) {
  if (!message || message.type !== 'event') return null;
  const lat = Number(message.lat);
  const lon = Number(message.lon);
  const id = String(message.mmsi || '').trim();
  if (!id || !Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) return null;
  const heading = Number.isFinite(Number(message.true_heading)) && Number(message.true_heading) !== 511 ? Number(message.true_heading) : null;
  const speedKnots = Number.isFinite(Number(message.sog)) ? Number(message.sog) : null;
  return { id, name: String(message.ship_name || message.name || '').trim() || id, lat, lon, speedKnots, heading };
}

function normalizeDigitrafficShips(geojson) {
  const features = Array.isArray(geojson?.features) ? geojson.features : [];
  const list = [];
  for (const f of features) {
    const coords = f?.geometry?.coordinates;
    const p = f?.properties;
    if (!Array.isArray(coords) || coords.length < 2 || !p) continue;
    const lon = Number(coords[0]);
    const lat = Number(coords[1]);
    const id = String(p.mmsi || '').trim();
    if (!id || !Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) continue;
    const heading = typeof p.heading === 'number' && Number.isFinite(p.heading) && p.heading !== 511 ? p.heading : null;
    const speedKnots = typeof p.sog === 'number' && Number.isFinite(p.sog) ? p.sog : null;
    list.push({ id, name: id, lat, lon, speedKnots, heading });
  }
  return list;
}

function flightCacheMs(bounds) {
  const area = (bounds.north - bounds.south) * (bounds.east - bounds.west);
  // Wide queries consume more OpenSky credits.
  return area > 400 ? 15 * 60 * 1000 : area > 100 ? 5 * 60 * 1000 : 60 * 1000;
}

function createTrackingRouter({ fetchImpl = globalThis.fetch, WebSocketImpl = globalThis.WebSocket, apiKey = process.env.AISSTREAM_API_KEY, openSkyToken = process.env.OPENSKY_ACCESS_TOKEN, clientId = process.env.OPENSKY_CLIENT_ID, clientSecret = process.env.OPENSKY_CLIENT_SECRET, enableFreeFeeds = true } = {}) {
  const router = require('express').Router();
  const ships = new Map();
  const cache = new Map();
  let socket, reconnect, digitrafficTimer, closed = false, lastDigitrafficFetch = 0;
  let shipStatus = apiKey ? 'connecting' : (enableFreeFeeds ? 'free' : 'unconfigured');
  let shipSource = apiKey ? 'AISStream' : 'FreeAIS';
  let token, tokenExpires = 0, tokenRequest, retryAfter = 0;
  const isServerless = Boolean(process.env.VERCEL);

  function upsertShip(ship) {
    if (!ship) return;
    ships.delete(ship.id);
    ships.set(ship.id, { ...ship, timestamp: Math.floor(Date.now() / 1000) });
    if (ships.size > 10000) ships.delete(ships.keys().next().value);
  }

  async function refreshDigitraffic() {
    if (!fetchImpl || closed || apiKey || !enableFreeFeeds) return;
    try {
      const response = await fetchImpl('https://meri.digitraffic.fi/api/ais/v1/locations', {
        headers: { 'Accept-Encoding': 'gzip', 'User-Agent': 'elly-iot-radar/1.0' },
        signal: AbortSignal.timeout(15000),
      });
      if (!response.ok) return;
      const json = await response.json();
      const list = normalizeDigitrafficShips(json);
      for (const ship of list) upsertShip(ship);
      lastDigitrafficFetch = Date.now();
      if (list.length > 0 && shipStatus !== 'connected') {
        shipStatus = 'free';
        shipSource = 'Digitraffic';
      }
    } catch (_) {}
  }

  async function getToken() {
    if (!clientId || !clientSecret) return openSkyToken;
    if (token && Date.now() < tokenExpires) return token;
    if (!tokenRequest) {
      tokenRequest = (async () => {
        const response = await fetchImpl('https://auth.opensky-network.org/auth/realms/opensky-network/protocol/openid-connect/token', {
          method: 'POST',
          body: new URLSearchParams({ grant_type: 'client_credentials', client_id: clientId, client_secret: clientSecret }),
          signal: AbortSignal.timeout(15000),
        });
        if (!response.ok) throw new Error('OpenSky authentication failed');
        const data = await response.json();
        if (!data.access_token) throw new Error('Missing access token');
        token = data.access_token;
        tokenExpires = Date.now() + Math.max(0, Number(data.expires_in || 1800) - 30) * 1000;
        return token;
      })().finally(() => { tokenRequest = null; });
    }
    return tokenRequest;
  }

  function connect() {
    if (closed || !WebSocketImpl) return;
    if (!apiKey) {
      if (!enableFreeFeeds) return;
      try {
        socket = new WebSocketImpl('wss://ais.openwaters.io/v1/stream');
        socket.addEventListener('open', () => {
          shipStatus = 'connected';
          shipSource = 'OpenWaters';
          socket.send(JSON.stringify({ type: 'subscribe', bbox: [[-90, -180, 90, 180]] }));
        });
        socket.addEventListener('message', event => {
          try {
            const msg = JSON.parse(event.data);
            upsertShip(normalizeOpenWatersShip(msg));
          } catch (_) {}
        });
        socket.addEventListener('error', () => { if (shipStatus === 'connected') shipStatus = 'free'; });
        socket.addEventListener('close', () => {
          if (shipStatus === 'connected') shipStatus = 'free';
          if (!closed) { reconnect = setTimeout(connect, 30000); reconnect.unref?.(); }
        });
      } catch (_) {
        shipStatus = 'free';
      }
      return;
    }
    try {
      socket = new WebSocketImpl('wss://stream.aisstream.io/v0/stream');
      socket.addEventListener('open', () => {
        shipStatus = 'connected';
        shipSource = 'AISStream';
        socket.send(JSON.stringify({ APIKey: apiKey, BoundingBoxes: [[[-90, -180], [90, 180]]], FilterMessageTypes: ['PositionReport', 'StandardClassBPositionReport', 'ExtendedClassBPositionReport'] }));
      });
      socket.addEventListener('message', event => {
        try {
          upsertShip(normalizeShip(JSON.parse(event.data)));
        } catch (_) {}
      });
      socket.addEventListener('error', () => { shipStatus = 'disconnected'; });
      socket.addEventListener('close', () => {
        shipStatus = 'disconnected';
        if (!closed) { reconnect = setTimeout(connect, 15000); reconnect.unref?.(); }
      });
    } catch (_) {
      shipStatus = 'disconnected';
      reconnect = setTimeout(connect, 15000); reconnect.unref?.();
    }
  }
  if (!isServerless) {
    connect();
    if (!apiKey && enableFreeFeeds) {
      refreshDigitraffic();
      digitrafficTimer = setInterval(refreshDigitraffic, 5 * 60 * 1000);
      digitrafficTimer.unref?.();
    }
  }
  router.close = () => { closed = true; clearTimeout(reconnect); clearInterval(digitrafficTimer); socket?.close(); };
  router.get('/health', (_req, res) => res.json({ ships: shipStatus, flights: 'available' }));

  async function fetchOpenSky(b) {
    if (Date.now() < retryAfter) return { status: 429, error: 'OpenSky rate limit reached' };
    const url = new URL('https://opensky-network.org/api/states/all');
    for (const [k, v] of Object.entries({ lamin: b.south, lomin: b.west, lamax: b.north, lomax: b.east })) url.searchParams.set(k, v);
    const accessToken = await getToken();
    const options = () => ({ headers: accessToken ? { Authorization: `Bearer ${accessToken}` } : {}, signal: AbortSignal.timeout(15000) });
    let response = await fetchImpl(url, options());
    if (response.status === 401 && clientId && clientSecret) {
      token = null;
      tokenExpires = 0;
      const renewed = await getToken();
      response = await fetchImpl(url, { headers: { Authorization: `Bearer ${renewed}` }, signal: AbortSignal.timeout(15000) });
    }
    if (response.status === 429) {
      const seconds = Number(response.headers?.get('X-Rate-Limit-Retry-After-Seconds')) || 60;
      retryAfter = Date.now() + Math.max(1, seconds) * 1000;
      return { status: 429, error: 'OpenSky rate limit reached' };
    }
    if (!response.ok) return { status: 502, error: `OpenSky returned HTTP ${response.status}` };
    const json = await response.json();
    return { status: 200, data: { items: normalizeAircraft(json.states || []), source: 'OpenSky' } };
  }

  async function fetchFreeFlights(b) {
    const { lat, lon, radiusNm } = boundsToPointRadiusNm(b);
    const providers = [
      { name: 'airplanes.live', url: `https://api.airplanes.live/v2/point/${lat}/${lon}/${radiusNm}` },
      { name: 'adsb.lol', url: `https://api.adsb.lol/v2/point/${lat}/${lon}/${radiusNm}` },
      { name: 'adsb.fi', url: `https://opendata.adsb.fi/api/v3/lat/${lat}/lon/${lon}/dist/${radiusNm}` },
    ];
    for (const provider of providers) {
      try {
        const response = await fetchImpl(provider.url, {
          headers: { 'User-Agent': 'elly-iot-radar/1.0' },
          signal: AbortSignal.timeout(12000),
        });
        if (!response.ok) continue;
        const json = await response.json();
        if (!Array.isArray(json?.ac)) continue;
        return { status: 200, data: { items: normalizeAdsbAircraft(json.ac, b), source: provider.name } };
      } catch (_) {}
    }
    return null;
  }

  router.get('/flights', async (req, res) => {
    let b;
    try { b = parseBounds(req.query); } catch (_) { return res.status(400).json({ error: 'Invalid bounds' }); }
    const key = JSON.stringify(b);
    const saved = cache.get(key);
    if (saved && Date.now() - saved.time < flightCacheMs(b)) return res.json(saved.data);
    try {
      const hasOpenSkyCreds = Boolean((clientId && clientSecret) || openSkyToken);
      let result = null;
      if (hasOpenSkyCreds) {
        result = await fetchOpenSky(b);
        if (result.status !== 200 && enableFreeFeeds) {
          const fallback = await fetchFreeFlights(b);
          if (fallback) result = fallback;
        }
      } else {
        if (enableFreeFeeds) result = await fetchFreeFlights(b);
        if (!result) result = await fetchOpenSky(b);
      }
      if (result.status !== 200) return res.status(result.status).json({ error: result.error });
      if (cache.size >= 32) cache.delete(cache.keys().next().value);
      cache.set(key, { time: Date.now(), data: result.data });
      return res.json(result.data);
    } catch (_) { return res.status(502).json({ error: 'Flight feed is unavailable' }); }
  });
  router.get('/ships', (req, res) => {
    let b;
    try { b = parseBounds(req.query); } catch (_) { return res.status(400).json({ error: 'Invalid bounds' }); }
    const sendShips = () => {
      const cutoff = Date.now() / 1000 - 900;
      const items = [...ships.values()].filter(s => s.timestamp >= cutoff && s.lat >= b.south && s.lat <= b.north && s.lon >= b.west && s.lon <= b.east);
      return res.json({ items, source: shipSource, status: shipStatus });
    };
    if (isServerless && !apiKey && enableFreeFeeds && Date.now() - lastDigitrafficFetch > 5 * 60 * 1000) {
      return refreshDigitraffic().then(sendShips, sendShips);
    }
    return sendShips();
  });
  return router;
}

module.exports = { parseBounds, normalizeAircraft, normalizeAdsbAircraft, boundsToPointRadiusNm, normalizeShip, normalizeOpenWatersShip, normalizeDigitrafficShips, flightCacheMs, createTrackingRouter };
