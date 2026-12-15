import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:elly_flutter/main.dart';
import 'package:elly_flutter/models/public_camera_models.dart';
import 'package:elly_flutter/screens/public_cameras_screen.dart';
import 'package:elly_flutter/state/home_store.dart';
import 'package:elly_flutter/state/public_camera_store.dart';
import 'package:elly_flutter/state/theme_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  List<PublicCamera> sampleCameras() {
    return [
      PublicCamera(
        id: 'deldot-kcam001',
        name: 'I-95 @ US 202',
        street: 'I-95 @ US 202',
        city: 'New Castle County',
        state: 'Delaware',
        country: 'United States',
        countryCode: 'US',
        provider: 'DelDOT',
        license: 'Public DelDOT Traffic Camera',
        lat: 39.7745,
        lon: -75.5419,
        feedType: CameraFeedType.hls,
        status: CameraStatus.online,
        mediaPath: '/api/cctv/hls/deldot-kcam001/playlist.m3u8',
      ),
      PublicCamera(
        id: 'tfl-00001.06600',
        name: 'Euston Rd / Tottenham Court Rd',
        street: 'Euston Rd',
        city: 'London',
        state: 'Greater London',
        country: 'United Kingdom',
        countryCode: 'GB',
        provider: 'Transport for London',
        license: 'Powered by TfL Open Data',
        lat: 51.5246,
        lon: -0.1381,
        feedType: CameraFeedType.mp4,
        status: CameraStatus.online,
        framePath: '/api/cctv/frame/tfl-00001.06600',
        mediaPath: '/api/cctv/media/tfl-00001.06600',
      ),
      PublicCamera(
        id: 'fi-c0150301',
        name: 'Vt4 Kehä III Itä',
        street: 'Kehä III',
        city: 'Finland',
        state: 'Finland',
        country: 'Finland',
        countryCode: 'FI',
        provider: 'Fintraffic',
        license: 'Fintraffic CC BY 4.0',
        lat: 60.2738,
        lon: 25.0853,
        feedType: CameraFeedType.image,
        status: CameraStatus.offline,
        lastError: 'Upstream HTTP 503',
        framePath: '/api/cctv/frame/fi-c0150301',
      ),
    ];
  }

  test('PublicCameraStore filters, searches, and steps prev/next accurately', () {
    final store = PublicCameraStore();
    store.seedForTesting(sampleCameras());

    expect(store.filteredCameras.length, 3);
    expect(store.summary.liveVideo, 2);
    expect(store.summary.stillImage, 1);

    // Filter live video only
    store.setFeedFilter(CameraFeedFilter.liveVideo);
    expect(store.filteredCameras.length, 2);
    expect(store.filteredCameras.every((c) => c.feedType.isVideo), isTrue);

    // Filter still images only (must never label still as live video)
    store.setFeedFilter(CameraFeedFilter.stillImages);
    expect(store.filteredCameras.length, 1);
    expect(store.filteredCameras.first.id, 'fi-c0150301');
    expect(store.filteredCameras.first.feedType.displayLabel,
        'Periodic Still Image');

    // Filter offline
    store.setFeedFilter(CameraFeedFilter.offline);
    expect(store.filteredCameras.length, 1);
    expect(store.filteredCameras.first.status, CameraStatus.offline);

    // Filter by country + search
    store.clearFilters();
    store.setCountryFilter('United Kingdom');
    expect(store.filteredCameras.length, 1);
    expect(store.filteredCameras.first.city, 'London');

    store.clearFilters();
    store.setSearchQuery('I-95');
    expect(store.filteredCameras.length, 1);
    expect(store.filteredCameras.first.provider, 'DelDOT');

    // Previous / Next stepping
    store.clearFilters();
    store.selectCamera(store.filteredCameras.first, refreshNearby: false);
    expect(store.selectedCamera?.id, 'deldot-kcam001');
    store.selectNextCamera();
    expect(store.selectedCamera?.id, 'tfl-00001.06600');
    store.selectPreviousCamera();
    expect(store.selectedCamera?.id, 'deldot-kcam001');
  });

  test('CameraFeedType never confuses periodic still image with live stream', () {
    final still = CameraFeedType.fromWire('image');
    final hls = CameraFeedType.fromWire('hls');
    final mp4 = CameraFeedType.fromWire('mp4');

    expect(still.isVideo, isFalse);
    expect(still.shortTag, 'STILL');
    expect(hls.isVideo, isTrue);
    expect(hls.shortTag, 'LIVE HLS');
    expect(mp4.isVideo, isTrue);
    expect(mp4.displayLabel, 'Video Clip (MP4)');
  });

  testWidgets(
      'AppShell includes Public Cameras tab between Vision and Settings and navigates cleanly',
      (WidgetTester tester) async {
    final homeStore = HomeStore();
    final themeStore = ThemeStore();
    final publicCameraStore = PublicCameraStore();
    publicCameraStore.seedForTesting(sampleCameras());

    await homeStore.init();
    await themeStore.init();

    await tester.pumpWidget(
      EllyApp(
        homeStore: homeStore,
        themeStore: themeStore,
        publicCameraStore: publicCameraStore,
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Verify all 6 destinations exist in NavigationBar in strict order
    final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    final labels = navBar.destinations
        .map((d) => (d as NavigationDestination).label)
        .toList();
    expect(
      labels,
      ['Home', 'Flows', 'Energy', 'Vision', 'Public Cameras', 'Settings'],
    );

    // Navigate to Public Cameras tab
    await tester.tap(find.text('Public Cameras'));
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    expect(find.byType(PublicCamerasScreen), findsOneWidget);
    // India empty-coverage notice is honest & visible by default
    expect(
      find.textContaining('Official public traffic CCTV feeds'),
      findsOneWidget,
    );
    // Camera list view shows actual seeded cameras
    await tester.tap(find.text('List'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('I-95 @ US 202'), findsOneWidget);
    expect(find.text('Euston Rd / Tottenham Court Rd'), findsOneWidget);

    // Existing Vision and Home tabs still work
    await tester.tap(find.text('Home'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('ElectraWireless'), findsOneWidget);
  });

  testWidgets('PublicCamerasScreen displays honest Street-Level disclaimer panel',
      (WidgetTester tester) async {
    final store = PublicCameraStore();
    store.seedForTesting([]);
    store.selectStreetPhoto(
      const StreetLevelPhoto(
        id: 'pm-1',
        provider: 'Panoramax',
        lat: 12.9756,
        lon: 77.6066,
        distanceKm: 0.12,
        author: 'OSM Contributor',
        license: 'CC BY-SA 4.0',
        imagePath: '/api/street-level/image/demo',
        thumbPath: '/api/street-level/image/demo',
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: store,
        child: const MaterialApp(
          home: PublicCamerasScreen(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('STREET-LEVEL IMAGERY (NOT CCTV)'), findsOneWidget);
    expect(find.text('Panoramax (Static Street Photo)'), findsOneWidget);
  });
}
