'use strict';

const SOURCE_FETCH_TIMEOUT_MS = 14000;
const FRAME_FETCH_TIMEOUT_MS = 10000;
const CATALOG_CACHE_TTL_MS = 15 * 60 * 1000; // 15 minutes
const MIN_FRAME_REFRESH_MS = 15 * 1000; // respect upstream providers
const MAX_FRAME_BYTES = 5 * 1024 * 1024; // 5 MiB per still frame
const MAX_PLAYLIST_BYTES = 512 * 1024; // 512 KiB per m3u8
const MAX_SEGMENT_BYTES = 12 * 1024 * 1024; // 12 MiB per HLS TS/MP4 segment

const USER_AGENT = 'EllyIoT-PublicCameraMap/1.0 (https://github.com/tejasbv46/electric-automation)';

// Endpoints & pinned origins adapted from bilawalsidhu/gods-eye-view (server/providers/cctv/constants.js)
const TFL_CAMERAS_URL = 'https://api.tfl.gov.uk/Place/Type/JamCam/';
const TFL_IMAGE_ORIGIN = 'https://s3-eu-west-1.amazonaws.com/jamcams.tfl.gov.uk/';

const AUSTIN_CAMERAS_URL =
  'https://data.austintexas.gov/resource/b4k4-adkb.json?$where=camera_status%20=%20%27TURNED_ON%27&$limit=1000';
const AUSTIN_IMAGE_ORIGIN = 'https://cctv.austinmobility.io/image/';

const TXDOT_DISTRICTS = ['AUS', 'HOU', 'DAL', 'FTW', 'SAT', 'ELP'];
const TXDOT_DISTRICT_NAMES = {
  AUS: 'Austin, TX',
  HOU: 'Houston, TX',
  DAL: 'Dallas, TX',
  FTW: 'Fort Worth, TX',
  SAT: 'San Antonio, TX',
  ELP: 'El Paso, TX',
};
const TXDOT_LIST_URL = (district) =>
  `https://its.txdot.gov/its/DistrictOverview/GetCctvStatusListByDistrict?districtCode=${district}`;
const TXDOT_SNAPSHOT_URL = 'https://its.txdot.gov/its/DistrictIts/GetCctvSnapshotByIcdId';

const CALTRANS_DISTRICTS = ['3', '4', '7', '11'];
const CALTRANS_DISTRICT_CITIES = {
  '3': 'Sacramento / Tahoe, CA',
  '4': 'San Francisco Bay Area, CA',
  '7': 'Los Angeles, CA',
  '11': 'San Diego, CA',
};
const CALTRANS_LIST_URL = (district) => {
  const d = String(district).padStart(2, '0');
  return `https://cwwp2.dot.ca.gov/data/d${district}/cctv/cctvStatusD${d}.json`;
};
const CALTRANS_ALLOWED_HOST = 'cwwp2.dot.ca.gov';

const DELDOT_URL = 'https://tmc.deldot.gov/json/videocamera.json';
const DELDOT_STREAM_HOST = 'video.deldot.gov';

const KING_COUNTY_URL =
  'https://services.arcgis.com/Ej0PsM5Aw677QF1W/arcgis/rest/services/TRAFFICCAMERA_POINT_2029/FeatureServer/0/query?where=1%3D1&outFields=AssetID,Location,ImageURL,Live,Model,Manufacturer,Owner,CurrentStatus&f=geojson';
const KING_COUNTY_IMAGE_ORIGIN = 'https://info.kingcounty.gov/';

const WSDOT_URL = 'https://data.wsdot.wa.gov/travelcenter/Cameras.json';
const WSDOT_IMAGE_ORIGIN = 'https://images.wsdot.wa.gov/';

const NYC_CAMERAS_URL = 'https://webcams.nyctmc.org/api/cameras';
const NYC_IMAGE_ORIGIN = 'https://webcams.nyctmc.org/api/cameras/';

const DRIVEBC_URL = 'https://www.drivebc.ca/api/webcams/';
const DRIVEBC_IMAGE_URL = (id) => `https://www.drivebc.ca/images/${id}.jpg`;

const CALGARY_URL = 'https://data.calgary.ca/resource/k7p9-kppz.json?$limit=1000';
const CALGARY_IMAGE_ORIGIN = 'https://trafficcam.calgary.ca/';

const TORONTO_URL =
  'https://opendata.toronto.ca/transportation/tmc/rescucameraimages/Data/tmcearthcameras.json';
const TORONTO_IMAGE_ORIGIN =
  'https://opendata.toronto.ca/transportation/tmc/rescucameraimages/CameraImages/';

const FINTRAFFIC_URL = 'https://tie.digitraffic.fi/api/weathercam/v1/stations';
const FINTRAFFIC_IMAGE_ORIGIN = 'https://weathercam.digitraffic.fi/';

const VEGVESEN_URL =
  'https://ogckart-sn1.atlas.vegvesen.no/ogc/features/v1/collections/datex_3_1:CctvSimple/items?f=application/geo%2Bjson&limit=5000';
const VEGVESEN_IMAGE_ORIGIN = 'https://kamera.atlas.vegvesen.no/api/images/';
const VEGVESEN_VIDEO_URL = (id) => `https://kamera.vegvesen.no/public/${id}/manifest.m3u8`;

const ICELAND_URL = 'https://gagnaveita.vegagerdin.is/api/vefmyndavelar2014_1';
const ICELAND_IMAGE_ORIGIN = 'https://www.vegagerdin.is/vgdata/vefmyndavelar/';

const CATALONIA_URL =
  'https://www.gencat.cat/transit/opendata/cameres.xml';
const CATALONIA_IMAGE_HOSTS = new Map([
  ['mct.gencat.cat', '/mct2bo/'],
  ['www.bcn.cat', '/transit/imatges/'],
  ['www.ap7-concesionaria.com', '/webcam/'],
  ['cameres.terrassa.cat', '/cameres/'],
]);

const A22_URL =
  'https://tourism.opendatahub.com/v1/WebcamInfo?pagenumber=1&pagesize=500&source=a22';
const A22_IMAGE_ORIGIN = 'https://www.autobrennero.it/A22Webcam/immagini/';

const TARKTEE_LOCATIONS_URL =
  'https://tarktee.mnt.ee/datex2/PredefinedLocationsPublication';
const TARKTEE_IMAGES_URL =
  'https://tarktee.mnt.ee/datex2/TrafficViewPublication';
const TARKTEE_IMAGE_ORIGIN = 'https://tarktee.transpordiamet.ee/images/';

const NSW_URL = 'https://data.livetraffic.com/cameras/traffic-cam.json';
const NSW_IMAGE_ORIGIN = 'https://webcams.transport.nsw.gov.au/';
const NSW_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

const HK_LOCATIONS_URL =
  'https://static.data.gov.hk/td/traffic-snapshot-images/code/Traffic_Camera_Locations_En.xml';
const HK_IMAGE_ORIGIN = 'https://tdcctv.data.one.gov.hk/';

const PHOTON_URL = 'https://photon.komoot.io/api/';
const NOMINATIM_URL = 'https://nominatim.openstreetmap.org/search';
const KARTAVIEW_URL = 'https://api.kartaview.org/2.0/photo/';
const PANORAMAX_URL = 'https://api.panoramax.xyz/api/search';

// Helpers for coordinate sanity checks
function toFiniteNumber(v, fallback = NaN) {
  if (typeof v === 'number') return Number.isFinite(v) ? v : fallback;
  if (typeof v === 'string' && v.trim() !== '') {
    const n = Number(v);
    return Number.isFinite(n) ? n : fallback;
  }
  return fallback;
}

function webMercatorToWgs84(x, y) {
  const lon = (x / 20037508.34) * 180;
  let lat = (y / 20037508.34) * 180;
  lat = (180 / Math.PI) * (2 * Math.atan(Math.exp((lat * Math.PI) / 180)) - Math.PI / 2);
  return { lat, lon };
}

function haversineKm(lat1, lon1, lat2, lon2) {
  const R = 6371;
  const dLat = ((lat2 - lat1) * Math.PI) / 180;
  const dLon = ((lon2 - lon1) * Math.PI) / 180;
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos((lat1 * Math.PI) / 180) *
      Math.cos((lat2 * Math.PI) / 180) *
      Math.sin(dLon / 2) ** 2;
  return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function inBox(lat, lon, minLat, maxLat, minLon, maxLon) {
  return (
    Number.isFinite(lat) &&
    Number.isFinite(lon) &&
    lat >= minLat &&
    lat <= maxLat &&
    lon >= minLon &&
    lon <= maxLon
  );
}

// Country/Region lookup for static world-image-cameras entries
const COUNTRY_NAMES_BY_CODE = {
  US: 'United States',
  JP: 'Japan',
  GB: 'United Kingdom',
  CA: 'Canada',
  NO: 'Norway',
  FI: 'Finland',
  IS: 'Iceland',
  ES: 'Spain',
  IT: 'Italy',
  EE: 'Estonia',
  DE: 'Germany',
  AU: 'Australia',
  HK: 'Hong Kong',
  IN: 'India',
  FR: 'France',
  NL: 'Netherlands',
  CH: 'Switzerland',
  AT: 'Austria',
};

module.exports = {
  SOURCE_FETCH_TIMEOUT_MS,
  FRAME_FETCH_TIMEOUT_MS,
  CATALOG_CACHE_TTL_MS,
  MIN_FRAME_REFRESH_MS,
  MAX_FRAME_BYTES,
  MAX_PLAYLIST_BYTES,
  MAX_SEGMENT_BYTES,
  USER_AGENT,
  TFL_CAMERAS_URL,
  TFL_IMAGE_ORIGIN,
  AUSTIN_CAMERAS_URL,
  AUSTIN_IMAGE_ORIGIN,
  TXDOT_DISTRICTS,
  TXDOT_DISTRICT_NAMES,
  TXDOT_LIST_URL,
  TXDOT_SNAPSHOT_URL,
  CALTRANS_DISTRICTS,
  CALTRANS_DISTRICT_CITIES,
  CALTRANS_LIST_URL,
  CALTRANS_ALLOWED_HOST,
  DELDOT_URL,
  DELDOT_STREAM_HOST,
  KING_COUNTY_URL,
  KING_COUNTY_IMAGE_ORIGIN,
  WSDOT_URL,
  WSDOT_IMAGE_ORIGIN,
  NYC_CAMERAS_URL,
  NYC_IMAGE_ORIGIN,
  DRIVEBC_URL,
  DRIVEBC_IMAGE_URL,
  CALGARY_URL,
  CALGARY_IMAGE_ORIGIN,
  TORONTO_URL,
  TORONTO_IMAGE_ORIGIN,
  FINTRAFFIC_URL,
  FINTRAFFIC_IMAGE_ORIGIN,
  VEGVESEN_URL,
  VEGVESEN_IMAGE_ORIGIN,
  VEGVESEN_VIDEO_URL,
  ICELAND_URL,
  ICELAND_IMAGE_ORIGIN,
  CATALONIA_URL,
  CATALONIA_IMAGE_HOSTS,
  A22_URL,
  A22_IMAGE_ORIGIN,
  TARKTEE_LOCATIONS_URL,
  TARKTEE_IMAGES_URL,
  TARKTEE_IMAGE_ORIGIN,
  NSW_URL,
  NSW_IMAGE_ORIGIN,
  NSW_USER_AGENT,
  HK_LOCATIONS_URL,
  HK_IMAGE_ORIGIN,
  PHOTON_URL,
  NOMINATIM_URL,
  KARTAVIEW_URL,
  PANORAMAX_URL,
  toFiniteNumber,
  webMercatorToWgs84,
  haversineKm,
  inBox,
  COUNTRY_NAMES_BY_CODE,
};
