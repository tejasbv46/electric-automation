import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/public_camera_models.dart';
import '../services/public_camera_service.dart';

class PublicCameraStore extends ChangeNotifier {
  static const String _backendUrlPrefKey = 'elly_cctv_backend_url';

  final PublicCameraService _service;

  bool _initialized = false;
  bool _loadingCatalog = false;
  bool _loadingNearby = false;
  bool _searchingLocation = false;
  String? _catalogError;

  List<PublicCamera> _allCameras = [];
  List<PublicCamera> _filteredCameras = [];
  CameraCatalogSummary _summary = const CameraCatalogSummary();

  // Filters & search
  String _searchQuery = '';
  CameraFeedFilter _feedFilter = CameraFeedFilter.all;
  String _selectedCountry = 'All';
  String _selectedProvider = 'All';

  // Map & UI mode
  bool _listViewMode = false;
  bool _satelliteMode = false;
  bool _showStreetLevel = true;

  // Center focus defaults to India as requested (Bengaluru, India) with global explore support
  double _focusLat = 20.5937;
  double _focusLon = 78.9629;
  double _focusZoom = 4.6;
  String _focusLabel = 'India — Search any country, city or street';

  // Geocoding results
  List<GeocodedPlace> _geocodeResults = [];

  // Nearby CCTV & Street-level imagery
  List<PublicCamera> _nearbyCameras = [];
  bool _nearbyInIndia = true;
  String? _nearbyCoverageNotice =
      'Official public traffic CCTV feeds are not publicly exposed by Indian traffic police or transport authorities. Search worldwide or enable Street-Level Imagery (KartaView / Panoramax).';
  List<StreetLevelPhoto> _streetLevelPhotos = [];
  String _streetLevelDisclaimer =
      'Crowdsourced street-level photographs (NOT live CCTV surveillance).';

  // Active selection
  PublicCamera? _selectedCamera;
  StreetLevelPhoto? _selectedStreetPhoto;

  // Health metadata
  String _indiaOfficialNotice = '';
  List<Map<String, dynamic>> _packStatuses = [];

  PublicCameraStore({PublicCameraService? service})
      : _service = service ?? PublicCameraService();

  bool get initialized => _initialized;
  bool get loadingCatalog => _loadingCatalog;
  bool get loadingNearby => _loadingNearby;
  bool get searchingLocation => _searchingLocation;
  String? get catalogError => _catalogError;

  String get backendUrl => _service.baseUrl;
  String resolveMediaUrl(String pathOrUrl) => _service.resolveMediaUrl(pathOrUrl);

  List<PublicCamera> get allCameras => _allCameras;
  List<PublicCamera> get filteredCameras => _filteredCameras;
  CameraCatalogSummary get summary => _summary;

  String get searchQuery => _searchQuery;
  CameraFeedFilter get feedFilter => _feedFilter;
  String get selectedCountry => _selectedCountry;
  String get selectedProvider => _selectedProvider;

  bool get listViewMode => _listViewMode;
  bool get satelliteMode => _satelliteMode;
  bool get showStreetLevel => _showStreetLevel;

  double get focusLat => _focusLat;
  double get focusLon => _focusLon;
  double get focusZoom => _focusZoom;
  String get focusLabel => _focusLabel;

  List<GeocodedPlace> get geocodeResults => _geocodeResults;
  List<PublicCamera> get nearbyCameras => _nearbyCameras;
  bool get nearbyInIndia => _nearbyInIndia;
  String? get nearbyCoverageNotice => _nearbyCoverageNotice;
  List<StreetLevelPhoto> get streetLevelPhotos => _streetLevelPhotos;
  String get streetLevelDisclaimer => _streetLevelDisclaimer;

  PublicCamera? get selectedCamera => _selectedCamera;
  StreetLevelPhoto? get selectedStreetPhoto => _selectedStreetPhoto;

  String get indiaOfficialNotice => _indiaOfficialNotice;
  List<Map<String, dynamic>> get packStatuses => _packStatuses;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_backendUrlPrefKey);
      if (saved != null && saved.trim().isNotEmpty) {
        _service.setBaseUrl(saved);
      }
    } catch (_) {
      // ignore prefs errors in headless tests
    }
    await loadCatalog();
  }

  Future<void> setBackendUrl(String url) async {
    _service.setBaseUrl(url);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_backendUrlPrefKey, _service.baseUrl);
    } catch (_) {}
    await loadCatalog(refresh: true);
  }

  Future<void> loadCatalog({bool refresh = false}) async {
    _loadingCatalog = true;
    _catalogError = null;
    notifyListeners();
    try {
      final resp = await _service.fetchSources(limit: 10000, refresh: refresh);
      _allCameras = resp.cameras;
      _summary = resp.catalogSummary;
      _applyFilters();

      // Best-effort health check in parallel/follow-up
      try {
        final health = await _service.fetchHealth();
        final india = health['indiaCoverage'];
        if (india is Map<String, dynamic>) {
          _indiaOfficialNotice = india['notice']?.toString() ?? '';
        }
        final packs = health['packs'];
        if (packs is List) {
          _packStatuses = packs.whereType<Map<String, dynamic>>().toList();
        }
      } catch (_) {}
    } catch (e) {
      _catalogError =
          'Could not connect to camera backend (${_service.baseUrl}). Make sure `node backend/server.cjs` is running. ($e)';
    } finally {
      _loadingCatalog = false;
      notifyListeners();
    }
  }

  /// Seed catalog directly in unit/widget tests without needing a live HTTP server.
  @visibleForTesting
  void seedForTesting(List<PublicCamera> cameras, {CameraCatalogSummary? summary}) {
    _initialized = true;
    _catalogError = null;
    _allCameras = List<PublicCamera>.from(cameras);
    _summary = summary ??
        CameraCatalogSummary(
          total: cameras.length,
          liveVideo: cameras.where((c) => c.feedType.isVideo).length,
          hls: cameras.where((c) => c.feedType == CameraFeedType.hls).length,
          mp4: cameras.where((c) => c.feedType == CameraFeedType.mp4).length,
          stillImage:
              cameras.where((c) => c.feedType == CameraFeedType.image).length,
          online: cameras.where((c) => c.status == CameraStatus.online).length,
          offline: cameras.where((c) => c.status == CameraStatus.offline).length,
          unknown: cameras.where((c) => c.status == CameraStatus.unknown).length,
        );
    _applyFilters();
    notifyListeners();
  }

  void setSearchQuery(String value) {
    _searchQuery = value;
    _applyFilters();
    notifyListeners();
  }

  void setFeedFilter(CameraFeedFilter filter) {
    _feedFilter = filter;
    _applyFilters();
    notifyListeners();
  }

  void setCountryFilter(String country) {
    _selectedCountry = country;
    _applyFilters();
    notifyListeners();
  }

  void setProviderFilter(String provider) {
    _selectedProvider = provider;
    _applyFilters();
    notifyListeners();
  }

  void clearFilters() {
    _searchQuery = '';
    _feedFilter = CameraFeedFilter.all;
    _selectedCountry = 'All';
    _selectedProvider = 'All';
    _applyFilters();
    notifyListeners();
  }

  void setListViewMode(bool value) {
    if (_listViewMode == value) return;
    _listViewMode = value;
    notifyListeners();
  }

  void toggleSatelliteMode() {
    _satelliteMode = !_satelliteMode;
    notifyListeners();
  }

  void toggleStreetLevel() {
    _showStreetLevel = !_showStreetLevel;
    notifyListeners();
    if (_showStreetLevel && _streetLevelPhotos.isEmpty) {
      unawaited(discoverNearby(_focusLat, _focusLon, fetchCctv: false));
    }
  }

  void _applyFilters() {
    final q = _searchQuery.trim().toLowerCase();
    final country = _selectedCountry.toLowerCase();
    final provider = _selectedProvider.toLowerCase();

    _filteredCameras = _allCameras.where((cam) {
      if (_selectedCountry != 'All' &&
          cam.country.toLowerCase() != country &&
          cam.countryCode.toLowerCase() != country) {
        return false;
      }
      if (_selectedProvider != 'All' && cam.provider.toLowerCase() != provider) {
        return false;
      }
      switch (_feedFilter) {
        case CameraFeedFilter.liveVideo:
          if (!cam.feedType.isVideo) return false;
        case CameraFeedFilter.stillImages:
          if (cam.feedType != CameraFeedType.image) return false;
        case CameraFeedFilter.online:
          if (cam.status != CameraStatus.online) return false;
        case CameraFeedFilter.offline:
          if (cam.status != CameraStatus.offline) return false;
        case CameraFeedFilter.all:
          break;
      }
      if (q.isNotEmpty) {
        final hay =
            '${cam.name} ${cam.street} ${cam.city} ${cam.state} ${cam.country} ${cam.provider}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  Future<List<GeocodedPlace>> searchLocations(String query) async {
    final clean = query.trim();
    if (clean.length < 2) {
      _geocodeResults = [];
      notifyListeners();
      return const [];
    }
    _searchingLocation = true;
    notifyListeners();
    try {
      final list = await _service.geocode(clean);
      _geocodeResults = list;
      return list;
    } catch (_) {
      _geocodeResults = [];
      return const [];
    } finally {
      _searchingLocation = false;
      notifyListeners();
    }
  }

  void clearGeocodeSuggestions() {
    if (_geocodeResults.isEmpty) return;
    _geocodeResults = [];
    notifyListeners();
  }

  Future<void> focusLocation({
    required double lat,
    required double lon,
    required double zoom,
    required String label,
    double radiusKm = 35,
  }) async {
    _focusLat = lat;
    _focusLon = lon;
    _focusZoom = zoom;
    _focusLabel = label;
    _geocodeResults = [];
    notifyListeners();
    await discoverNearby(lat, lon, radiusKm: radiusKm);
  }

  Future<void> discoverNearby(
    double lat,
    double lon, {
    double radiusKm = 35,
    bool fetchCctv = true,
  }) async {
    _loadingNearby = true;
    notifyListeners();
    try {
      if (fetchCctv) {
        final resp =
            await _service.fetchNearby(lat: lat, lon: lon, radiusKm: radiusKm);
        _nearbyCameras = resp.cameras;
        _nearbyInIndia = resp.inIndia;
        _nearbyCoverageNotice = resp.coverageNotice;
      }
      if (_showStreetLevel) {
        try {
          final sl = await _service.fetchStreetLevelNearby(
            lat: lat,
            lon: lon,
            radiusM: 500,
          );
          _streetLevelPhotos = sl.photos;
          _streetLevelDisclaimer = sl.disclaimer;
        } catch (_) {
          _streetLevelPhotos = [];
        }
      }
    } catch (_) {
      // keep existing nearby list on transient failure
    } finally {
      _loadingNearby = false;
      notifyListeners();
    }
  }

  void selectCamera(PublicCamera? camera, {bool refreshNearby = true}) {
    _selectedCamera = camera;
    _selectedStreetPhoto = null;
    notifyListeners();
    if (camera != null && refreshNearby) {
      unawaited(discoverNearby(camera.lat, camera.lon, radiusKm: 15));
    }
  }

  void selectStreetPhoto(StreetLevelPhoto? photo) {
    _selectedStreetPhoto = photo;
    _selectedCamera = null;
    notifyListeners();
  }

  List<PublicCamera> get navigationPool {
    if (_selectedCamera != null &&
        _nearbyCameras.any((c) => c.id == _selectedCamera!.id) &&
        _nearbyCameras.length > 1) {
      return _nearbyCameras;
    }
    return _filteredCameras;
  }

  void selectNextCamera() {
    final pool = navigationPool;
    if (pool.isEmpty) return;
    if (_selectedCamera == null) {
      selectCamera(pool.first, refreshNearby: false);
      return;
    }
    final idx = pool.indexWhere((c) => c.id == _selectedCamera!.id);
    final nextIdx = idx < 0 ? 0 : (idx + 1) % pool.length;
    selectCamera(pool[nextIdx], refreshNearby: false);
  }

  void selectPreviousCamera() {
    final pool = navigationPool;
    if (pool.isEmpty) return;
    if (_selectedCamera == null) {
      selectCamera(pool.first, refreshNearby: false);
      return;
    }
    final idx = pool.indexWhere((c) => c.id == _selectedCamera!.id);
    final prevIdx = idx < 0 ? 0 : (idx - 1 + pool.length) % pool.length;
    selectCamera(pool[prevIdx], refreshNearby: false);
  }

  Future<void> syncCameraStatusFromBackend(String cameraId) async {
    try {
      final fresh = await _service.fetchCameraStatus(cameraId);
      if (fresh == null) return;
      _patchCamera(fresh);
    } catch (_) {}
  }

  void markCameraStatusLocal(
    String cameraId,
    CameraStatus status, {
    String? error,
  }) {
    final idx = _allCameras.indexWhere((c) => c.id == cameraId);
    if (idx < 0) return;
    final updated = _allCameras[idx].copyWith(
      status: status,
      lastCheckedAt: DateTime.now().toUtc(),
      lastUpdatedAt:
          status == CameraStatus.online ? DateTime.now().toUtc() : null,
      lastError: status == CameraStatus.online ? null : error,
    );
    _patchCamera(updated);
  }

  void _patchCamera(PublicCamera updated) {
    final idx = _allCameras.indexWhere((c) => c.id == updated.id);
    if (idx >= 0) {
      _allCameras[idx] = updated;
    }
    final nIdx = _nearbyCameras.indexWhere((c) => c.id == updated.id);
    if (nIdx >= 0) {
      _nearbyCameras[nIdx] = updated.copyWith(
        distanceKm: _nearbyCameras[nIdx].distanceKm,
      );
    }
    if (_selectedCamera?.id == updated.id) {
      _selectedCamera = updated.copyWith(distanceKm: _selectedCamera?.distanceKm);
    }
    _applyFilters();
    notifyListeners();
  }
}
