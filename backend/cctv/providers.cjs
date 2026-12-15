'use strict';

const fs = require('node:fs');
const path = require('node:path');
const C = require('./constants.cjs');
const {
  pinnedCameraUrl,
  fetchPinned,
  readResponseBytesCapped,
  readResponseTextCapped,
  readResponseJsonCapped,
  safeCancelBody,
} = require('./security.cjs');

const DATA_DIR = path.join(__dirname, 'data');

const COMPASS_HEADINGS = {
  N: 0, NB: 0, NORTH: 0, NORTHBOUND: 0,
  NE: 45, NORTHEAST: 45,
  E: 90, EB: 90, EAST: 90, EASTBOUND: 90,
  SE: 135, SOUTHEAST: 135,
  S: 180, SB: 180, SOUTH: 180, SOUTHBOUND: 180,
  SW: 225, SOUTHWEST: 225,
  W: 270, WB: 270, WEST: 270, WESTBOUND: 270,
  NW: 315, NORTHWEST: 315,
};

function parseHeading(text, allowBare = true) {
  const s = String(text || '').toUpperCase();
  const re = allowBare
    ? /\b(NORTHBOUND|SOUTHBOUND|EASTBOUND|WESTBOUND|NORTHEAST|NORTHWEST|SOUTHEAST|SOUTHWEST|NB|SB|EB|WB|NE|NW|SE|SW|N|S|E|W)\b/
    : /\b(NORTHBOUND|SOUTHBOUND|EASTBOUND|WESTBOUND|NB|SB|EB|WB)\b/;
  const m = re.exec(s);
  return m ? COMPASS_HEADINGS[m[1]] : null;
}

function decodeHtmlEntities(str) {
  return String(str || '')
    .replace(/&#(\d+);/g, (_, d) => String.fromCharCode(Number(d)))
    .replace(/&#x([0-9a-f]+);/gi, (_, h) => String.fromCharCode(parseInt(h, 16)))
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"');
}

function makeCamera({
  id,
  name,
  street = '',
  city = '',
  state = '',
  country = '',
  countryCode = '',
  provider = '',
  license = '',
  credit = '',
  lat,
  lon,
  feedType = 'image',
  url = '',
  snapshotUrl = '',
  headingDeg = null,
  sourceKind = '',
  frameRefreshMs = 60000,
  status = 'unknown',
}) {
  return {
    id,
    name: String(name || id).replace(/\s+/g, ' ').trim(),
    street: String(street || '').replace(/\s+/g, ' ').trim(),
    city: String(city || '').replace(/\s+/g, ' ').trim(),
    state: String(state || '').replace(/\s+/g, ' ').trim(),
    country: String(country || '').trim(),
    countryCode: String(countryCode || '').toUpperCase().trim(),
    provider: String(provider || '').trim(),
    license: String(license || '').trim(),
    credit: String(credit || '').trim(),
    lat,
    lon,
    feedType,
    _upstreamUrl: url,
    _snapshotUrl: snapshotUrl || (feedType === 'image' ? url : ''),
    headingDeg: Number.isFinite(headingDeg) ? headingDeg : null,
    sourceKind,
    frameRefreshMs: Math.max(C.MIN_FRAME_REFRESH_MS, Number(frameRefreshMs) || 60000),
    status,
    lastCheckedAt: null,
    lastUpdatedAt: null,
    lastError: null,
  };
}

// ---------------------------------------------------------------------------
// 1. TfL JamCams (London, United Kingdom) — JPEG snapshots + MP4 clips
// ---------------------------------------------------------------------------
async function loadTflCameras() {
  const { response } = await fetchPinned(C.TFL_CAMERAS_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`TfL HTTP ${response.status}`);
  }
  const places = await readResponseJsonCapped(response, 6 * 1024 * 1024);
  if (!Array.isArray(places)) return [];

  const cameras = [];
  for (const place of places) {
    const props = {};
    for (const p of place?.additionalProperties || []) {
      if (p?.key) props[p.key] = p.value;
    }
    if (String(props.available).toLowerCase() !== 'true') continue;
    const lat = C.toFiniteNumber(place?.lat);
    const lon = C.toFiniteNumber(place?.lon);
    if (!C.inBox(lat, lon, 51.2, 51.75, -0.6, 0.35)) continue;

    const imageUrl = pinnedCameraUrl(props.imageUrl, C.TFL_IMAGE_ORIGIN);
    const videoUrl = pinnedCameraUrl(props.videoUrl, C.TFL_IMAGE_ORIGIN);
    if (!imageUrl) continue;

    const rawId = String(place?.id || '').replace(/^JamCams_/, '').trim();
    if (!rawId || !/^[A-Za-z0-9_.-]{1,40}$/.test(rawId)) continue;

    cameras.push(
      makeCamera({
        id: `tfl-${rawId}`,
        name: place?.commonName || `London JamCam ${rawId}`,
        street: place?.commonName || '',
        city: 'London',
        state: 'Greater London',
        country: 'United Kingdom',
        countryCode: 'GB',
        provider: 'Transport for London',
        license: 'Powered by TfL Open Data (Open Government Licence)',
        lat,
        lon,
        feedType: videoUrl ? 'mp4' : 'image',
        url: videoUrl || imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'tfl-open-data',
        frameRefreshMs: 120000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 2. DelDOT (Delaware, USA) — Live HLS Video Streams
// ---------------------------------------------------------------------------
async function loadDeldotCameras() {
  const { response } = await fetchPinned(C.DELDOT_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`DelDOT HTTP ${response.status}`);
  }
  const payload = await readResponseJsonCapped(response, 3 * 1024 * 1024);
  const rows = Array.isArray(payload?.videoCameras) ? payload.videoCameras : [];
  const cameras = [];
  const seen = new Set();

  for (const row of rows) {
    if (String(row?.status).toLowerCase() !== 'active') continue;
    const lat = C.toFiniteNumber(row?.lat);
    const lon = C.toFiniteNumber(row?.lon);
    if (!C.inBox(lat, lon, 38.4, 39.9, -75.85, -75.0)) continue;

    let stream;
    try {
      stream = new URL(String(row?.urls?.m3u8s || ''));
    } catch {
      continue;
    }
    if (
      stream.protocol !== 'https:' ||
      stream.hostname !== C.DELDOT_STREAM_HOST ||
      stream.username ||
      stream.password ||
      !/^\/live\/[A-Za-z0-9_.-]+\/playlist\.m3u8$/.test(stream.pathname)
    ) {
      continue;
    }

    const rawId = String(row?.id || '').trim();
    if (!/^[A-Za-z0-9_-]{1,80}$/.test(rawId)) continue;
    const id = `deldot-${rawId.toLowerCase()}`;
    if (seen.has(id)) continue;
    seen.add(id);

    const title = String(row?.title || '').trim() || `DelDOT ${rawId}`;
    const county = String(row?.county || '').trim();

    cameras.push(
      makeCamera({
        id,
        name: title,
        street: title,
        city: county ? `${county} County` : 'Delaware',
        state: 'Delaware',
        country: 'United States',
        countryCode: 'US',
        provider: 'DelDOT',
        license: 'Public Delaware DOT Traffic Camera (tmc.deldot.gov)',
        lat,
        lon,
        feedType: 'hls',
        url: stream.href,
        snapshotUrl: '',
        headingDeg: parseHeading(title, false),
        sourceKind: 'deldot-open-data',
        frameRefreshMs: 15000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 3. Statens vegvesen (Norway) — Live HLS Video Streams + Stills
// ---------------------------------------------------------------------------
async function loadVegvesenCameras() {
  const { response } = await fetchPinned(C.VEGVESEN_URL, {
    headers: { Accept: 'application/geo+json,application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Vegvesen HTTP ${response.status}`);
  }
  const payload = await readResponseJsonCapped(response, 6 * 1024 * 1024);
  const features = Array.isArray(payload?.features) ? payload.features : [];
  const cameras = [];
  const seen = new Set();

  for (const f of features) {
    const props = f?.properties || {};
    const avail = String(props['status.stillImageAvailability'] ?? '').trim();
    if (avail && avail !== 'videoOrImagesAvailable') continue;
    const coords = f?.geometry?.coordinates;
    const lon = C.toFiniteNumber(coords?.[0]);
    const lat = C.toFiniteNumber(coords?.[1]);
    if (!C.inBox(lat, lon, 57.7, 71.5, 4.0, 31.5)) continue;

    const rawId = String(props.cameraId ?? '').trim();
    if (!/^[A-Za-z0-9_-]{1,40}$/.test(rawId)) continue;
    const imageUrl = pinnedCameraUrl(props.stillImageUrl, C.VEGVESEN_IMAGE_ORIGIN);
    if (!imageUrl) continue;

    const id = `no-vegvesen-${rawId.toLowerCase()}`;
    if (seen.has(id)) continue;
    seen.add(id);

    const place = String(props.description ?? '').trim() || `Kamera ${rawId}`;
    const towards = String(props.orientationDescription ?? '').trim();
    const road = String(props.roadNumber ?? '').trim();
    const label = road ? `${road} ${place}` : place;
    const fullName = towards && towards !== place ? `${label} -> ${towards}` : label;

    const expectedHls = C.VEGVESEN_VIDEO_URL(rawId);
    const hasHls =
      Number(props.videoServiceLevel) > 0 &&
      String(props.videoEncodingStandard ?? '').toLowerCase() === 'hls' &&
      String(props.videoUrl ?? '').trim() === expectedHls;

    cameras.push(
      makeCamera({
        id,
        name: fullName,
        street: label,
        city: 'Norway',
        state: 'Norway',
        country: 'Norway',
        countryCode: 'NO',
        provider: 'Statens vegvesen',
        license: 'Norwegian Licence for Open Government Data (NLOD)',
        lat,
        lon,
        feedType: hasHls ? 'hls' : 'image',
        url: hasHls ? expectedHls : imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'vegvesen-datex',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 4. Austin Mobility (Texas, USA)
// ---------------------------------------------------------------------------
async function loadAustinCameras() {
  const { response } = await fetchPinned(C.AUSTIN_CAMERAS_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Austin HTTP ${response.status}`);
  }
  const rows = await readResponseJsonCapped(response, 3 * 1024 * 1024);
  if (!Array.isArray(rows)) return [];
  const cameras = [];
  for (const row of rows) {
    const camId = String(row?.camera_id || '').trim();
    if (!/^[A-Za-z0-9_-]{1,32}$/.test(camId)) continue;
    const coords = row?.location?.coordinates;
    const lon = C.toFiniteNumber(coords?.[0]);
    const lat = C.toFiniteNumber(coords?.[1]);
    if (!C.inBox(lat, lon, 29.8, 30.8, -98.3, -97.2)) continue;
    const imageUrl = `${C.AUSTIN_IMAGE_ORIGIN}${camId}.jpg`;
    const name = String(row?.location_name || '').trim() || `Austin Camera ${camId}`;
    cameras.push(
      makeCamera({
        id: `aus-${camId}`,
        name,
        street: name,
        city: 'Austin',
        state: 'Texas',
        country: 'United States',
        countryCode: 'US',
        provider: 'Austin Mobility',
        license: 'City of Austin Open Data (Public Domain)',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'austin-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 5. Caltrans (California D3, D4, D7, D11, USA)
// ---------------------------------------------------------------------------
async function loadCaltransCameras() {
  const settled = await Promise.allSettled(
    C.CALTRANS_DISTRICTS.map(async (district) => {
      const { response } = await fetchPinned(C.CALTRANS_LIST_URL(district), {
        headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
        timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
      });
      if (!response.ok) {
        await safeCancelBody(response);
        throw new Error(`Caltrans D${district} HTTP ${response.status}`);
      }
      const payload = await readResponseJsonCapped(response, 5 * 1024 * 1024);
      return { district, rows: Array.isArray(payload?.data) ? payload.data : [] };
    }),
  );

  const cameras = [];
  const seen = new Set();
  for (const res of settled) {
    if (res.status !== 'fulfilled') continue;
    const { district, rows } = res.value;
    for (const row of rows) {
      const cctv = row?.cctv;
      if (!cctv || String(cctv.inService).toLowerCase() !== 'true') continue;
      const loc = cctv.location || {};
      const lat = C.toFiniteNumber(loc.latitude);
      const lon = C.toFiniteNumber(loc.longitude);
      if (!C.inBox(lat, lon, 32.3, 42.1, -124.5, -114.0)) continue;

      const imageUrl = pinnedCameraUrl(
        cctv.imageData?.static?.currentImageURL,
        `https://${C.CALTRANS_ALLOWED_HOST}/`,
      );
      if (!imageUrl) continue;

      const locationName = String(loc.locationName || '').trim();
      const codeMatch = /^([A-Za-z0-9_-]+)\s*--/.exec(locationName);
      const code = (codeMatch ? codeMatch[1] : `idx${cameras.length}`).toLowerCase();
      const id = `ca-d${district}-${code}`;
      if (seen.has(id)) continue;
      seen.add(id);

      const cleanLabel =
        locationName.replace(/^([A-Za-z0-9_-]+)\s*--\s*/, '') ||
        `Caltrans D${district} ${code}`;
      const city = String(loc.nearbyPlace || C.CALTRANS_DISTRICT_CITIES[district] || 'California');

      cameras.push(
        makeCamera({
          id,
          name: cleanLabel,
          street: cleanLabel,
          city,
          state: 'California',
          country: 'United States',
          countryCode: 'US',
          provider: 'Caltrans',
          license: 'Public Caltrans CCTV Data (dot.ca.gov)',
          lat,
          lon,
          feedType: 'image',
          url: imageUrl,
          snapshotUrl: imageUrl,
          headingDeg: parseHeading(loc.direction, true),
          sourceKind: 'caltrans-open-data',
          frameRefreshMs: 60000,
        }),
      );
    }
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 6. TxDOT (Texas Districts, USA) — JSON base64 snapshot endpoint
// ---------------------------------------------------------------------------
async function loadTxdotCameras() {
  const settled = await Promise.allSettled(
    C.TXDOT_DISTRICTS.map(async (district) => {
      const { response } = await fetchPinned(C.TXDOT_LIST_URL(district), {
        headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
        timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
      });
      if (!response.ok) {
        await safeCancelBody(response);
        throw new Error(`TxDOT ${district} HTTP ${response.status}`);
      }
      const payload = await readResponseJsonCapped(response, 3 * 1024 * 1024);
      return { district, payload };
    }),
  );

  const cameras = [];
  const seen = new Set();
  for (const res of settled) {
    if (res.status !== 'fulfilled') continue;
    const { district, payload } = res.value;
    const byRoadway = payload?.roadwayCctvStatuses;
    if (!byRoadway || typeof byRoadway !== 'object') continue;
    for (const rows of Object.values(byRoadway)) {
      if (!Array.isArray(rows)) continue;
      for (const row of rows) {
        if (String(row?.statusDescription || '') !== 'Device Online') continue;
        if (row?.hasSnapshot === false) continue;
        const lat = C.toFiniteNumber(row?.latitude);
        const lon = C.toFiniteNumber(row?.longitude);
        if (!C.inBox(lat, lon, 25.8, 36.6, -106.7, -93.4)) continue;
        const icdId = String(row?.icd_Id || '').trim();
        if (!icdId) continue;
        const id = `txdot-${district.toLowerCase()}-${Buffer.from(icdId, 'utf8').toString('base64url')}`;
        if (seen.has(id)) continue;
        seen.add(id);

        const snap = new URL(C.TXDOT_SNAPSHOT_URL);
        snap.searchParams.set('icdId', icdId);
        snap.searchParams.set('districtCode', district);
        const name = String(row?.name || icdId).trim();

        cameras.push(
          makeCamera({
            id,
            name,
            street: String(row?.equipLoc?.roadway || name),
            city: C.TXDOT_DISTRICT_NAMES[district] || district,
            state: 'Texas',
            country: 'United States',
            countryCode: 'US',
            provider: 'TxDOT',
            license: 'Public TxDOT Traffic Camera Data (its.txdot.gov)',
            lat,
            lon,
            feedType: 'image',
            url: snap.href,
            snapshotUrl: snap.href,
            headingDeg: parseHeading(name, false),
            sourceKind: 'txdot-its',
            frameRefreshMs: 60000,
          }),
        );
      }
    }
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 7. King County & WSDOT (Washington State, USA) & NYC DOT (New York, USA)
// ---------------------------------------------------------------------------
async function loadKingCountyCameras() {
  const { response } = await fetchPinned(C.KING_COUNTY_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`KingCounty HTTP ${response.status}`);
  }
  const payload = await readResponseJsonCapped(response, 2 * 1024 * 1024);
  const rows = Array.isArray(payload?.features) ? payload.features : [];
  const cameras = [];
  for (const row of rows) {
    const attrs = row?.properties || {};
    const rawId = attrs.AssetID;
    if (!Number.isSafeInteger(rawId) || rawId <= 0) continue;
    if (attrs.Live !== 1 || String(attrs.CurrentStatus || '').trim() !== 'Active') continue;
    if (String(attrs.Owner || '').trim() === 'WSDOT') continue;
    const upgraded = String(attrs.ImageURL || '')
      .trim()
      .replace(/^http:\/\/info\.kingcounty\.gov\//, 'https://info.kingcounty.gov/');
    const imageUrl = pinnedCameraUrl(upgraded, C.KING_COUNTY_IMAGE_ORIGIN);
    if (!imageUrl) continue;
    const coords = row?.geometry?.coordinates || [];
    const lon = C.toFiniteNumber(coords[0]);
    const lat = C.toFiniteNumber(coords[1]);
    if (!C.inBox(lat, lon, 47.05, 47.82, -122.6, -121.0)) continue;
    const name = String(attrs.Location || `King County ${rawId}`).trim();
    cameras.push(
      makeCamera({
        id: `kingcounty-${rawId}`,
        name,
        street: name,
        city: 'King County / Seattle',
        state: 'Washington',
        country: 'United States',
        countryCode: 'US',
        provider: 'King County Road Services',
        license: 'King County GIS Open Data',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'kingcounty-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadWsdotCameras() {
  const { response } = await fetchPinned(C.WSDOT_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`WSDOT HTTP ${response.status}`);
  }
  const buf = await readResponseBytesCapped(response, 4 * 1024 * 1024);
  const payload = JSON.parse(new TextDecoder('windows-1252').decode(buf));
  const rows = Array.isArray(payload?.features) ? payload.features : [];
  const cameras = [];
  for (const row of rows) {
    const attrs = row?.attributes || {};
    const rawId = attrs.CameraID;
    if (!Number.isSafeInteger(rawId) || rawId <= 0) continue;
    const imageUrl = pinnedCameraUrl(attrs.ImageURL, C.WSDOT_IMAGE_ORIGIN);
    if (!imageUrl) continue;
    const x = row?.geometry?.x;
    const y = row?.geometry?.y;
    if (!Number.isFinite(x) || !Number.isFinite(y)) continue;
    const { lat, lon } = C.webMercatorToWgs84(x, y);
    if (!C.inBox(lat, lon, 45.4, 49.1, -124.9, -116.8)) continue;
    const title = String(attrs.CameraTitle || `WSDOT ${rawId}`).trim();
    cameras.push(
      makeCamera({
        id: `wsdot-${rawId}`,
        name: title,
        street: title,
        city: 'Washington State',
        state: 'Washington',
        country: 'United States',
        countryCode: 'US',
        provider: 'WSDOT',
        license: 'WSDOT Travel Center Open Data',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        headingDeg: parseHeading(attrs.CompassDirection, true),
        sourceKind: 'wsdot-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadNycCameras() {
  const { response } = await fetchPinned(C.NYC_CAMERAS_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`NYC HTTP ${response.status}`);
  }
  const rows = await readResponseJsonCapped(response, 3 * 1024 * 1024);
  if (!Array.isArray(rows)) return [];
  const cameras = [];
  for (const r of rows) {
    const online = r?.isOnline === true || String(r?.isOnline).toLowerCase() === 'true';
    if (!online) continue;
    const lat = C.toFiniteNumber(r?.latitude);
    const lon = C.toFiniteNumber(r?.longitude);
    if (!C.inBox(lat, lon, 40.48, 40.95, -74.28, -73.68)) continue;
    const uuid = String(r?.id ?? '').trim();
    if (!/^[A-Za-z0-9-]{8,64}$/.test(uuid)) continue;
    const imageUrl = `${C.NYC_IMAGE_ORIGIN}${uuid}/image`;
    const name = String(r?.name || `NYC ${uuid}`).trim();
    cameras.push(
      makeCamera({
        id: `nyc-${uuid.toLowerCase()}`,
        name,
        street: name,
        city: String(r?.area || 'New York City').trim(),
        state: 'New York',
        country: 'United States',
        countryCode: 'US',
        provider: 'NYC DOT',
        license: 'Public NYC DOT Traffic Management Center',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'nyc-dot-tmc',
        frameRefreshMs: 30000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 8. Canada: DriveBC, Calgary, Toronto RESCU
// ---------------------------------------------------------------------------
async function loadDriveBcCameras() {
  const { response } = await fetchPinned(C.DRIVEBC_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`DriveBC HTTP ${response.status}`);
  }
  const rows = await readResponseJsonCapped(response, 4 * 1024 * 1024);
  if (!Array.isArray(rows)) return [];
  const cameras = [];
  for (const row of rows) {
    if (row?.is_on !== true || row?.should_appear !== true) continue;
    if (!Number.isSafeInteger(row?.id) || row.id <= 0) continue;
    const coords = row?.location?.coordinates || [];
    const lon = C.toFiniteNumber(coords[0]);
    const lat = C.toFiniteNumber(coords[1]);
    if (!C.inBox(lat, lon, 48.2, 60.1, -139.1, -114.0)) continue;
    const imageUrl = C.DRIVEBC_IMAGE_URL(row.id);
    const region = String(row?.region_name || 'British Columbia').trim();
    const name = String(row?.name || `DriveBC ${row.id}`).trim();
    cameras.push(
      makeCamera({
        id: `drivebc-${row.id}`,
        name,
        street: name,
        city: region,
        state: 'British Columbia',
        country: 'Canada',
        countryCode: 'CA',
        provider: 'DriveBC',
        license: 'Open Government Licence – British Columbia',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        headingDeg: parseHeading(row?.orientation, true),
        sourceKind: 'drivebc-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadCalgaryCameras() {
  const { response } = await fetchPinned(C.CALGARY_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Calgary HTTP ${response.status}`);
  }
  const rows = await readResponseJsonCapped(response, 2 * 1024 * 1024);
  if (!Array.isArray(rows)) return [];
  const cameras = [];
  const seen = new Set();
  for (const r of rows) {
    const coords = r?.point?.coordinates || [];
    const lon = C.toFiniteNumber(coords[0]);
    const lat = C.toFiniteNumber(coords[1]);
    if (!C.inBox(lat, lon, 50.8, 51.3, -114.4, -113.8)) continue;
    const rawUrl = String(r?.camera_url?.url || '').trim().replace(/^http:\/\//, 'https://');
    const imageUrl = pinnedCameraUrl(rawUrl, C.CALGARY_IMAGE_ORIGIN);
    if (!imageUrl) continue;
    const stem = path.posix.basename(new URL(imageUrl).pathname).replace(/\.jpe?g$/i, '');
    if (!stem) continue;
    const id = `calgary-${stem.toLowerCase()}`;
    if (seen.has(id)) continue;
    seen.add(id);
    const name = String(r?.camera_location || `Calgary ${stem}`).trim();
    cameras.push(
      makeCamera({
        id,
        name,
        street: name,
        city: 'Calgary',
        state: 'Alberta',
        country: 'Canada',
        countryCode: 'CA',
        provider: 'The City of Calgary',
        license: 'Open Government Licence – City of Calgary',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'calgary-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadTorontoCameras() {
  const { response } = await fetchPinned(C.TORONTO_URL, {
    headers: { Accept: 'application/json,text/javascript', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Toronto HTTP ${response.status}`);
  }
  const text = await readResponseTextCapped(response, 2 * 1024 * 1024);
  const unwrapped = /^\w+\(([\s\S]*)\);?$/.exec(text.trim())?.[1] ?? text.trim();
  const parsed = JSON.parse(unwrapped);
  const rows = parsed?.Data || parsed?.data || [];
  if (!Array.isArray(rows)) return [];
  const cameras = [];
  for (const r of rows) {
    const number = String(r?.Number ?? r?.number ?? '').trim();
    if (!/^\d{1,6}$/.test(number)) continue;
    const lat = C.toFiniteNumber(r?.Latitude ?? r?.latitude);
    const lon = C.toFiniteNumber(r?.Longitude ?? r?.longitude);
    if (!C.inBox(lat, lon, 43.55, 43.9, -79.7, -79.05)) continue;
    const imageUrl = `${C.TORONTO_IMAGE_ORIGIN}loc${number}.jpg`;
    const name = String(r?.Name ?? r?.name ?? `Toronto ${number}`).trim();
    cameras.push(
      makeCamera({
        id: `toronto-${number}`,
        name,
        street: name,
        city: 'Toronto',
        state: 'Ontario',
        country: 'Canada',
        countryCode: 'CA',
        provider: 'City of Toronto RESCU',
        license: 'Open Government Licence – Toronto',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'toronto-rescu-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 9. Fintraffic (Finland), Iceland, Catalonia (Spain), A22 (Italy), Tarktee (Estonia)
// ---------------------------------------------------------------------------
async function loadFintrafficCameras() {
  const { response } = await fetchPinned(C.FINTRAFFIC_URL, {
    headers: {
      Accept: 'application/json',
      'Digitraffic-User': C.USER_AGENT,
      'User-Agent': C.USER_AGENT,
    },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Fintraffic HTTP ${response.status}`);
  }
  const payload = await readResponseJsonCapped(response, 3 * 1024 * 1024);
  const features = Array.isArray(payload?.features) ? payload.features : [];
  const cameras = [];
  for (const f of features) {
    const props = f?.properties || {};
    const stationId = String(props.id || '').trim();
    if (!stationId || String(props.collectionStatus || '').toUpperCase() !== 'GATHERING') continue;
    const coords = f?.geometry?.coordinates || [];
    const lon = C.toFiniteNumber(coords[0]);
    const lat = C.toFiniteNumber(coords[1]);
    if (!C.inBox(lat, lon, 59.5, 70.2, 19.0, 31.6)) continue;
    for (const preset of props.presets || []) {
      if (preset?.inCollection !== true) continue;
      const presetId = String(preset?.id || '').trim();
      if (!/^C\d{7}$/.test(presetId)) continue;
      const imageUrl = `${C.FINTRAFFIC_IMAGE_ORIGIN}${presetId}.jpg`;
      const name = String(props.names?.fi || props.name || stationId).replace(/_/g, ' ').trim();
      const viewName = String(preset.presentationName || '').trim();
      cameras.push(
        makeCamera({
          id: `fi-${presetId.toLowerCase()}`,
          name: viewName ? `${name} (${viewName})` : name,
          street: name,
          city: 'Finland',
          state: 'Finland',
          country: 'Finland',
          countryCode: 'FI',
          provider: 'Fintraffic',
          license: 'Fintraffic / digitraffic.fi (CC BY 4.0)',
          lat,
          lon,
          feedType: 'image',
          url: imageUrl,
          snapshotUrl: imageUrl,
          sourceKind: 'fintraffic-open-data',
          frameRefreshMs: 60000,
        }),
      );
      break; // one main preset per station for clean density
    }
  }
  return cameras;
}

async function loadIcelandCameras() {
  const { response } = await fetchPinned(C.ICELAND_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Iceland HTTP ${response.status}`);
  }
  const rows = await readResponseJsonCapped(response, 2 * 1024 * 1024);
  if (!Array.isArray(rows)) return [];
  const cameras = [];
  const seen = new Set();
  for (const r of rows) {
    const url = pinnedCameraUrl(r?.Slod, C.ICELAND_IMAGE_ORIGIN);
    if (!url || !/\.jpe?g$/i.test(url)) continue;
    const lat = C.toFiniteNumber(r?.Breidd);
    const lon = C.toFiniteNumber(r?.Lengd);
    if (!C.inBox(lat, lon, 63.2, 66.7, -24.6, -13.2)) continue;
    const stem = path.posix.basename(new URL(url).pathname).replace(/\.jpe?g$/i, '').toLowerCase();
    if (!/^[a-z0-9_-]+$/.test(stem)) continue;
    const id = `is-vegagerdin-${stem}`;
    if (seen.has(id)) continue;
    seen.add(id);
    const name = String(r?.Skyring || r?.Myndavel || stem).replace(/\s+/g, ' ').trim();
    cameras.push(
      makeCamera({
        id,
        name,
        street: name,
        city: 'Iceland',
        state: 'Iceland',
        country: 'Iceland',
        countryCode: 'IS',
        provider: 'Vegagerðin (IRCA)',
        license: 'IRCA Road Camera Images (CC BY 4.0)',
        lat,
        lon,
        feedType: 'image',
        url,
        snapshotUrl: url,
        sourceKind: 'iceland-vegagerdin',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadCataloniaCameras() {
  const { response } = await fetchPinned(C.CATALONIA_URL, {
    headers: { Accept: 'application/xml,text/xml,*/*', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`Catalonia HTTP ${response.status}`);
  }
  const xml = await readResponseTextCapped(response, 2 * 1024 * 1024);
  const blockRe = /<gml:featureMember>([\s\S]*?)<\/gml:featureMember>/g;
  const tag = (block, name) => {
    const m = new RegExp(`<cite:${name}>([^<]*)<\\/cite:${name}>`).exec(block);
    return m ? decodeHtmlEntities(m[1]) : '';
  };

  const cameras = [];
  const seen = new Set();
  let match;
  while ((match = blockRe.exec(xml)) !== null) {
    const block = match[1];
    const coordsMatch = /<gml:coordinates[^>]*>([^<]+)<\/gml:coordinates>/.exec(block);
    if (!coordsMatch) continue;
    const [lonRaw, latRaw] = coordsMatch[1].split(',');
    const lat = C.toFiniteNumber(latRaw);
    const lon = C.toFiniteNumber(lonRaw);
    if (!C.inBox(lat, lon, 40.4, 42.95, 0.1, 3.4)) continue;

    let parsed;
    try {
      parsed = new URL(tag(block, 'link').trim());
    } catch {
      continue;
    }
    if (parsed.username || parsed.password || parsed.port) continue;
    const dir = C.CATALONIA_IMAGE_HOSTS.get(parsed.hostname);
    if (!dir || !parsed.pathname.startsWith(dir)) continue;

    let imageUrl;
    if (parsed.hostname === 'mct.gencat.cat') {
      const camId = parsed.searchParams.get('sctidcam');
      if (!camId || !/^[A-Za-z0-9_.-]+$/.test(camId)) continue;
      // Only HTTPS hosts are accepted by strict HTTPS policy except SCT RenderService
      const u = new URL('http://mct.gencat.cat/mct2bo/TransitCamera');
      u.searchParams.set('nom', camId);
      u.searchParams.set('visualitzacio', 'imatge');
      imageUrl = u.href;
    } else {
      parsed.protocol = 'https:';
      imageUrl = parsed.href;
    }

    const stem = path.posix.basename(parsed.pathname).replace(/[^A-Za-z0-9_-]/g, '');
    const paramCam = parsed.searchParams.get('sctidcam') || stem || String(cameras.length);
    const id = `cat-${paramCam.toLowerCase().replace(/[^a-z0-9_-]/g, '')}`;
    if (seen.has(id)) continue;
    seen.add(id);

    const road = tag(block, 'carretera').trim();
    const city = tag(block, 'municipi').trim() || 'Catalonia';
    cameras.push(
      makeCamera({
        id,
        name: road ? `${road} — ${city}` : city,
        street: road,
        city,
        state: 'Catalonia',
        country: 'Spain',
        countryCode: 'ES',
        provider: 'Servei Català de Trànsit',
        license: 'Servei Català de Trànsit Open Data (Gencat)',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'catalonia-open-data',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadA22Cameras() {
  const { response } = await fetchPinned(C.A22_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`A22 HTTP ${response.status}`);
  }
  const payload = await readResponseJsonCapped(response, 2 * 1024 * 1024);
  const items = Array.isArray(payload?.Items) ? payload.Items : [];
  const cameras = [];
  const seen = new Set();
  for (const item of items) {
    if (item?.Active === false || String(item?.Source || '').toLowerCase() !== 'a22') continue;
    const gps = Array.isArray(item?.GpsInfo) ? item.GpsInfo[0] : null;
    const lat = C.toFiniteNumber(gps?.Latitude);
    const lon = C.toFiniteNumber(gps?.Longitude);
    if (!C.inBox(lat, lon, 44.5, 47.1, 10.6, 11.7)) continue;
    const km = String(item?.Mapping?.a22?.km ?? '').trim();
    if (!/^\d{1,3}$/.test(km)) continue;
    const imageUrl = `${C.A22_IMAGE_ORIGIN}km${Number(km)}.jpg`;
    const id = `it-a22-km${Number(km)}`;
    if (seen.has(id)) continue;
    seen.add(id);
    const place = String(item?.Shortname ?? item?.Webcamname?.it ?? `Km ${km}`).trim();
    cameras.push(
      makeCamera({
        id,
        name: `A22 ${place} (km ${Number(km)})`,
        street: `A22 Autostrada del Brennero km ${Number(km)}`,
        city: place,
        state: 'Trentino-Alto Adige / Veneto',
        country: 'Italy',
        countryCode: 'IT',
        provider: 'Autostrada del Brennero',
        license: 'Autostrada del Brennero via Open Data Hub (NOI Techpark)',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'a22-opendatahub',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 10. Australia (NSW) & Hong Kong (HK Transport Dept)
// ---------------------------------------------------------------------------
async function loadNswCameras() {
  const { response } = await fetchPinned(C.NSW_URL, {
    headers: { Accept: 'application/json', 'User-Agent': C.NSW_USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`NSW HTTP ${response.status}`);
  }
  const payload = await readResponseJsonCapped(response, 2 * 1024 * 1024);
  const features = Array.isArray(payload?.features) ? payload.features : [];
  const cameras = [];
  for (const f of features) {
    const rawId = String(f?.id || '').trim();
    if (!/^[A-Za-z0-9_-]{1,40}$/.test(rawId)) continue;
    const coords = f?.geometry?.coordinates || [];
    const lon = C.toFiniteNumber(coords[0]);
    const lat = C.toFiniteNumber(coords[1]);
    if (!C.inBox(lat, lon, -37.6, -28.0, 140.8, 153.8)) continue;
    const props = f?.properties || {};
    const imageUrl = pinnedCameraUrl(props.href, C.NSW_IMAGE_ORIGIN);
    if (!imageUrl) continue;
    const title = String(props.title || `NSW ${rawId}`).trim();
    const view = String(props.view || '').trim();
    cameras.push(
      makeCamera({
        id: `nsw-${rawId}`,
        name: view ? `${title} — ${view}` : title,
        street: title,
        city: String(props.region || 'New South Wales').replace(/_/g, ' '),
        state: 'New South Wales',
        country: 'Australia',
        countryCode: 'AU',
        provider: 'Live Traffic NSW',
        license: 'Transport for NSW Open Data (CC BY 4.0)',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        headingDeg: parseHeading(String(props.direction || '').replace(/-/g, ''), true),
        sourceKind: 'nsw-livetraffic',
        frameRefreshMs: 60000,
      }),
    );
  }
  return cameras;
}

async function loadHkCameras() {
  const { response } = await fetchPinned(C.HK_LOCATIONS_URL, {
    headers: { Accept: 'application/xml,text/xml,*/*', 'User-Agent': C.USER_AGENT },
    timeoutMs: C.SOURCE_FETCH_TIMEOUT_MS,
  });
  if (!response.ok) {
    await safeCancelBody(response);
    throw new Error(`HK HTTP ${response.status}`);
  }
  const xml = await readResponseTextCapped(response, 3 * 1024 * 1024);
  const blockRe = /<image>([\s\S]*?)<\/image>/gi;
  const tag = (b, k) => {
    const m = new RegExp(`<${k}>([\\s\\S]*?)<\\/${k}>`, 'i').exec(b);
    return m ? decodeHtmlEntities(m[1]).trim() : '';
  };
  const cameras = [];
  let m;
  while ((m = blockRe.exec(xml)) !== null) {
    const b = m[1];
    const key = tag(b, 'key');
    if (!/^[A-Za-z0-9_-]{2,20}$/.test(key)) continue;
    const lat = C.toFiniteNumber(tag(b, 'latitude'));
    const lon = C.toFiniteNumber(tag(b, 'longitude'));
    if (!C.inBox(lat, lon, 22.1, 22.6, 113.8, 114.5)) continue;
    const imageUrl = `${C.HK_IMAGE_ORIGIN}${key}.jpg`;
    const desc = tag(b, 'description') || `HK Camera ${key}`;
    const region = tag(b, 'region') || 'Hong Kong';
    cameras.push(
      makeCamera({
        id: `hk-${key.toLowerCase()}`,
        name: desc,
        street: desc,
        city: region,
        state: region,
        country: 'Hong Kong',
        countryCode: 'HK',
        provider: 'HK Transport Dept',
        license: 'Hong Kong DATA.GOV.HK Open Data',
        lat,
        lon,
        feedType: 'image',
        url: imageUrl,
        snapshotUrl: imageUrl,
        sourceKind: 'hk-td-open-data',
        frameRefreshMs: 120000,
      }),
    );
  }
  return cameras;
}

// ---------------------------------------------------------------------------
// 11. Bundled verified open catalogs (Tallinn, Warendorf, Oregon TripCheck, Japan MLIT)
// ---------------------------------------------------------------------------
function loadBundledStaticCameras() {
  const cameras = [];

  const readJson = (filename) => {
    try {
      return JSON.parse(fs.readFileSync(path.join(DATA_DIR, filename), 'utf8'));
    } catch {
      return [];
    }
  };

  for (const row of readJson('tallinn.json')) {
    const url = pinnedCameraUrl(row.url, 'https://ristmikud.tallinn.ee/');
    if (!url || !Number.isFinite(row.lat) || !Number.isFinite(row.lon)) continue;
    cameras.push(
      makeCamera({
        id: row.id,
        name: row.name,
        street: row.name,
        city: 'Tallinn',
        state: 'Harju County',
        country: 'Estonia',
        countryCode: 'EE',
        provider: 'City of Tallinn',
        license: row.license || 'Public City of Tallinn Traffic Camera',
        lat: row.lat,
        lon: row.lon,
        feedType: 'image',
        url,
        snapshotUrl: url,
        headingDeg: row.headingDeg,
        sourceKind: 'tallinn-ristmikud',
        frameRefreshMs: 60000,
      }),
    );
  }

  for (const row of readJson('world-image-cameras.json')) {
    const lat = C.toFiniteNumber(row.lat);
    const lon = C.toFiniteNumber(row.lon);
    if (!Number.isFinite(lat) || !Number.isFinite(lon)) continue;
    let parsedUrl;
    try {
      parsedUrl = new URL(String(row.url || ''));
    } catch {
      continue;
    }
    if (parsedUrl.protocol !== 'https:') continue;

    const cityStr = String(row.city || '');
    const isJapan =
      cityStr.endsWith(', JP') ||
      String(row.sourceKind || '') === 'mlit-river';
    const isUS =
      cityStr.endsWith(', US') ||
      String(row.provider || '').includes('TripCheck');

    const countryCode = isJapan ? 'JP' : isUS ? 'US' : 'OTHER';
    const country = C.COUNTRY_NAMES_BY_CODE[countryCode] || 'International';
    const state = isUS && cityStr.includes('OR') ? 'Oregon' : '';

    cameras.push(
      makeCamera({
        id: row.id,
        name: row.name,
        street: row.name,
        city: cityStr.replace(/,\s*(JP|US)$/, ''),
        state,
        country,
        countryCode,
        provider: row.provider,
        license: row.license || '',
        credit: row.credit || '',
        lat,
        lon,
        feedType: 'image',
        url: parsedUrl.href,
        snapshotUrl: parsedUrl.href,
        sourceKind: row.sourceKind || 'world-open-data',
        frameRefreshMs: row.frameRefreshMs || 60000,
      }),
    );
  }

  return cameras;
}

// ---------------------------------------------------------------------------
// Unified Catalog Registry + 15-minute single-flight cache
// ---------------------------------------------------------------------------
const LIVE_PACKS = [
  { key: 'tfl', label: 'Transport for London (JamCams)', country: 'United Kingdom', loader: loadTflCameras },
  { key: 'deldot', label: 'DelDOT (Delaware HLS)', country: 'United States', loader: loadDeldotCameras },
  { key: 'vegvesen', label: 'Statens vegvesen (Norway HLS & Stills)', country: 'Norway', loader: loadVegvesenCameras },
  { key: 'caltrans', label: 'Caltrans (California)', country: 'United States', loader: loadCaltransCameras },
  { key: 'austin', label: 'Austin Mobility (Texas)', country: 'United States', loader: loadAustinCameras },
  { key: 'txdot', label: 'TxDOT (Texas Districts)', country: 'United States', loader: loadTxdotCameras },
  { key: 'kingcounty', label: 'King County (Seattle)', country: 'United States', loader: loadKingCountyCameras },
  { key: 'wsdot', label: 'WSDOT (Washington)', country: 'United States', loader: loadWsdotCameras },
  { key: 'nyc', label: 'NYC DOT (New York)', country: 'United States', loader: loadNycCameras },
  { key: 'drivebc', label: 'DriveBC (British Columbia)', country: 'Canada', loader: loadDriveBcCameras },
  { key: 'calgary', label: 'City of Calgary (Alberta)', country: 'Canada', loader: loadCalgaryCameras },
  { key: 'toronto', label: 'City of Toronto RESCU (Ontario)', country: 'Canada', loader: loadTorontoCameras },
  { key: 'fintraffic', label: 'Fintraffic (Finland)', country: 'Finland', loader: loadFintrafficCameras },
  { key: 'iceland', label: 'Vegagerðin (Iceland)', country: 'Iceland', loader: loadIcelandCameras },
  { key: 'catalonia', label: 'Servei Català de Trànsit (Spain)', country: 'Spain', loader: loadCataloniaCameras },
  { key: 'a22', label: 'A22 Brenner–Modena (Italy)', country: 'Italy', loader: loadA22Cameras },
  { key: 'nsw', label: 'Live Traffic NSW (Australia)', country: 'Australia', loader: loadNswCameras },
  { key: 'hk', label: 'HK Transport Dept (Hong Kong)', country: 'Hong Kong', loader: loadHkCameras },
];

class CameraCatalog {
  constructor() {
    this.cameras = [];
    this.byId = new Map();
    this.packStatuses = [];
    this.loadedAt = 0;
    this.inflightPromise = null;
  }

  async ensureLoaded(forceRefresh = false) {
    const fresh =
      !forceRefresh &&
      this.cameras.length > 0 &&
      Date.now() - this.loadedAt < C.CATALOG_CACHE_TTL_MS;
    if (fresh) return this;
    if (this.inflightPromise) return this.inflightPromise;

    this.inflightPromise = this._loadAll().finally(() => {
      this.inflightPromise = null;
    });
    return this.inflightPromise;
  }

  async _loadAll() {
    const startedAt = Date.now();
    const settled = await Promise.allSettled(
      LIVE_PACKS.map(async (pack) => {
        const list = await pack.loader();
        return { pack, list };
      }),
    );

    const nextMap = new Map();
    const statuses = [];

    for (let i = 0; i < LIVE_PACKS.length; i += 1) {
      const pack = LIVE_PACKS[i];
      const res = settled[i];
      if (res.status === 'fulfilled') {
        for (const cam of res.value.list) {
          if (!nextMap.has(cam.id)) {
            nextMap.set(cam.id, cam);
          }
        }
        statuses.push({
          key: pack.key,
          label: pack.label,
          country: pack.country,
          ok: true,
          count: res.value.list.length,
          error: null,
        });
      } else {
        statuses.push({
          key: pack.key,
          label: pack.label,
          country: pack.country,
          ok: false,
          count: 0,
          error: res.reason?.message || 'Fetch failed',
        });
      }
    }

    const staticCams = loadBundledStaticCameras();
    let staticAdded = 0;
    for (const cam of staticCams) {
      if (!nextMap.has(cam.id)) {
        nextMap.set(cam.id, cam);
        staticAdded += 1;
      }
    }
    statuses.push({
      key: 'world-static',
      label: 'Bundled Open Catalogs (Tallinn, Oregon TripCheck, Japan MLIT)',
      country: 'Multi',
      ok: true,
      count: staticAdded,
      error: null,
    });

    // Preserve previously observed runtime online/offline statuses across reloads
    for (const [id, cam] of nextMap.entries()) {
      const prev = this.byId.get(id);
      if (prev) {
        cam.status = prev.status;
        cam.lastCheckedAt = prev.lastCheckedAt;
        cam.lastUpdatedAt = prev.lastUpdatedAt;
        cam.lastError = prev.lastError;
      }
    }

    this.byId = nextMap;
    this.cameras = Array.from(nextMap.values());
    this.packStatuses = statuses;
    this.loadedAt = Date.now();
    console.log(
      `[CCTV Catalog] Loaded ${this.cameras.length} real public cameras in ${Date.now() - startedAt}ms`,
    );
    return this;
  }

  getById(id) {
    return this.byId.get(String(id || '')) || null;
  }

  toPublicDto(cam, extra = {}) {
    return {
      id: cam.id,
      name: cam.name,
      street: cam.street,
      city: cam.city,
      state: cam.state,
      country: cam.country,
      countryCode: cam.countryCode,
      provider: cam.provider,
      license: cam.license,
      credit: cam.credit,
      lat: cam.lat,
      lon: cam.lon,
      feedType: cam.feedType,
      status: cam.status,
      lastCheckedAt: cam.lastCheckedAt,
      lastUpdatedAt: cam.lastUpdatedAt,
      lastError: cam.lastError,
      frameRefreshMs: cam.frameRefreshMs,
      headingDeg: cam.headingDeg,
      framePath: cam._snapshotUrl || cam.feedType === 'image' ? `/api/cctv/frame/${encodeURIComponent(cam.id)}` : null,
      mediaPath:
        cam.feedType === 'hls'
          ? `/api/cctv/hls/${encodeURIComponent(cam.id)}/playlist.m3u8`
          : cam.feedType === 'mp4'
            ? `/api/cctv/media/${encodeURIComponent(cam.id)}`
            : null,
      ...extra,
    };
  }
}

const catalog = new CameraCatalog();

module.exports = {
  catalog,
  CameraCatalog,
};
