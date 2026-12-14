import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:elly_flutter/main.dart';
import 'package:elly_flutter/models/home_models.dart';
import 'package:elly_flutter/state/home_store.dart';
import 'package:elly_flutter/state/theme_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('HomeStore voice commands and scenes update devices cleanly', () async {
    final store = HomeStore();
    await store.init();

    expect(store.state.devices.length, 16);
    expect(store.activeCount, greaterThan(0));

    final ok = store.runVoiceCommand('turn off all lights');
    expect(ok, isTrue);
    expect(
      store.state.devices
          .where((d) => d.type == DeviceType.light && d.on)
          .isEmpty,
      isTrue,
    );

    final acOk = store.runVoiceCommand('set bedroom ac to 22 degrees');
    expect(acOk, isTrue);
    final bedroomAc = store.state.devices.firstWhere((d) => d.id == 'ELLY-AC-02');
    expect(bedroomAc.on, isTrue);
    expect(bedroomAc.temperature, 22);

    store.emergencyShutdown();
    final nonFridgeOn = store.state.devices
        .where((d) => d.type != DeviceType.fridge && d.on)
        .toList();
    expect(nonFridgeOn, isEmpty);
  });

  testWidgets('EllyApp renders dashboard and bottom navigation',
      (WidgetTester tester) async {
    final homeStore = HomeStore();
    final themeStore = ThemeStore();
    await homeStore.init();
    await themeStore.init();

    await tester.pumpWidget(
      EllyApp(homeStore: homeStore, themeStore: themeStore),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('ElectraWireless'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Flows'), findsOneWidget);
    expect(find.text('Energy'), findsOneWidget);
    expect(find.text('Vision'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });
}
