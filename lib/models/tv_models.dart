enum TvBrandId {
  panasonic,
  samsung,
  lg,
  roku,
  googletv,
  sony,
  vizio,
  philips,
  hisense,
  bluetoothHid,
  irBlaster,
}

enum TvTransport { wifi, gateway, bluetoothHid, ir }

enum TvKeyId {
  power('POWER', 'Power'),
  volUp('VOL_UP', 'Vol +'),
  volDown('VOL_DOWN', 'Vol -'),
  chUp('CH_UP', 'Ch +'),
  chDown('CH_DOWN', 'Ch -'),
  up('UP', 'Up'),
  down('DOWN', 'Down'),
  left('LEFT', 'Left'),
  right('RIGHT', 'Right'),
  ok('OK', 'OK'),
  back('RETURN', 'Back'),
  mute('MUTE', 'Mute'),
  source('SOURCE', 'Input'),
  apps('APPS', 'Apps'),
  home('HOME', 'Home'),
  red('RED', 'Red'),
  green('GREEN', 'Green'),
  yellow('YELLOW', 'Yellow'),
  blue('BLUE', 'Blue'),
  num0('NUM_0', '0'),
  num1('NUM_1', '1'),
  num2('NUM_2', '2'),
  num3('NUM_3', '3'),
  num4('NUM_4', '4'),
  num5('NUM_5', '5'),
  num6('NUM_6', '6'),
  num7('NUM_7', '7'),
  num8('NUM_8', '8'),
  num9('NUM_9', '9'),
  rewind('REWIND', 'Rewind'),
  play('PLAY', 'Play'),
  pause('PAUSE', 'Pause'),
  fastForward('FAST_FORWARD', 'Fast Forward'),
  stop('STOP', 'Stop'),
  settings('SETTINGS', 'Settings'),
  info('INFO', 'Info'),
  guide('GUIDE', 'Guide');

  final String wireName;
  final String label;
  const TvKeyId(this.wireName, this.label);
}

class TvBrandMeta {
  final TvBrandId id;
  final String label;
  final String shortLabel;
  final String protocol;
  final int? defaultPort;
  final bool supportsPinPairing;
  final bool supportsPsk;
  final bool supportsWol;
  final bool requiresGatewayOnWeb;
  final List<String> setupSteps;

  const TvBrandMeta({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.protocol,
    this.defaultPort,
    this.supportsPinPairing = false,
    this.supportsPsk = false,
    this.supportsWol = true,
    this.requiresGatewayOnWeb = true,
    required this.setupSteps,
  });
}

const Map<TvBrandId, TvBrandMeta> tvBrandMetaMap = {
  TvBrandId.panasonic: TvBrandMeta(
    id: TvBrandId.panasonic,
    label: 'Panasonic (Viera)',
    shortLabel: 'Panasonic',
    protocol: 'Viera SOAP (55000)',
    defaultPort: 55000,
    setupSteps: [
      'Turn the Panasonic TV fully ON on the same Wi-Fi.',
      'Open Menu → Setup / Network → TV Remote App Settings.',
      'Set TV Remote to ON, then tap Scan TVs.',
    ],
  ),
  TvBrandId.samsung: TvBrandMeta(
    id: TvBrandId.samsung,
    label: 'Samsung (Tizen)',
    shortLabel: 'Samsung',
    protocol: 'Tizen WSS (8002/8001)',
    defaultPort: 8002,
    setupSteps: [
      'Open Settings → All Settings → Connection → Network → Expert Settings.',
      'Turn ON IP Remote and Power On with Mobile.',
      'Tap Scan TVs and accept the "Allow ELLY" popup on the TV screen.',
    ],
  ),
  TvBrandId.lg: TvBrandMeta(
    id: TvBrandId.lg,
    label: 'LG (webOS)',
    shortLabel: 'LG webOS',
    protocol: 'SSAP WSS (3001/3000)',
    defaultPort: 3001,
    setupSteps: [
      'Open Settings → All Settings → Connection (or Network).',
      'Turn ON LG Connect Apps and Mobile TV On.',
      'Tap Scan TVs and accept the pairing prompt on the LG TV.',
    ],
  ),
  TvBrandId.roku: TvBrandMeta(
    id: TvBrandId.roku,
    label: 'Roku / Roku TV',
    shortLabel: 'Roku',
    protocol: 'ECP HTTP (8060)',
    defaultPort: 8060,
    setupSteps: [
      'Open Settings → System → Advanced system settings.',
      'Open Control by mobile apps → Network access.',
      'Set it to Default or Permissive, then tap Scan TVs.',
    ],
  ),
  TvBrandId.googletv: TvBrandMeta(
    id: TvBrandId.googletv,
    label: 'Google TV / Android TV',
    shortLabel: 'Google TV',
    protocol: 'Android TV Remote v2 (6466/6467)',
    defaultPort: 6466,
    supportsPinPairing: true,
    setupSteps: [
      'Connect the Google TV / Android TV to the same home Wi-Fi.',
      'Ensure the PC LAN Gateway is running and connected in Settings.',
      'Tap Pair and enter the 6-character PIN shown on your TV.',
    ],
  ),
  TvBrandId.sony: TvBrandMeta(
    id: TvBrandId.sony,
    label: 'Sony (Bravia)',
    shortLabel: 'Sony Bravia',
    protocol: 'Bravia IP Control (80)',
    defaultPort: 80,
    supportsPsk: true,
    setupSteps: [
      'Open Settings → Network & Internet → Home Network Setup → IP control.',
      'Set Authentication to Normal and Pre-Shared Key (e.g. 0000).',
      'Enter that PSK when adding the Sony TV.',
    ],
  ),
  TvBrandId.vizio: TvBrandMeta(
    id: TvBrandId.vizio,
    label: 'Vizio (SmartCast)',
    shortLabel: 'Vizio',
    protocol: 'SmartCast HTTPS (7345)',
    defaultPort: 7345,
    supportsPinPairing: true,
    setupSteps: [
      'Connect the Vizio TV to the same Wi-Fi network.',
      'Tap Pair to display a 4-digit PIN on the TV screen.',
      'Enter the 4-digit PIN in ELLY to finish pairing.',
    ],
  ),
  TvBrandId.philips: TvBrandMeta(
    id: TvBrandId.philips,
    label: 'Philips (JointSpace)',
    shortLabel: 'Philips',
    protocol: 'JointSpace HTTP (1925)',
    defaultPort: 1925,
    setupSteps: [
      'Connect the Philips TV to the same home Wi-Fi.',
      'Ensure PC LAN Gateway is connected.',
      'Tap Scan TVs or add the TV IP manually.',
    ],
  ),
  TvBrandId.hisense: TvBrandMeta(
    id: TvBrandId.hisense,
    label: 'Hisense (Google TV / Roku)',
    shortLabel: 'Hisense',
    protocol: 'Google TV / Roku / IR',
    defaultPort: 6466,
    supportsPinPairing: true,
    setupSteps: [
      'Check if your Hisense runs Google TV (port 6466) or Roku (port 8060).',
      'Connect it to the same home Wi-Fi.',
      'Tap Scan TVs to auto-detect its protocol.',
    ],
  ),
  TvBrandId.bluetoothHid: TvBrandMeta(
    id: TvBrandId.bluetoothHid,
    label: 'Bluetooth HID Remote',
    shortLabel: 'Bluetooth TV',
    protocol: 'Bluetooth HID',
    supportsWol: false,
    requiresGatewayOnWeb: false,
    setupSteps: [
      'On the TV, open Settings → Remotes & Accessories → Add accessory.',
      'Pair your phone in Android Bluetooth Settings.',
      'Select the paired Bluetooth TV in ELLY.',
    ],
  ),
  TvBrandId.irBlaster: TvBrandMeta(
    id: TvBrandId.irBlaster,
    label: 'ESP32 Wi-Fi IR Blaster',
    shortLabel: 'IR Blaster',
    protocol: 'ESP32 HTTP IR',
    defaultPort: 80,
    supportsWol: false,
    setupSteps: [
      'Power your ESP32 IR Blaster on the same Wi-Fi.',
      'Enter its IP address (e.g. 192.168.1.88).',
      'Use the Learn tab to record buttons from your physical remote.',
    ],
  ),
};

class TvCapabilities {
  final bool info;
  final bool status;
  final String? apps; // 'list' | 'fixed' | null
  final bool inputs;
  final bool keyboard;
  final bool irLearn;
  final bool toast;
  final String? limit;

  const TvCapabilities({
    this.info = false,
    this.status = false,
    this.apps,
    this.inputs = false,
    this.keyboard = false,
    this.irLearn = false,
    this.toast = false,
    this.limit,
  });
}

TvCapabilities getTvCapabilities(TvBrandId brand) {
  switch (brand) {
    case TvBrandId.roku:
      return const TvCapabilities(
        info: true,
        status: true,
        apps: 'list',
        keyboard: true,
      );
    case TvBrandId.lg:
      return const TvCapabilities(
        info: true,
        status: true,
        apps: 'list',
        inputs: true,
        keyboard: true,
        toast: true,
        limit: 'LG smart features use the LAN TV Gateway (WebOS SSAP).',
      );
    case TvBrandId.samsung:
      return const TvCapabilities(
        info: true,
        status: true,
        apps: 'fixed',
        limit:
            'Samsung app buttons use Tizen REST launch (port 8001). Live app readout is not exposed by Tizen.',
      );
    case TvBrandId.sony:
      return const TvCapabilities(
        info: true,
        status: true,
        apps: 'list',
        inputs: true,
        limit: 'Sony smart panel requires IP Control Pre-Shared Key (PSK) on the TV.',
      );
    case TvBrandId.googletv:
      return const TvCapabilities(
        apps: 'fixed',
        limit:
            'ELLY launches common apps via verified Android TV app links. Live status is not exposed over Remote v2.',
      );
    case TvBrandId.bluetoothHid:
      return const TvCapabilities(
        limit: 'A Bluetooth remote only sends button/trackpad presses, so there is no app list or status.',
      );
    case TvBrandId.irBlaster:
      return const TvCapabilities(
        irLearn: true,
        limit: 'An infrared box only sends IR pulses and never hears back from the TV.',
      );
    default:
      return const TvCapabilities(
        limit: 'This TV connection only accepts button presses, so apps and live status are unavailable.',
      );
  }
}

List<String> getCapabilityBadges(TvBrandId brand) {
  final c = getTvCapabilities(brand);
  final badges = <String>['Remote'];
  if (c.status) badges.add('Live status');
  if (c.apps == 'list') {
    badges.add('Installed apps');
  } else if (c.apps == 'fixed') {
    badges.add('App links');
  }
  if (c.inputs) badges.add('Inputs');
  if (c.keyboard) badges.add('Text search');
  if (c.toast) badges.add('TV popup');
  if (c.irLearn) badges.add('IR learning');
  return badges;
}

class TvSmartApp {
  final String id;
  final String name;
  const TvSmartApp({required this.id, required this.name});

  factory TvSmartApp.fromJson(Map<String, dynamic> json) => TvSmartApp(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
      );
}

class TvSmartInput {
  final String id;
  final String label;
  const TvSmartInput({required this.id, required this.label});

  factory TvSmartInput.fromJson(Map<String, dynamic> json) => TvSmartInput(
        id: json['id']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
      );
}

class TvSmartInfo {
  final String? model;
  final String? software;
  final int? volume;
  final bool? muted;
  final String? activeApp;
  final List<TvSmartApp> apps;
  final List<TvSmartInput> inputs;

  const TvSmartInfo({
    this.model,
    this.software,
    this.volume,
    this.muted,
    this.activeApp,
    this.apps = const [],
    this.inputs = const [],
  });
}

class TvDeviceProfile {
  final String id;
  final String name;
  final TvBrandId brand;
  final String? ipAddress;
  final String? macAddress;
  final int? port;
  final TvTransport transport;
  final bool paired;
  final bool verified;
  final String? authToken;
  final String? psk;

  const TvDeviceProfile({
    required this.id,
    required this.name,
    required this.brand,
    this.ipAddress,
    this.macAddress,
    this.port,
    required this.transport,
    this.paired = false,
    this.verified = false,
    this.authToken,
    this.psk,
  });

  TvDeviceProfile copyWith({
    String? name,
    TvBrandId? brand,
    String? ipAddress,
    String? macAddress,
    int? port,
    TvTransport? transport,
    bool? paired,
    bool? verified,
    String? authToken,
    String? psk,
  }) =>
      TvDeviceProfile(
        id: id,
        name: name ?? this.name,
        brand: brand ?? this.brand,
        ipAddress: ipAddress ?? this.ipAddress,
        macAddress: macAddress ?? this.macAddress,
        port: port ?? this.port,
        transport: transport ?? this.transport,
        paired: paired ?? this.paired,
        verified: verified ?? this.verified,
        authToken: authToken ?? this.authToken,
        psk: psk ?? this.psk,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'brand': brand.name,
        'ipAddress': ipAddress,
        'macAddress': macAddress,
        'port': port,
        'transport': transport.name,
        'paired': paired,
        'verified': verified,
        'authToken': authToken,
        'psk': psk,
      };

  factory TvDeviceProfile.fromJson(Map<String, dynamic> json) {
    final brand = TvBrandId.values.firstWhere(
      (b) => b.name == json['brand'],
      orElse: () => TvBrandId.panasonic,
    );
    final transport = TvTransport.values.firstWhere(
      (t) => t.name == json['transport'],
      orElse: () => TvTransport.wifi,
    );
    return TvDeviceProfile(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: json['name']?.toString() ?? 'Smart TV',
      brand: brand,
      ipAddress: json['ipAddress'] as String?,
      macAddress: json['macAddress'] as String?,
      port: (json['port'] as num?)?.toInt(),
      transport: transport,
      paired: json['paired'] == true,
      verified: json['verified'] == true,
      authToken: json['authToken'] as String?,
      psk: json['psk'] as String?,
    );
  }
}

class TvDiscoveryCandidate {
  final String id;
  final String name;
  final TvBrandId brand;
  final String? ipAddress;
  final String? macAddress;
  final int? port;
  final TvTransport transport;
  final String source;
  final String? modelName;
  final bool confirmed;

  const TvDiscoveryCandidate({
    required this.id,
    required this.name,
    required this.brand,
    this.ipAddress,
    this.macAddress,
    this.port,
    required this.transport,
    required this.source,
    this.modelName,
    this.confirmed = false,
  });

  factory TvDiscoveryCandidate.fromJson(Map<String, dynamic> json) {
    final brand = TvBrandId.values.firstWhere(
      (b) => b.name == json['brand'],
      orElse: () => TvBrandId.panasonic,
    );
    return TvDiscoveryCandidate(
      id: json['id']?.toString() ?? '${json['brand']}:${json['ipAddress']}',
      name: json['name']?.toString() ?? '${brand.name.toUpperCase()} TV',
      brand: brand,
      ipAddress: json['ipAddress'] as String?,
      macAddress: json['macAddress'] as String?,
      port: (json['port'] as num?)?.toInt(),
      transport: TvTransport.values.firstWhere(
        (t) => t.name == json['transport'],
        orElse: () => TvTransport.gateway,
      ),
      source: json['source']?.toString() ?? 'ssdp',
      modelName: json['modelName'] as String?,
      confirmed: json['confirmed'] == true,
    );
  }
}

class TvActivityEntry {
  final String time;
  final String source;
  final String text;
  final bool ok;

  const TvActivityEntry({
    required this.time,
    required this.source,
    required this.text,
    required this.ok,
  });
}

String buildTestReportText({
  required List<TvDeviceProfile> tvs,
  required String? activeTvId,
  required List<TvActivityEntry> logs,
  required String gatewayUrl,
  required bool? gatewayOnline,
  String? lastError,
  List<TvDiscoveryCandidate> discovered = const [],
}) {
  final lines = <String>[
    '=== ELLY TV Test Report ===',
    'Time: ${DateTime.now().toIso8601String()}',
    'Gateway: ${gatewayUrl.isEmpty ? "none" : gatewayUrl} (${gatewayOnline == true ? "Online" : gatewayOnline == false ? "Offline" : "Not tested"})',
    '',
    'Saved TVs (${tvs.length}):',
  ];

  if (tvs.isEmpty) {
    lines.add('  (none)');
  } else {
    for (final tv in tvs) {
      final activeTag = tv.id == activeTvId ? ' [ACTIVE]' : '';
      lines.add(
        '  - ${tv.name}$activeTag | brand=${tv.brand.name} | transport=${tv.transport.name} | port=${tv.port ?? "default"} | paired=${tv.paired} | verified=${tv.verified} | hasIp=${tv.ipAddress != null} | hasMac=${tv.macAddress != null}',
      );
    }
  }

  if (discovered.isNotEmpty) {
    lines.addAll(['', 'Last Scan Results (${discovered.length}):']);
    for (final c in discovered) {
      lines.add('  - ${c.name} | brand=${c.brand.name} | transport=${c.transport.name} | port=${c.port ?? "default"}');
    }
  }

  if (lastError != null && lastError.isNotEmpty) {
    lines.addAll(['', 'Last Error: $lastError']);
  }

  lines.addAll(['', 'Activity Log (${logs.length} events, oldest first):']);
  if (logs.isEmpty) {
    lines.add('  (no events recorded yet)');
  } else {
    for (final entry in logs.reversed) {
      lines.add('  [${entry.ok ? "OK" : "FAIL"}] ${entry.time} (${entry.source}) ${entry.text}');
    }
  }
  return lines.join('\n');
}
