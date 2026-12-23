const { test } = require('node:test');
const assert = require('node:assert/strict');
const { parseBounds, normalizeAircraft, normalizeAdsbAircraft, normalizeShip, normalizeOpenWatersShip, normalizeDigitrafficShips, flightCacheMs, createTrackingRouter } = require('../tracking.cjs');

test('bounds validate ranges and reject malformed input', () => {
  assert.equal(parseBounds().west, 68);
  assert.deepEqual(parseBounds({ south: '-5', west: '1', north: '5', east: '2' }),
    { south: -5, west: 1, north: 5, east: 2 });
  for (const query of [{ south: 'NaN' }, { west: '' }, { north: '91' }, { west: '100', east: '90' }, { east: ['1'] }]) {
    assert.throws(() => parseBounds(query));
  }
  assert.ok(flightCacheMs(parseBounds()) > 60000);
});

test('aircraft parsing skips missing positions and preserves units', () => {
  const items = normalizeAircraft([
    ['abc', ' TEST ', 'India', 123, 124, 77, 12, 900, false, 100, 45],
    ['bad', null, '', 0, 0, null, 12],
  ]);
  assert.equal(items.length, 1);
  assert.equal(items[0].name, 'TEST');
  assert.equal(items[0].lat, 12);
  assert.equal(items[0].speedMps, 100);
});

test('AIS parsing validates message and handles unavailable heading', () => {
  const message = { MessageType: 'PositionReport', MetaData: { MMSI: 123, ShipName: ' SEA ' },
    Message: { PositionReport: { Latitude: 12, Longitude: 77, Sog: 8, TrueHeading: 511 } } };
  assert.deepEqual(normalizeShip(message), { id: '123', name: 'SEA', lat: 12, lon: 77, speedKnots: 8, heading: null });
  message.Message.PositionReport.Latitude = 91;
  assert.equal(normalizeShip(message), null);
  assert.equal(normalizeShip({ MessageType: 'Other' }), null);
});

function handler(router, path) {
  return router.stack.find(layer => layer.route?.path === path).route.stack[0].handle;
}
function response() {
  return { code: 200, body: null, status(code) { this.code = code; return this; }, json(body) { this.body = body; return this; } };
}

test('flight endpoint authenticates, caches and rejects invalid bounds', async () => {
  const calls = [];
  const router = createTrackingRouter({ apiKey: '', clientId: 'id', clientSecret: 'secret', enableFreeFeeds: false,
    fetchImpl: async (url, options) => {
      calls.push({ url: String(url), options });
      if (String(url).includes('/token')) return { ok: true, json: async () => ({ access_token: 'token', expires_in: 1800 }) };
      return { ok: true, json: async () => ({ states: [['abc', 'A', '', 1, 1, 77, 12]] }) };
    } });
  const route = handler(router, '/flights');
  const first = response();
  await route({ query: {} }, first);
  assert.equal(first.body.items.length, 1);
  assert.equal(calls[1].options.headers.Authorization, 'Bearer token');
  await route({ query: {} }, response());
  assert.equal(calls.length, 2);
  const invalid = response();
  await route({ query: { north: 'bad' } }, invalid);
  assert.equal(invalid.code, 400);
  router.close();
});

test('unconfigured ship feed and upstream failures are reported', async () => {
  const router = createTrackingRouter({ apiKey: '', clientId: '', clientSecret: '', enableFreeFeeds: false,
    fetchImpl: async () => ({ ok: false, status: 429, headers: { get: () => '60' } }) });
  const ships = response();
  handler(router, '/ships')({ query: {} }, ships);
  assert.equal(ships.body.status, 'unconfigured');
  const flights = response();
  await handler(router, '/flights')({ query: {} }, flights);
  assert.equal(flights.code, 429);
  router.close();
});

test('free keyless ADS-B aircraft and free AIS ship parsers work', async () => {
  const ac = normalizeAdsbAircraft([
    { hex: '800abc', flight: 'AIC101 ', lat: 15.85, lon: 74.5, alt_baro: 10000, gs: 200, track: 90 },
    { hex: '800def', flight: 'GND01', lat: 15.85, lon: 74.5, alt_baro: 'ground', gs: 10, track: 0 },
    { hex: 'out', flight: 'FAR', lat: 50, lon: 10, alt_baro: 30000, gs: 450, track: 180 },
  ], { south: 14, west: 73, north: 17, east: 76 });
  assert.equal(ac.length, 2);
  assert.equal(ac[0].name, 'AIC101');
  assert.ok(Math.abs(ac[0].altitudeM - 3048) < 1);
  assert.equal(ac[1].onGround, true);
  assert.equal(ac[1].altitudeM, 0);

  assert.deepEqual(
    normalizeOpenWatersShip({ type: 'event', mmsi: 257123456, lat: 59.1, lon: 10.5, sog: 12.5, true_heading: 511 }),
    { id: '257123456', name: '257123456', lat: 59.1, lon: 10.5, speedKnots: 12.5, heading: null }
  );

  const dg = normalizeDigitrafficShips({
    type: 'FeatureCollection',
    features: [{ geometry: { type: 'Point', coordinates: [24.96, 60.16] }, properties: { mmsi: 259545000, sog: 8.2, heading: 144 } }],
  });
  assert.deepEqual(dg, [{ id: '259545000', name: '259545000', lat: 60.16, lon: 24.96, speedKnots: 8.2, heading: 144 }]);

  const router = createTrackingRouter({
    apiKey: '', clientId: '', clientSecret: '', WebSocketImpl: null,
    fetchImpl: async (url) => {
      const s = String(url);
      if (s.includes('digitraffic')) {
        return { ok: true, json: async () => ({ features: [{ geometry: { type: 'Point', coordinates: [24.96, 60.16] }, properties: { mmsi: 259545000, sog: 8.2, heading: 144 } }] }) };
      }
      if (s.includes('airplanes.live')) {
        return { ok: true, json: async () => ({ ac: [{ hex: '800abc', flight: 'AIC101 ', lat: 15.85, lon: 74.5, alt_baro: 10000, gs: 200, track: 90 }] }) };
      }
      return { ok: false, status: 404 };
    },
  });
  const flights = response();
  await handler(router, '/flights')({ query: { south: '14', west: '73', north: '17', east: '76' } }, flights);
  assert.equal(flights.body.source, 'airplanes.live');
  assert.equal(flights.body.items.length, 1);

  await new Promise(r => setTimeout(r, 20));
  const ships = response();
  handler(router, '/ships')({ query: { south: '59', west: '20', north: '62', east: '27' } }, ships);
  assert.equal(ships.body.source, 'Digitraffic');
  assert.equal(ships.body.items.length, 1);
  router.close();
});
