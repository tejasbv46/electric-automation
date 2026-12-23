import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'screens/activity_actions_screen.dart';
import 'screens/add_device_screen.dart';
import 'screens/add_room_screen.dart';
import 'screens/all_devices_screen.dart';
import 'screens/appliance_remotes_screen.dart';
import 'screens/automations_screen.dart';
import 'screens/camera_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/device_detail_screen.dart';
import 'screens/devices_hub_screen.dart';
import 'screens/energy_screen.dart';
import 'screens/map_screen.dart';
import 'screens/public_cameras_screen.dart';
import 'screens/remotes_screen.dart';
import 'screens/room_detail_screen.dart';
import 'screens/rooms_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/tv_remote_screen.dart';
import 'screens/transport_radar_screen.dart';
import 'services/tv/tv_manager.dart';
import 'state/home_store.dart';
import 'state/public_camera_store.dart';
import 'state/theme_store.dart';
import 'theme/elly_theme.dart';
import 'widgets/app_shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await WakelockPlus.enable();
  } catch (_) {}

  final homeStore = HomeStore();
  final themeStore = ThemeStore();
  await Future.wait([homeStore.init(), themeStore.init()]);

  runApp(EllyApp(homeStore: homeStore, themeStore: themeStore));
}

final _router = GoRouter(
  initialLocation: '/',
  routes: [
    ShellRoute(
      builder: (context, state, child) => AppShell(
        location: state.uri.toString(),
        child: child,
      ),
      routes: [
        GoRoute(path: '/', builder: (_, _) => const DashboardScreen()),
        GoRoute(
            path: '/automations', builder: (_, _) => const AutomationsScreen()),
        GoRoute(path: '/energy', builder: (_, _) => const EnergyScreen()),
        GoRoute(path: '/camera', builder: (_, _) => const CameraScreen()),
        GoRoute(
            path: '/public-cameras',
            builder: (_, _) => const PublicCamerasScreen()),
        GoRoute(path: '/radar', builder: (_, _) => const TransportRadarScreen()),
        GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
        GoRoute(
            path: '/settings-users',
            builder: (_, _) => const SettingsUsersScreen()),
        GoRoute(
            path: '/settings-network',
            builder: (_, _) => const SettingsNetworkScreen()),
        GoRoute(
            path: '/settings-gateways',
            builder: (_, _) => const SettingsGatewaysScreen()),
        GoRoute(
            path: '/settings-safety',
            builder: (_, _) => const SettingsSafetyScreen()),
        GoRoute(path: '/devices', builder: (_, _) => const DevicesHubScreen()),
        GoRoute(
            path: '/all-devices', builder: (_, _) => const AllDevicesScreen()),
        GoRoute(path: '/rooms', builder: (_, _) => const RoomsScreen()),
        GoRoute(
          path: '/room/:roomId',
          builder: (_, state) => RoomDetailScreen(
            roomId: state.pathParameters['roomId'] ?? '',
          ),
        ),
        GoRoute(
            path: '/add-device', builder: (_, _) => const AddDeviceScreen()),
        GoRoute(path: '/add-room', builder: (_, _) => const AddRoomScreen()),
        GoRoute(
          path: '/device/:deviceId',
          builder: (_, state) => DeviceDetailScreen(
            deviceId: state.pathParameters['deviceId'] ?? '',
          ),
        ),
        GoRoute(path: '/map', builder: (_, _) => const MapScreen()),
        GoRoute(path: '/remotes', builder: (_, _) => const RemotesScreen()),
        GoRoute(path: '/tv-remote', builder: (_, _) => const TvRemoteScreen()),
        GoRoute(
            path: '/fridge-remote',
            builder: (_, _) => const FridgeRemoteScreen()),
        GoRoute(
            path: '/audio-remote',
            builder: (_, _) => const AudioRemoteScreen()),
        GoRoute(
            path: '/console-remote',
            builder: (_, _) => const ConsoleRemoteScreen()),
        GoRoute(path: '/activity', builder: (_, _) => const ActivityScreen()),
        GoRoute(
            path: '/actions', builder: (_, _) => const QuickActionsScreen()),
      ],
    ),
  ],
);

class EllyApp extends StatelessWidget {
  final HomeStore homeStore;
  final ThemeStore themeStore;
  final PublicCameraStore? publicCameraStore;

  const EllyApp({
    super.key,
    required this.homeStore,
    required this.themeStore,
    this.publicCameraStore,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: homeStore),
        ChangeNotifierProvider.value(value: themeStore),
        ChangeNotifierProvider(
          create: (_) => publicCameraStore ?? PublicCameraStore(),
        ),
        ChangeNotifierProvider(
          create: (_) => TvManager()..init(),
        ),
      ],
      child: Consumer<ThemeStore>(
        builder: (context, theme, _) => MaterialApp.router(
          title: 'ELLY Home Automation',
          debugShowCheckedModeBanner: false,
          theme: EllyTheme.light(),
          darkTheme: EllyTheme.dark(),
          themeMode: theme.mode,
          routerConfig: _router,
        ),
      ),
    );
  }
}
