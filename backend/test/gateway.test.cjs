const { test } = require('node:test');
const assert = require('node:assert/strict');
const os = require('node:os');
const path = require('node:path');
const { isPrivateOrLocalHost, createGatewayRouter } = require('../gateway.cjs');

test('SSRF guard allows LAN hosts and blocks public hosts', () => {
  assert.equal(isPrivateOrLocalHost('192.168.1.42'), true);
  assert.equal(isPrivateOrLocalHost('10.0.0.5'), true);
  assert.equal(isPrivateOrLocalHost('172.16.0.10'), true);
  assert.equal(isPrivateOrLocalHost('localhost'), true);
  assert.equal(isPrivateOrLocalHost('tv.local'), true);
  assert.equal(isPrivateOrLocalHost('8.8.8.8'), false);
  assert.equal(isPrivateOrLocalHost('10.example.com'), false);
  assert.equal(isPrivateOrLocalHost('172.32.0.1'), false);
});

test('gateway router enforces 6-digit PIN auth and 5-try lockout on /tv routes', async () => {
  const tmp = os.tmpdir();
  const router = createGatewayRouter({
    keyFile: path.join(tmp, `elly-test-keys-${Date.now()}.json`),
    authFile: path.join(tmp, `elly-test-auth-${Date.now()}.json`),
    authToken: '123456',
    requireAuthOnLoopback: true,
    pinMaxAttempts: 5,
    pinLockoutMs: 5000,
  });

  const authMiddleware = router.stack.find((l) => typeof l.match === 'function' && l.match('/tv/wol') && !l.route)?.handle;
  assert.ok(authMiddleware, 'TV auth middleware should be registered');

  const makeRes = () => ({
    code: 200,
    headers: {},
    body: null,
    set(k, v) { this.headers[k] = v; },
    status(c) { this.code = c; return this; },
    json(b) { this.body = b; return this; },
  });

  for (let i = 0; i < 4; i++) {
    const res = makeRes();
    let nextCalled = false;
    authMiddleware({ socket: { remoteAddress: '192.168.1.50' }, headers: { 'x-elly-token': '000000' } }, res, () => { nextCalled = true; });
    assert.equal(nextCalled, false);
    assert.equal(res.code, 401);
  }

  const locked = makeRes();
  authMiddleware({ socket: { remoteAddress: '192.168.1.50' }, headers: { 'x-elly-token': '000000' } }, locked, () => {});
  assert.equal(locked.code, 429);

  const okRes = makeRes();
  let okNext = false;
  authMiddleware({ socket: { remoteAddress: '192.168.1.51' }, headers: { 'x-elly-token': '123456' } }, okRes, () => { okNext = true; });
  assert.equal(okNext, true);

  router.closeAllSessions();
});
