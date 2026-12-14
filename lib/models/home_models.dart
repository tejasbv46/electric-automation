import 'dart:convert';

enum DeviceType {
  light,
  plug,
  ac,
  fan,
  fridge,
  appliance,
  sensor,
  tv,
  lock,
  vacuum,
  sprinkler,
  speaker,
  hub,
  wpt,
}

enum Role { owner, family, guest }

enum AutomationType { time, condition, sensor, energy, presence }

enum LogSource { manual, voice, system }

enum AccessScope { all, rooms, devices }

enum FallbackStatus { active, standby, down }

enum AppMode { demo, live }

class Device {
  final String id;
  final String name;
  final DeviceType type;
  final String roomId;
  final bool on;
  final bool online;
  final bool activated;
  final int watts;
  final int? brightness;
  final int? colorTemp;
  final String? color;
  final String? lightMode;
  final int? temperature;
  final int? fanSpeed;
  final String? mode;
  final int? output;
  final int? thermal;
  final List<Role>? assignedRoles;
  final String? macAddress;
  final String? ipAddress;
  final String? brand;
  final String? ecosystem;
  final String? cloudDeviceId;
  final String? cloudToken;
  final String? connectionType;

  const Device({
    required this.id,
    required this.name,
    required this.type,
    required this.roomId,
    required this.on,
    required this.online,
    this.activated = false,
    required this.watts,
    this.brightness,
    this.colorTemp,
    this.color,
    this.lightMode,
    this.temperature,
    this.fanSpeed,
    this.mode,
    this.output,
    this.thermal,
    this.assignedRoles,
    this.macAddress,
    this.ipAddress,
    this.brand,
    this.ecosystem,
    this.cloudDeviceId,
    this.cloudToken,
    this.connectionType,
  });

  Device copyWith({
    String? id,
    String? name,
    DeviceType? type,
    String? roomId,
    bool? on,
    bool? online,
    bool? activated,
    int? watts,
    int? brightness,
    int? colorTemp,
    String? color,
    bool clearColor = false,
    String? lightMode,
    int? temperature,
    int? fanSpeed,
    String? mode,
    int? output,
    int? thermal,
    List<Role>? assignedRoles,
    String? macAddress,
    bool clearMacAddress = false,
    String? ipAddress,
    String? brand,
    String? ecosystem,
    String? cloudDeviceId,
    String? cloudToken,
    String? connectionType,
  }) {
    return Device(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      roomId: roomId ?? this.roomId,
      on: on ?? this.on,
      online: online ?? this.online,
      activated: activated ?? this.activated,
      watts: watts ?? this.watts,
      brightness: brightness ?? this.brightness,
      colorTemp: colorTemp ?? this.colorTemp,
      color: clearColor ? null : (color ?? this.color),
      lightMode: lightMode ?? this.lightMode,
      temperature: temperature ?? this.temperature,
      fanSpeed: fanSpeed ?? this.fanSpeed,
      mode: mode ?? this.mode,
      output: output ?? this.output,
      thermal: thermal ?? this.thermal,
      assignedRoles: assignedRoles ?? this.assignedRoles,
      macAddress: clearMacAddress ? null : (macAddress ?? this.macAddress),
      ipAddress: ipAddress ?? this.ipAddress,
      brand: brand ?? this.brand,
      ecosystem: ecosystem ?? this.ecosystem,
      cloudDeviceId: cloudDeviceId ?? this.cloudDeviceId,
      cloudToken: cloudToken ?? this.cloudToken,
      connectionType: connectionType ?? this.connectionType,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'roomId': roomId,
        'on': on,
        'online': online,
        'activated': activated,
        'watts': watts,
        if (brightness != null) 'brightness': brightness,
        if (colorTemp != null) 'colorTemp': colorTemp,
        if (color != null) 'color': color,
        if (lightMode != null) 'lightMode': lightMode,
        if (temperature != null) 'temperature': temperature,
        if (fanSpeed != null) 'fanSpeed': fanSpeed,
        if (mode != null) 'mode': mode,
        if (output != null) 'output': output,
        if (thermal != null) 'thermal': thermal,
        if (assignedRoles != null)
          'assignedRoles': assignedRoles!.map((r) => r.name).toList(),
        if (macAddress != null) 'macAddress': macAddress,
        if (ipAddress != null) 'ipAddress': ipAddress,
        if (brand != null) 'brand': brand,
        if (ecosystem != null) 'ecosystem': ecosystem,
        if (cloudDeviceId != null) 'cloudDeviceId': cloudDeviceId,
        if (cloudToken != null) 'cloudToken': cloudToken,
        if (connectionType != null) 'connectionType': connectionType,
      };

  factory Device.fromJson(Map<String, dynamic> json) {
    return Device(
      id: json['id'] as String,
      name: json['name'] as String,
      type: DeviceType.values.firstWhere(
        (e) => e.name == json['type'],
        orElse: () => DeviceType.plug,
      ),
      roomId: json['roomId'] as String,
      on: json['on'] as bool? ?? false,
      online: json['online'] as bool? ?? true,
      activated: json['activated'] as bool? ?? false,
      watts: (json['watts'] as num?)?.toInt() ?? 0,
      brightness: (json['brightness'] as num?)?.toInt(),
      colorTemp: (json['colorTemp'] as num?)?.toInt(),
      color: json['color'] as String?,
      lightMode: json['lightMode'] as String?,
      temperature: (json['temperature'] as num?)?.toInt(),
      fanSpeed: (json['fanSpeed'] as num?)?.toInt(),
      mode: json['mode'] as String?,
      output: (json['output'] as num?)?.toInt(),
      thermal: (json['thermal'] as num?)?.toInt(),
      assignedRoles: (json['assignedRoles'] as List<dynamic>?)
          ?.map((r) => Role.values.firstWhere(
                (e) => e.name == r,
                orElse: () => Role.owner,
              ))
          .toList(),
      macAddress: json['macAddress'] as String?,
      ipAddress: json['ipAddress'] as String?,
      brand: json['brand'] as String?,
      ecosystem: json['ecosystem'] as String?,
      cloudDeviceId: json['cloudDeviceId'] as String?,
      cloudToken: json['cloudToken'] as String?,
      connectionType: json['connectionType'] as String?,
    );
  }
}

class Room {
  final String id;
  final String name;

  const Room({required this.id, required this.name});

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory Room.fromJson(Map<String, dynamic> json) => Room(
        id: json['id'] as String,
        name: json['name'] as String,
      );
}

class Automation {
  final String id;
  final String name;
  final AutomationType type;
  final String description;
  final bool enabled;

  const Automation({
    required this.id,
    required this.name,
    required this.type,
    required this.description,
    required this.enabled,
  });

  Automation copyWith({bool? enabled}) => Automation(
        id: id,
        name: name,
        type: type,
        description: description,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'description': description,
        'enabled': enabled,
      };

  factory Automation.fromJson(Map<String, dynamic> json) => Automation(
        id: json['id'] as String,
        name: json['name'] as String,
        type: AutomationType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => AutomationType.time,
        ),
        description: json['description'] as String,
        enabled: json['enabled'] as bool? ?? false,
      );
}

class LogEntry {
  final String id;
  final String time;
  final LogSource source;
  final String text;

  const LogEntry({
    required this.id,
    required this.time,
    required this.source,
    required this.text,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'time': time,
        'source': source.name,
        'text': text,
      };

  factory LogEntry.fromJson(Map<String, dynamic> json) => LogEntry(
        id: json['id'] as String,
        time: json['time'] as String,
        source: LogSource.values.firstWhere(
          (e) => e.name == json['source'],
          orElse: () => LogSource.system,
        ),
        text: json['text'] as String,
      );
}

class Member {
  final String id;
  final String name;
  final Role role;
  final AccessScope scope;
  final List<String> roomIds;
  final List<String> deviceIds;
  final String? note;

  const Member({
    required this.id,
    required this.name,
    required this.role,
    required this.scope,
    required this.roomIds,
    required this.deviceIds,
    this.note,
  });

  Member copyWith({
    String? id,
    String? name,
    Role? role,
    AccessScope? scope,
    List<String>? roomIds,
    List<String>? deviceIds,
    String? note,
  }) {
    return Member(
      id: id ?? this.id,
      name: name ?? this.name,
      role: role ?? this.role,
      scope: scope ?? this.scope,
      roomIds: roomIds ?? this.roomIds,
      deviceIds: deviceIds ?? this.deviceIds,
      note: note ?? this.note,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role.name,
        'scope': scope.name,
        'roomIds': roomIds,
        'deviceIds': deviceIds,
        if (note != null) 'note': note,
      };

  factory Member.fromJson(Map<String, dynamic> json) => Member(
        id: json['id'] as String,
        name: json['name'] as String,
        role: Role.values.firstWhere(
          (e) => e.name == json['role'],
          orElse: () => Role.family,
        ),
        scope: AccessScope.values.firstWhere(
          (e) => e.name == json['scope'],
          orElse: () => AccessScope.rooms,
        ),
        roomIds: List<String>.from(json['roomIds'] ?? const []),
        deviceIds: List<String>.from(json['deviceIds'] ?? const []),
        note: json['note'] as String?,
      );
}

class FallbackTier {
  final String key;
  final String label;
  final String path;
  final String scenario;
  final FallbackStatus status;

  const FallbackTier({
    required this.key,
    required this.label,
    required this.path,
    required this.scenario,
    required this.status,
  });

  FallbackTier copyWith({FallbackStatus? status}) => FallbackTier(
        key: key,
        label: label,
        path: path,
        scenario: scenario,
        status: status ?? this.status,
      );

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'path': path,
        'scenario': scenario,
        'status': status.name,
      };

  factory FallbackTier.fromJson(Map<String, dynamic> json) => FallbackTier(
        key: json['key'] as String,
        label: json['label'] as String,
        path: json['path'] as String,
        scenario: json['scenario'] as String,
        status: FallbackStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => FallbackStatus.standby,
        ),
      );
}

class HomeState {
  final AppMode appMode;
  final List<Device> liveDevices;
  final List<Room> rooms;
  final List<Device> devices;
  final List<Automation> automations;
  final List<LogEntry> logs;
  final Role role;
  final bool cameraEnabled;
  final bool cameraPrivacy;
  final bool cameraMotionAlerts;
  final bool cameraRecording;
  final List<FallbackTier> fallback;
  final List<Member> members;

  const HomeState({
    required this.appMode,
    required this.liveDevices,
    required this.rooms,
    required this.devices,
    required this.automations,
    required this.logs,
    required this.role,
    required this.cameraEnabled,
    required this.cameraPrivacy,
    required this.cameraMotionAlerts,
    required this.cameraRecording,
    required this.fallback,
    required this.members,
  });

  HomeState copyWith({
    AppMode? appMode,
    List<Device>? liveDevices,
    List<Room>? rooms,
    List<Device>? devices,
    List<Automation>? automations,
    List<LogEntry>? logs,
    Role? role,
    bool? cameraEnabled,
    bool? cameraPrivacy,
    bool? cameraMotionAlerts,
    bool? cameraRecording,
    List<FallbackTier>? fallback,
    List<Member>? members,
  }) {
    return HomeState(
      appMode: appMode ?? this.appMode,
      liveDevices: liveDevices ?? this.liveDevices,
      rooms: rooms ?? this.rooms,
      devices: devices ?? this.devices,
      automations: automations ?? this.automations,
      logs: logs ?? this.logs,
      role: role ?? this.role,
      cameraEnabled: cameraEnabled ?? this.cameraEnabled,
      cameraPrivacy: cameraPrivacy ?? this.cameraPrivacy,
      cameraMotionAlerts: cameraMotionAlerts ?? this.cameraMotionAlerts,
      cameraRecording: cameraRecording ?? this.cameraRecording,
      fallback: fallback ?? this.fallback,
      members: members ?? this.members,
    );
  }

  Map<String, dynamic> toJson() => {
        'appMode': appMode.name,
        'liveDevices': liveDevices.map((d) => d.toJson()).toList(),
        'rooms': rooms.map((r) => r.toJson()).toList(),
        'devices': devices.map((d) => d.toJson()).toList(),
        'automations': automations.map((a) => a.toJson()).toList(),
        'logs': logs.map((l) => l.toJson()).toList(),
        'role': role.name,
        'cameraEnabled': cameraEnabled,
        'cameraPrivacy': cameraPrivacy,
        'cameraMotionAlerts': cameraMotionAlerts,
        'cameraRecording': cameraRecording,
        'fallback': fallback.map((f) => f.toJson()).toList(),
        'members': members.map((m) => m.toJson()).toList(),
      };

  String toJsonString() => jsonEncode(toJson());

  factory HomeState.fromJson(Map<String, dynamic> json, HomeState fallbackSeed) {
    return HomeState(
      appMode: AppMode.values.firstWhere(
        (e) => e.name == json['appMode'],
        orElse: () => fallbackSeed.appMode,
      ),
      liveDevices: (json['liveDevices'] as List<dynamic>?)
              ?.map((e) => Device.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.liveDevices,
      rooms: (json['rooms'] as List<dynamic>?)
              ?.map((e) => Room.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.rooms,
      devices: (json['devices'] as List<dynamic>?)
              ?.map((e) => Device.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.devices,
      automations: (json['automations'] as List<dynamic>?)
              ?.map((e) => Automation.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.automations,
      logs: (json['logs'] as List<dynamic>?)
              ?.map((e) => LogEntry.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.logs,
      role: Role.values.firstWhere(
        (e) => e.name == json['role'],
        orElse: () => fallbackSeed.role,
      ),
      cameraEnabled:
          json['cameraEnabled'] as bool? ?? fallbackSeed.cameraEnabled,
      cameraPrivacy:
          json['cameraPrivacy'] as bool? ?? fallbackSeed.cameraPrivacy,
      cameraMotionAlerts: json['cameraMotionAlerts'] as bool? ??
          fallbackSeed.cameraMotionAlerts,
      cameraRecording:
          json['cameraRecording'] as bool? ?? fallbackSeed.cameraRecording,
      fallback: (json['fallback'] as List<dynamic>?)
              ?.map((e) => FallbackTier.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.fallback,
      members: (json['members'] as List<dynamic>?)
              ?.map((e) => Member.fromJson(e as Map<String, dynamic>))
              .toList() ??
          fallbackSeed.members,
    );
  }
}

class DiscoveredHardware {
  final String id;
  final String name;
  final String type; // 'wifi' or 'ble'
  final String address;
  final String? ecosystem;
  final bool isPaired;

  const DiscoveredHardware({
    required this.id,
    required this.name,
    required this.type,
    required this.address,
    this.ecosystem,
    this.isPaired = false,
  });
}

class RegisteredFace {
  final String id;
  final String name;
  final String createdAt;

  const RegisteredFace({
    required this.id,
    required this.name,
    required this.createdAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt,
      };

  factory RegisteredFace.fromJson(Map<String, dynamic> json) => RegisteredFace(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: json['createdAt'] as String? ?? '',
      );
}

String deviceTypeLabel(DeviceType type) {
  switch (type) {
    case DeviceType.light:
      return 'Light';
    case DeviceType.plug:
      return 'Smart Plug';
    case DeviceType.ac:
      return 'Air Conditioner';
    case DeviceType.fan:
      return 'Fan';
    case DeviceType.fridge:
      return 'Refrigerator';
    case DeviceType.appliance:
      return 'Appliance';
    case DeviceType.sensor:
      return 'Sensor';
    case DeviceType.tv:
      return 'Smart TV';
    case DeviceType.lock:
      return 'Smart Lock';
    case DeviceType.vacuum:
      return 'Robot Vacuum';
    case DeviceType.sprinkler:
      return 'Sprinkler';
    case DeviceType.speaker:
      return 'Smart Speaker';
    case DeviceType.hub:
      return 'Smart Hub';
    case DeviceType.wpt:
      return 'Wireless Power Transmitter';
  }
}
