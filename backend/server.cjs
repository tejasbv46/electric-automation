const express = require('express');
const cors = require('cors');
const fs = require('fs');
const path = require('path');
const { createCctvRouter } = require('./cctv/routes.cjs');
const { catalog } = require('./cctv/providers.cjs');
const { createTrackingRouter } = require('./tracking.cjs');
const { createGatewayRouter } = require('./gateway.cjs');

const IS_VERCEL = Boolean(process.env.VERCEL);
const KEY_FILE = path.join(process.cwd(), 'tv_key.json');

let savedKey = null;
if (!IS_VERCEL && fs.existsSync(KEY_FILE)) {
  try {
    const data = JSON.parse(fs.readFileSync(KEY_FILE, 'utf8'));
    savedKey = data.clientKey;
  } catch (e) {}
}

let lgtv = null;
if (!IS_VERCEL) {
  const createLgtv = require('lgtv2');
  console.log('Starting LG TV Proxy Server...');
  lgtv = createLgtv({
    url: 'wss://192.168.0.109:3001',
    clientKey: savedKey,
    wsconfig: { tlsOptions: { rejectUnauthorized: false } },
    saveKey: (key) => {
      savedKey = key;
      fs.writeFileSync(KEY_FILE, JSON.stringify({ clientKey: key }));
      console.log('🔑 New LG TV Client Key saved successfully!');
    }
  });
  lgtv.on('connect', () => {
    console.log('✅ Backend successfully connected and paired with LG TV!');
  });
  lgtv.on('error', err => {
    console.log('❌ LG TV Error:', err.message);
  });
}

const app = express();
app.use(cors());
app.use((req, res, next) => {
  if (req.headers['access-control-request-private-network']) {
    res.setHeader('Access-Control-Allow-Private-Network', 'true');
  }
  next();
});
app.use(express.json());
app.use('/api', createCctvRouter());
const tracking = createTrackingRouter();
app.use('/api/tracking', tracking);
const gatewayRouter = IS_VERCEL ? null : createGatewayRouter();
if (gatewayRouter) {
  app.use('/api', gatewayRouter);
}
process.on('exit', () => {
  tracking.close();
  gatewayRouter?.closeAllSessions?.();
});

app.get('/', (_req, res) => {
  res.json({
    ok: true,
    service: 'Elly IoT & Public Camera Backend',
    camerasLoaded: catalog.cameras.length,
    note: 'Keep this server running and launch the Flutter app in a second terminal with: flutter run -d chrome',
    endpoints: ['/api/cctv/health', '/api/cctv/sources', '/api/cctv/nearby', '/api/geocode', '/api/street-level/nearby'],
  });
});

app.get('/api/health', (_req, res) => {
  res.json({ ok: true, service: 'elly-iot-and-public-cameras-backend' });
});

app.post('/api/tv/command', (req, res) => {
  const { uri } = req.body;
  console.log('📥 Received command request from UI:', uri);
  
  if (!uri) return res.status(400).send({ error: 'Missing URI' });
  if (!lgtv) {
    return res.status(503).send({ error: 'LG TV local proxy is only available when running locally' });
  }
  
  lgtv.request(uri, (err, response) => {
    if (err) {
      console.log('❌ TV Command Error:', err.message);
      return res.status(500).send({ error: err.message });
    }
    console.log('✅ Command executed successfully on TV!', response);
    res.send({ status: 'success', response });
  });
});

const PORT = Number(process.env.PORT || 3001);

if (require.main === module) {
  app.listen(PORT, '0.0.0.0', () => {
    console.log(`🚀 Elly IoT & Multi-TV Gateway Server running on http://localhost:${PORT}`);
    if (gatewayRouter?.gatewayPin) {
      console.log(`🔐 LAN Pairing PIN (for phones on Wi-Fi): ${gatewayRouter.gatewayPin}`);
    }
    if (process.env.SKIP_CCTV_PRELOAD !== '1') {
      catalog.ensureLoaded().catch((err) => {
        console.warn('[CCTV Catalog] Background warmup error:', err?.message || err);
      });
    }
  });
}

module.exports = app;
