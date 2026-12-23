import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:elly_flutter/models/tv_models.dart';
import 'package:elly_flutter/services/tv/tv_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('TvCapabilities and badges match all supported TV brands', () {
    expect(getCapabilityBadges(TvBrandId.lg), containsAll(['Remote', 'Live status', 'Installed apps', 'Inputs', 'Text search', 'TV popup']));
    expect(getCapabilityBadges(TvBrandId.roku), containsAll(['Remote', 'Live status', 'Installed apps', 'Text search']));
    expect(getCapabilityBadges(TvBrandId.irBlaster), containsAll(['Remote', 'IR learning']));
    expect(getTvCapabilities(TvBrandId.bluetoothHid).apps, isNull);
  });

  test('TvManager saves, switches, verifies, and builds test report without leaking PIN', () async {
    final mgr = TvManager();
    await mgr.init();
    await mgr.gateway.setGatewayPin('654321');

    const profile = TvDeviceProfile(
      id: 'lg-1',
      name: 'Living Room LG',
      brand: TvBrandId.lg,
      ipAddress: '192.168.1.42',
      port: 3001,
      transport: TvTransport.gateway,
      paired: true,
    );
    await mgr.saveTv(profile);
    expect(mgr.activeTv?.id, 'lg-1');

    await mgr.markActiveVerified(true);
    expect(mgr.activeTv?.verified, isTrue);

    final report = mgr.buildReport();
    expect(report, contains('Living Room LG [ACTIVE]'));
    expect(report, isNot(contains('654321')));
  });
}
