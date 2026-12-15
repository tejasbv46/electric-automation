import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/public_camera_models.dart';
import '../state/public_camera_store.dart';
import '../theme/elly_theme.dart';
import '../widgets/public_camera_sheet.dart';

class PublicCamerasScreen extends StatefulWidget {
  const PublicCamerasScreen({super.key});

  @override
  State<PublicCamerasScreen> createState() => _PublicCamerasScreenState();
}

class _PublicCamerasScreenState extends State<PublicCamerasScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  bool _locatingUser = false;
  double _currentZoom = 4.6;
  LatLngBounds? _currentBounds;

  static const _quickDestinations = [
    (
      label: 'Bengaluru, IN',
      lat: 12.9716,
      lon: 77.5946,
      zoom: 13.0,
      radiusKm: 35.0,
    ),
    (
      label: 'Mumbai, IN',
      lat: 19.0760,
      lon: 72.8777,
      zoom: 12.0,
      radiusKm: 35.0,
    ),
    (
      label: 'New Delhi, IN',
      lat: 28.6139,
      lon: 77.2090,
      zoom: 12.0,
      radiusKm: 35.0,
    ),
    (
      label: 'London, UK',
      lat: 51.5072,
      lon: -0.1276,
      zoom: 12.5,
      radiusKm: 20.0,
    ),
    (
      label: 'Delaware, US (HLS)',
      lat: 39.7391,
      lon: -75.5398,
      zoom: 12.0,
      radiusKm: 35.0,
    ),
    (
      label: 'Oslo, Norway',
      lat: 59.9139,
      lon: 10.7522,
      zoom: 11.5,
      radiusKm: 40.0,
    ),
    (
      label: 'San Francisco, US',
      lat: 37.7749,
      lon: -122.4194,
      zoom: 12.0,
      radiusKm: 30.0,
    ),
    (
      label: 'Tokyo, JP',
      lat: 35.6762,
      lon: 139.6503,
      zoom: 11.0,
      radiusKm: 45.0,
    ),
    (
      label: 'Sydney, AU',
      lat: -33.8688,
      lon: 151.2093,
      zoom: 12.0,
      radiusKm: 35.0,
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final store = context.read<PublicCameraStore>();
      if (!store.initialized) {
        unawaited(store.init());
      }
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    final store = context.read<PublicCameraStore>();
    store.setSearchQuery(value);
    _searchDebounce?.cancel();
    if (value.trim().length >= 2) {
      _searchDebounce = Timer(const Duration(milliseconds: 420), () {
        if (mounted) {
          unawaited(store.searchLocations(value));
        }
      });
    } else {
      store.clearGeocodeSuggestions();
    }
  }

  Future<void> _onSubmitSearch(String value) async {
    final store = context.read<PublicCameraStore>();
    final places = await store.searchLocations(value);
    if (!mounted) return;
    if (places.isNotEmpty) {
      await _jumpToPlace(places.first);
    } else if (store.filteredCameras.isNotEmpty) {
      _jumpToCamera(store.filteredCameras.first);
    }
  }

  Future<void> _jumpToPlace(GeocodedPlace place) async {
    final store = context.read<PublicCameraStore>();
    final targetZoom = _zoomForPlaceType(place.type);
    _moveMap(place.lat, place.lon, targetZoom);
    await store.focusLocation(
      lat: place.lat,
      lon: place.lon,
      zoom: targetZoom,
      label: place.label.isNotEmpty ? place.label : place.name,
      radiusKm: 35,
    );
  }

  void _jumpToCamera(PublicCamera cam) {
    final store = context.read<PublicCameraStore>();
    store.clearGeocodeSuggestions();
    _moveMap(cam.lat, cam.lon, 15.0);
    store.selectCamera(cam);
  }

  void _moveMap(double lat, double lon, double zoom) {
    _currentZoom = zoom;
    _mapController.move(LatLng(lat, lon), zoom);
  }

  double _zoomForPlaceType(String type) {
    switch (type.toLowerCase()) {
      case 'country':
        return 5.2;
      case 'state':
      case 'region':
        return 7.5;
      case 'city':
      case 'town':
      case 'administrative':
        return 12.0;
      case 'road':
      case 'street':
      case 'residential':
      case 'suburb':
        return 15.5;
      default:
        return 13.0;
    }
  }

  Future<void> _locateMe() async {
    if (_locatingUser) return;
    setState(() => _locatingUser = true);
    final store = context.read<PublicCameraStore>();
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          showEllyToast(context, 'Location services are disabled.');
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          showEllyToast(context, 'Location permission denied.');
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 10),
        ),
      );
      if (!mounted) return;
      _moveMap(pos.latitude, pos.longitude, 13.5);
      await store.focusLocation(
        lat: pos.latitude,
        lon: pos.longitude,
        zoom: 13.5,
        label: 'Your current location',
      );
    } catch (e) {
      if (mounted) {
        showEllyToast(context, 'Could not get current location: $e');
      }
    } finally {
      if (mounted) setState(() => _locatingUser = false);
    }
  }

  List<PublicCamera> _selectMarkersForViewport(List<PublicCamera> cameras) {
    if (cameras.isEmpty) return const [];
    final bounds = _currentBounds;

    // When zoomed into region/city/street, show cameras inside viewport up to 420
    if (_currentZoom >= 5.8 && bounds != null) {
      final inView = cameras.where((c) {
        return bounds.contains(LatLng(c.lat, c.lon));
      }).toList();
      if (inView.length <= 420) return inView;
      final step = (inView.length / 420).ceil();
      return [
        for (int i = 0; i < inView.length; i += step) inView[i],
      ];
    }

    // At world zoom, keep a balanced sample (<= 260) across countries & video feeds
    const maxWorldMarkers = 260;
    if (cameras.length <= maxWorldMarkers) return cameras;
    final step = (cameras.length / maxWorldMarkers).ceil();
    return [
      for (int i = 0; i < cameras.length; i += step) cameras[i],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PublicCameraStore>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final size = MediaQuery.of(context).size;
    final isWide = size.width >= 880;
    final visibleCameras = _selectMarkersForViewport(store.filteredCameras);

    return Scaffold(
      body: Stack(
        children: [
          // 1. Main Canvas: Full-screen Map OR Camera List View
          if (store.listViewMode)
            _buildCameraListView(context, store, isDark)
          else
            _buildInteractiveMap(context, store, visibleCameras, isDark),

          // 2. Top Floating Search & Filter HUD
          Positioned(
            top: 10,
            left: 12,
            right: isWide &&
                    (store.selectedCamera != null ||
                        store.selectedStreetPhoto != null)
                ? 420
                : 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildSearchHeader(context, store, isDark),
                const SizedBox(height: 8),
                _buildFilterBar(context, store, isDark),
                if (store.geocodeResults.isNotEmpty ||
                    (_searchController.text.trim().length >= 2 &&
                        store.filteredCameras.isNotEmpty &&
                        store.selectedCamera == null))
                  _buildSearchSuggestions(context, store, isDark),
                if (!store.listViewMode &&
                    store.selectedCamera == null &&
                    store.selectedStreetPhoto == null &&
                    (store.nearbyCoverageNotice != null ||
                        store.streetLevelPhotos.isNotEmpty))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _buildCoverageNoticeCard(context, store, isDark),
                  ),
              ],
            ),
          ),

          // 3. Map Controls (bottom-right)
          if (!store.listViewMode)
            Positioned(
              right: isWide &&
                      (store.selectedCamera != null ||
                          store.selectedStreetPhoto != null)
                  ? 416
                  : 12,
              bottom: 18,
              child: _buildMapControls(context, store, isDark),
            ),

          // 4. Quick Jump Regions Bar (bottom-left when no sheet is blocking on mobile)
          if (!store.listViewMode &&
              (isWide ||
                  (store.selectedCamera == null &&
                      store.selectedStreetPhoto == null)))
            Positioned(
              left: 12,
              bottom: 16,
              right: isWide
                  ? (store.selectedCamera != null ||
                          store.selectedStreetPhoto != null
                      ? 480
                      : 90)
                  : 76,
              child: _buildQuickDestinationsBar(context, store, isDark),
            ),

          // 5. Camera or Street-Level Info Panel
          if (store.selectedCamera != null)
            Positioned(
              top: isWide ? 12 : null,
              bottom: isWide ? 12 : 8,
              right: 12,
              left: isWide ? null : 12,
              width: isWide ? 396 : null,
              height: isWide ? null : (size.height * 0.62).clamp(320.0, 520.0),
              child: PublicCameraInfoPanel(
                camera: store.selectedCamera!,
                onClose: () => store.selectCamera(null),
                onSelectCamera: (cam) {
                  _moveMap(cam.lat, cam.lon, _currentZoom < 13 ? 14 : _currentZoom);
                  store.selectCamera(cam, refreshNearby: false);
                },
              ),
            )
          else if (store.selectedStreetPhoto != null)
            Positioned(
              top: isWide ? 12 : null,
              bottom: isWide ? 12 : 8,
              right: 12,
              left: isWide ? null : 12,
              width: isWide ? 380 : null,
              child: StreetLevelPhotoPanel(
                photo: store.selectedStreetPhoto!,
                onClose: () => store.selectStreetPhoto(null),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInteractiveMap(
    BuildContext context,
    PublicCameraStore store,
    List<PublicCamera> visibleCameras,
    bool isDark,
  ) {
    final tileUrl = store.satelliteMode
        ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: LatLng(store.focusLat, store.focusLon),
        initialZoom: store.focusZoom,
        minZoom: 2.0,
        maxZoom: 19.0,
        onPositionChanged: (camera, hasGesture) {
          _currentZoom = camera.zoom;
          _currentBounds = camera.visibleBounds;
        },
        onTap: (_, latLng) {
          store.clearGeocodeSuggestions();
          if (store.selectedCamera == null &&
              store.selectedStreetPhoto == null) {
            unawaited(store.discoverNearby(
              latLng.latitude,
              latLng.longitude,
              radiusKm: _currentZoom >= 12 ? 12 : 35,
            ));
          }
        },
      ),
      children: [
        TileLayer(
          urlTemplate: tileUrl,
          userAgentPackageName: 'com.elly.home_automation',
          maxNativeZoom: 19,
        ),
        if (store.satelliteMode)
          TileLayer(
            urlTemplate:
                'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
            userAgentPackageName: 'com.elly.home_automation',
            maxNativeZoom: 18,
          ),

        // Street-level imagery markers (strictly distinct from CCTV)
        if (store.showStreetLevel && store.streetLevelPhotos.isNotEmpty)
          MarkerLayer(
            markers: store.streetLevelPhotos.map((p) {
              final isSelected = store.selectedStreetPhoto?.id == p.id;
              return Marker(
                point: LatLng(p.lat, p.lon),
                width: isSelected ? 34 : 26,
                height: isSelected ? 34 : 26,
                child: GestureDetector(
                  onTap: () => store.selectStreetPhoto(p),
                  child: Tooltip(
                    message: '${p.provider} Street-Level Photo (Not CCTV)',
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSelected ? Colors.white : Colors.black54,
                          width: isSelected ? 2.5 : 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.streetview_rounded,
                        color: Colors.white,
                        size: 15,
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),

        // Public CCTV Camera Markers
        MarkerLayer(
          markers: visibleCameras.map((cam) {
            final isSelected = store.selectedCamera?.id == cam.id;
            final isVideo = cam.feedType.isVideo;
            final markerColor = cam.status == CameraStatus.offline
                ? EllyColors.danger
                : (isVideo ? EllyColors.success : EllyColors.warning);

            return Marker(
              point: LatLng(cam.lat, cam.lon),
              width: isSelected ? 40 : 30,
              height: isSelected ? 40 : 30,
              child: GestureDetector(
                onTap: () => store.selectCamera(cam),
                child: Tooltip(
                  message: '${cam.name} (${cam.feedType.shortTag})',
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    decoration: BoxDecoration(
                      color: markerColor,
                      shape: isVideo ? BoxShape.rectangle : BoxShape.circle,
                      borderRadius: isVideo ? BorderRadius.circular(9) : null,
                      border: Border.all(
                        color: isSelected
                            ? Colors.white
                            : Colors.black.withValues(alpha: 0.6),
                        width: isSelected ? 3 : 1.6,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: markerColor.withValues(alpha: 0.45),
                          blurRadius: isSelected ? 12 : 5,
                        ),
                      ],
                    ),
                    child: Icon(
                      isVideo
                          ? Icons.videocam_rounded
                          : Icons.photo_camera_rounded,
                      color: Colors.black,
                      size: isSelected ? 20 : 15,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),

        // Required visible attribution
        Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 58),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: (isDark ? Colors.black : Colors.white)
                    .withValues(alpha: 0.78),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                store.satelliteMode
                    ? '© Esri World Imagery & Boundaries • Public CCTV & KartaView/Panoramax'
                    : '© OpenStreetMap contributors (ODbL) • Public CCTV & KartaView/Panoramax',
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? Colors.white70 : Colors.black87,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSearchHeader(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    final theme = Theme.of(context);
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      borderRadius: 16,
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              onSubmitted: _onSubmitSearch,
              decoration: const InputDecoration(
                hintText:
                    'Search country, state, city, street or camera (e.g. Bengaluru, London)',
                border: InputBorder.none,
                isDense: true,
              ),
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (store.loadingCatalog || store.searchingLocation)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (_searchController.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.close_rounded, size: 18),
              onPressed: () {
                _searchController.clear();
                store.setSearchQuery('');
                store.clearGeocodeSuggestions();
              },
            ),
          const SizedBox(width: 4),
          // Total camera count badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${store.filteredCameras.length} / ${store.summary.total} cams',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          // Map vs List toggle
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.map_outlined, size: 16),
                label: Text('Map'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.view_list_rounded, size: 16),
                label: Text('List'),
              ),
            ],
            selected: {store.listViewMode},
            onSelectionChanged: (s) => store.setListViewMode(s.first),
          ),
          IconButton(
            tooltip: 'Backend connection & provider stats',
            icon: const Icon(Icons.dns_outlined, size: 19),
            onPressed: () => _showBackendDialog(context, store),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    final countries = [
      'All',
      ...store.summary.countries.map((c) => c.name),
    ];
    final providers = [
      'All',
      ...store.summary.providers.map((p) => p.name),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final f in CameraFeedFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                label: Text(f.label),
                selected: store.feedFilter == f,
                onSelected: (_) => store.setFeedFilter(f),
                visualDensity: VisualDensity.compact,
              ),
            ),
          const SizedBox(width: 4),
          _DropdownPill(
            label: 'Country',
            value: countries.contains(store.selectedCountry)
                ? store.selectedCountry
                : 'All',
            items: countries,
            onChanged: (v) {
              if (v != null) store.setCountryFilter(v);
            },
          ),
          const SizedBox(width: 6),
          _DropdownPill(
            label: 'Provider',
            value: providers.contains(store.selectedProvider)
                ? store.selectedProvider
                : 'All',
            items: providers,
            onChanged: (v) {
              if (v != null) store.setProviderFilter(v);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSearchSuggestions(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    final camMatches = _searchController.text.trim().length >= 2
        ? store.filteredCameras.take(4).toList()
        : const <PublicCamera>[];

    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxHeight: 280),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        borderRadius: 14,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final place in store.geocodeResults.take(5))
              ListTile(
                dense: true,
                leading: const Icon(Icons.place_outlined, size: 18),
                title: Text(place.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  place.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  place.type,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => _jumpToPlace(place),
              ),
            for (final cam in camMatches)
              ListTile(
                dense: true,
                leading: Icon(
                  cam.feedType.isVideo
                      ? Icons.videocam_rounded
                      : Icons.photo_camera_rounded,
                  size: 18,
                  color: cam.feedType.isVideo
                      ? EllyColors.success
                      : EllyColors.warning,
                ),
                title: Text(cam.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${cam.locationLine} • ${cam.provider}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: Text(
                  cam.feedType.shortTag,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
                onTap: () => _jumpToCamera(cam),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCoverageNoticeCard(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    final notice = store.nearbyCoverageNotice;
    final hasStreet = store.streetLevelPhotos.isNotEmpty;
    final error = store.catalogError;

    if (error != null) {
      return GlassCard(
        padding: const EdgeInsets.all(10),
        borderRadius: 12,
        child: Row(
          children: [
            const Icon(Icons.cloud_off_rounded, color: EllyColors.danger, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(error, style: Theme.of(context).textTheme.bodySmall),
            ),
            TextButton(
              onPressed: () => store.loadCatalog(refresh: false),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }

    if (notice == null && !hasStreet) return const SizedBox.shrink();

    return GlassCard(
      padding: const EdgeInsets.all(10),
      borderRadius: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notice != null)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  store.nearbyInIndia
                      ? Icons.info_outline_rounded
                      : Icons.videocam_off_outlined,
                  size: 17,
                  color: EllyColors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    notice,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          if (hasStreet) ...[
            if (notice != null) const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.streetview_rounded,
                    size: 16, color: Color(0xFF06B6D4)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Street-Level Imagery Nearby (${store.streetLevelPhotos.length} photos — KartaView / Panoramax, NOT CCTV)',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      store.selectStreetPhoto(store.streetLevelPhotos.first),
                  child: const Text('View Photo'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMapControls(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _MapControlButton(
          icon: store.satelliteMode ? Icons.map_rounded : Icons.satellite_alt_rounded,
          tooltip: store.satelliteMode ? 'Switch to Street Map' : 'Switch to Satellite View',
          active: store.satelliteMode,
          onTap: store.toggleSatelliteMode,
        ),
        const SizedBox(height: 8),
        _MapControlButton(
          icon: Icons.streetview_rounded,
          tooltip: store.showStreetLevel
              ? 'Hide Street-Level Imagery'
              : 'Show Street-Level Imagery (KartaView / Panoramax)',
          active: store.showStreetLevel,
          onTap: store.toggleStreetLevel,
        ),
        const SizedBox(height: 8),
        _MapControlButton(
          icon: _locatingUser
              ? Icons.hourglass_top_rounded
              : Icons.my_location_rounded,
          tooltip: 'Return to my current location',
          onTap: _locateMe,
        ),
        const SizedBox(height: 8),
        _MapControlButton(
          icon: Icons.add_rounded,
          tooltip: 'Zoom in',
          onTap: () => _moveMap(
            _mapController.camera.center.latitude,
            _mapController.camera.center.longitude,
            (_currentZoom + 1.5).clamp(2.0, 19.0),
          ),
        ),
        const SizedBox(height: 6),
        _MapControlButton(
          icon: Icons.remove_rounded,
          tooltip: 'Zoom out',
          onTap: () => _moveMap(
            _mapController.camera.center.latitude,
            _mapController.camera.center.longitude,
            (_currentZoom - 1.5).clamp(2.0, 19.0),
          ),
        ),
      ],
    );
  }

  Widget _buildQuickDestinationsBar(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _quickDestinations.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (ctx, i) {
          final dest = _quickDestinations[i];
          return ActionChip(
            label: Text(dest.label),
            avatar: const Icon(Icons.explore_outlined, size: 15),
            onPressed: () {
              _moveMap(dest.lat, dest.lon, dest.zoom);
              unawaited(store.focusLocation(
                lat: dest.lat,
                lon: dest.lon,
                zoom: dest.zoom,
                label: dest.label,
                radiusKm: dest.radiusKm,
              ));
            },
          );
        },
      ),
    );
  }

  Widget _buildCameraListView(
    BuildContext context,
    PublicCameraStore store,
    bool isDark,
  ) {
    final list = store.filteredCameras;
    final topPad = MediaQuery.of(context).size.width < 600 ? 150.0 : 138.0;

    if (list.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_off_outlined, size: 42),
              const SizedBox(height: 10),
              Text(
                'No matching public CCTV cameras found.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                store.catalogError ??
                    'Try clearing filters or selecting a country with open traffic camera data.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: store.clearFilters,
                child: const Text('Clear Filters'),
              ),
            ],
          ),
        ),
      );
    }

    final displayCount = list.length > 250 ? 250 : list.length;

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(12, topPad, 12, 24),
      itemCount: displayCount + 1,
      itemBuilder: (ctx, idx) {
        if (idx == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              list.length > 250
                  ? 'Showing top 250 of ${list.length} matching public cameras — filter by country, provider or search to narrow.'
                  : 'Showing ${list.length} real public cameras',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          );
        }
        final cam = list[idx - 1];
        final color = cam.feedType.isVideo ? EllyColors.success : EllyColors.warning;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            borderRadius: 14,
            child: InkWell(
              onTap: () => store.selectCamera(cam),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      cam.feedType.isVideo
                          ? Icons.videocam_rounded
                          : Icons.photo_camera_rounded,
                      color: color,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          cam.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${cam.locationLine} • ${cam.provider}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        cam.feedType.shortTag,
                        style: TextStyle(
                          color: color,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        cam.status.label,
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showBackendDialog(
    BuildContext context,
    PublicCameraStore store,
  ) async {
    final urlCtrl = TextEditingController(text: store.backendUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Public Camera Backend & Sources'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Backend Server URL',
                    hintText: 'http://localhost:3001',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Total registered: ${store.summary.total} cameras '
                  '(${store.summary.liveVideo} video, ${store.summary.stillImage} stills)',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (store.indiaOfficialNotice.isNotEmpty)
                  Text(
                    'India coverage: ${store.indiaOfficialNotice}',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                const SizedBox(height: 10),
                for (final p in store.packStatuses)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '• ${p['label']}: ${p['count']} cams '
                      '(${p['ok'] == true ? 'OK' : p['error']})',
                      style: Theme.of(ctx).textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          ElevatedButton(
            onPressed: () {
              final next = urlCtrl.text.trim();
              Navigator.of(ctx).pop();
              if (next.isNotEmpty) {
                unawaited(store.setBackendUrl(next));
              }
            },
            child: const Text('Save & Reload'),
          ),
        ],
      ),
    );
    urlCtrl.dispose();
  }
}

class _MapControlButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _MapControlButton({
    required this.icon,
    required this.tooltip,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassCard(
      padding: EdgeInsets.zero,
      borderRadius: 12,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Tooltip(
          message: tooltip,
          child: Container(
            width: 42,
            height: 42,
            color: active
                ? theme.colorScheme.primary.withValues(alpha: 0.22)
                : Colors.transparent,
            child: Icon(
              icon,
              size: 20,
              color: active ? theme.colorScheme.primary : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _DropdownPill extends StatelessWidget {
  final String label;
  final String value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  const _DropdownPill({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.black.withValues(alpha: 0.72)
            : Colors.white.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.14),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isDense: true,
          style: theme.textTheme.labelMedium,
          items: items
              .map(
                (v) => DropdownMenuItem<String>(
                  value: v,
                  child: Text(v == 'All' ? '$label: All' : v),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }
}
