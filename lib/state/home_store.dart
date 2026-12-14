import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/home_models.dart';
import '../services/appliance_bridge.dart';
import '../services/bluetooth_service.dart';

class HomeStore extends ChangeNotifier {
  static const _storageKey = 'elly-home-state-v1';

  HomeState _state = _seedState();
  bool _hydrated = false;

  HomeState get state => _state;
  bool get isHydrated => _hydrated;

  int get totalWatts => _state.devices
      .where((d) => d.on)
      .fold<int>(0, (sum, d) => sum + d.watts);

  int get activeCount => _state.devices.where((d) => d.on).length;

  bool get canEdit => _state.role != Role.guest;

  List<String> get alerts {
    final list = <String>[];
    for (final d in _state.devices) {
      if (!d.online) list.add('${d.name} is offline');
      if (d.type == DeviceType.wpt && (d.thermal ?? 0) > 55) {
        list.add('${d.name} thermal warning (${d.thermal}°C)');
      }
    }
    if (totalWatts > 3000) {
      list.add('High total load: ${(totalWatts / 1000).toStringAsFixed(2)} kW');
    }
    return list;
  }

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        _state = _deduplicate(HomeState.fromJson(decoded, _seedState()));
      }
    } catch (_) {
      _state = _seedState();
    }
    _hydrated = true;
    notifyListeners();
    BleService.autoConnectSaved();
  }

  Future<void> _persist() async {
    if (!_hydrated) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, _state.toJsonString());
    } catch (_) {}
  }

  void _commit(HomeState next) {
    _state = next;
    notifyListeners();
    _persist();
  }

  HomeState _deduplicate(HomeState s) {
    final seen = <String, Device>{};
    for (var d in s.devices) {
      if (d.type == DeviceType.tv && d.connectionType == 'ble') {
        d = d.copyWith(connectionType: 'wifi');
      }
      final key = (d.macAddress != null && d.macAddress!.isNotEmpty)
          ? d.macAddress!
          : d.id;
      seen.putIfAbsent(key, () => d);
    }
    return s.copyWith(devices: seen.values.toList());
  }

  HomeState _syncDevices(HomeState s, List<Device> devices) {
    if (s.appMode == AppMode.live) {
      return s.copyWith(devices: devices, liveDevices: devices);
    }
    return s.copyWith(devices: devices);
  }

  LogEntry _makeLog(String text, LogSource source) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    return LogEntry(
      id: '${now.microsecondsSinceEpoch}-${Random().nextInt(9999)}',
      time: '$hh:$mm:$ss',
      source: source,
      text: text,
    );
  }

  HomeState _pushLog(HomeState s, LogEntry entry) {
    return s.copyWith(logs: [entry, ...s.logs].take(60).toList());
  }

  void addLog(String text, [LogSource source = LogSource.system]) {
    _commit(_pushLog(_state, _makeLog(text, source)));
  }

  Future<bool> toggleActivation(String id) async {
    final idx = _state.devices.indexWhere((d) => d.id == id);
    if (idx == -1) return false;
    final d = _state.devices[idx];

    if (!d.activated) {
      if (d.connectionType == 'wifi') {
        await Future.delayed(const Duration(milliseconds: 500));
        updateDevice(id, d.copyWith(activated: true));
        addLog('${d.name} activated on Wi-Fi', LogSource.system);
        return true;
      } else {
        final ok = await BleService.activateDevice(
          d.id,
          macAddress: d.macAddress,
          name: d.name,
        );
        if (ok) {
          updateDevice(id, d.copyWith(activated: true));
          addLog('${d.name} activated via Bluetooth', LogSource.system);
          return true;
        }
        return false;
      }
    } else {
      updateDevice(id, d.copyWith(activated: false));
      addLog('${d.name} deactivated', LogSource.system);
      return true;
    }
  }

  Future<BridgeResult> toggleDevice(String id) async {
    final idx = _state.devices.indexWhere((d) => d.id == id);
    if (idx == -1) return const BridgeResult(success: false, message: 'Device not found');
    var d = _state.devices[idx];

    if (!d.activated && !d.on) {
      await toggleActivation(id);
      d = _state.devices.firstWhere((x) => x.id == id);
    }

    if (d.type == DeviceType.tv && (d.ipAddress == null || d.ipAddress!.isEmpty)) {
      d = d.copyWith(ipAddress: '192.168.1.100', connectionType: 'wifi');
    }

    final result = await ApplianceBridge.sendCommand(
      d,
      state: !d.on,
      value: d.brightness ?? d.temperature ?? d.fanSpeed ?? 0,
    );

    if (result.success) {
      final devices = _state.devices
          .map((x) => x.id == id ? x.copyWith(on: !x.on) : x)
          .toList();
      _commit(
        _pushLog(
          _syncDevices(_state, devices),
          _makeLog('${d.name} turned ${!d.on ? 'ON' : 'OFF'}', LogSource.manual),
        ),
      );
    }
    return result;
  }

  void updateDevice(String id, Device updated) {
    final devices =
        _state.devices.map((x) => x.id == id ? updated : x).toList();
    _commit(_syncDevices(_state, devices));
  }

  void addDevice(Device device) {
    _commit(
      _pushLog(
        _syncDevices(_state, [..._state.devices, device]),
        _makeLog('Device "${device.name}" added', LogSource.manual),
      ),
    );
  }

  void removeDevice(String id) {
    final d = _state.devices.where((x) => x.id == id).firstOrNull;
    final devices = _state.devices.where((x) => x.id != id).toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices),
        _makeLog('Device "${d?.name ?? id}" deleted', LogSource.manual),
      ),
    );
  }

  void addRoom(Room room) {
    if (_state.rooms.any((r) => r.id == room.id)) return;
    _commit(
      _pushLog(
        _state.copyWith(rooms: [..._state.rooms, room]),
        _makeLog('Room "${room.name}" created', LogSource.manual),
      ),
    );
  }

  void allOff() {
    final devices = _state.devices
        .map((x) => (x.type == DeviceType.sensor || x.type == DeviceType.fridge)
            ? x
            : x.copyWith(on: false))
        .toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices),
        _makeLog('Turn Off All, non-critical devices powered down', LogSource.manual),
      ),
    );
  }

  void allOn() {
    final devices = _state.devices
        .map((x) => x.type == DeviceType.sensor ? x : x.copyWith(on: true))
        .toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices),
        _makeLog('Turn On All, devices powered up', LogSource.manual),
      ),
    );
  }

  void nightMode() {
    final devices = _state.devices.map((x) {
      if (x.type == DeviceType.light) {
        return x.copyWith(on: x.roomId == 'bedroom', brightness: 25);
      }
      if (x.type == DeviceType.ac) {
        return x.copyWith(temperature: 24);
      }
      return x;
    }).toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices),
        _makeLog('Night Mode activated', LogSource.manual),
      ),
    );
  }

  void awayMode() {
    final devices = _state.devices
        .map((x) => (x.type == DeviceType.sensor || x.type == DeviceType.fridge)
            ? x
            : x.copyWith(on: false))
        .toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices).copyWith(
          cameraEnabled: true,
          cameraPrivacy: false,
          cameraMotionAlerts: true,
        ),
        _makeLog('Away Mode activated, security armed', LogSource.manual),
      ),
    );
  }

  void energySaver() {
    final devices = _state.devices.map((x) {
      if (x.type == DeviceType.light) {
        return x.copyWith(brightness: min(x.brightness ?? 60, 50));
      }
      if (x.type == DeviceType.ac) {
        return x.copyWith(temperature: max(x.temperature ?? 24, 26));
      }
      if (x.type == DeviceType.plug && x.name.toLowerCase().contains('tv')) {
        return x.copyWith(on: false);
      }
      if (x.type == DeviceType.tv) {
        return x.copyWith(on: false);
      }
      return x;
    }).toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices),
        _makeLog('Energy Saver Mode applied', LogSource.manual),
      ),
    );
  }

  void emergencyShutdown() {
    final devices = _state.devices
        .map((x) => x.type == DeviceType.fridge ? x : x.copyWith(on: false))
        .toList();
    _commit(
      _pushLog(
        _syncDevices(_state, devices),
        _makeLog(
          'EMERGENCY SHUTDOWN executed, power cut to all non-critical devices',
          LogSource.system,
        ),
      ),
    );
  }

  void toggleAutomation(String id) {
    final target = _state.automations.where((a) => a.id == id).firstOrNull;
    final automations = _state.automations
        .map((a) => a.id == id ? a.copyWith(enabled: !a.enabled) : a)
        .toList();
    _commit(
      _pushLog(
        _state.copyWith(automations: automations),
        _makeLog(
          'Automation "${target?.name ?? id}" ${target?.enabled == true ? 'disabled' : 'enabled'}',
          LogSource.manual,
        ),
      ),
    );
  }

  void addAutomation(Automation automation) {
    _commit(
      _pushLog(
        _state.copyWith(automations: [automation, ..._state.automations]),
        _makeLog('Automation "${automation.name}" created', LogSource.manual),
      ),
    );
  }

  void setRole(Role role) {
    _commit(
      _pushLog(
        _state.copyWith(role: role),
        _makeLog('Active role switched to ${role.name}', LogSource.system),
      ),
    );
  }

  void patchCamera({
    bool? cameraEnabled,
    bool? cameraPrivacy,
    bool? cameraMotionAlerts,
    bool? cameraRecording,
  }) {
    _commit(
      _state.copyWith(
        cameraEnabled: cameraEnabled,
        cameraPrivacy: cameraPrivacy,
        cameraMotionAlerts: cameraMotionAlerts,
        cameraRecording: cameraRecording,
      ),
    );
  }

  void failover(String key) {
    final idx = _state.fallback.indexWhere((f) => f.key == key);
    if (idx == -1) return;
    final updated = <FallbackTier>[];
    for (int i = 0; i < _state.fallback.length; i++) {
      final f = _state.fallback[i];
      if (i < idx) {
        updated.add(f.copyWith(status: FallbackStatus.down));
      } else if (i == idx) {
        updated.add(f.copyWith(status: FallbackStatus.active));
      } else {
        updated.add(f.copyWith(status: FallbackStatus.standby));
      }
    }
    _commit(
      _pushLog(
        _state.copyWith(fallback: updated),
        _makeLog('Failover -> routing via ${_state.fallback[idx].path}', LogSource.system),
      ),
    );
  }

  void restoreNetwork() {
    final updated = [
      for (int i = 0; i < _state.fallback.length; i++)
        _state.fallback[i].copyWith(
          status: i == 0 ? FallbackStatus.active : FallbackStatus.standby,
        ),
    ];
    _commit(
      _pushLog(
        _state.copyWith(fallback: updated),
        _makeLog('Network restored, primary local route re-established', LogSource.system),
      ),
    );
  }

  void addMember(Member member) {
    _commit(
      _pushLog(
        _state.copyWith(members: [member, ..._state.members]),
        _makeLog('Member "${member.name}" added (${member.role.name})', LogSource.manual),
      ),
    );
  }

  void updateMember(String id, Member updated) {
    final members = _state.members.map((m) => m.id == id ? updated : m).toList();
    _commit(
      _pushLog(
        _state.copyWith(members: members),
        _makeLog('Member access updated', LogSource.manual),
      ),
    );
  }

  void removeMember(String id) {
    final m = _state.members.where((x) => x.id == id).firstOrNull;
    final members = _state.members.where((x) => x.id != id).toList();
    _commit(
      _pushLog(
        _state.copyWith(members: members),
        _makeLog('Member "${m?.name ?? id}" removed', LogSource.manual),
      ),
    );
  }

  void switchMode(AppMode mode) {
    if (mode == _state.appMode) return;
    if (mode == AppMode.demo) {
      _commit(
        _pushLog(
          _state.copyWith(appMode: AppMode.demo, devices: _seedDevices),
          _makeLog('Switched to Demo Mode', LogSource.system),
        ),
      );
    } else {
      _commit(
        _pushLog(
          _state.copyWith(appMode: AppMode.live, devices: _state.liveDevices),
          _makeLog('Switched to Live Mode', LogSource.system),
        ),
      );
    }
  }

  bool runVoiceCommand(String text, {bool silent = false}) {
    final t = text.toLowerCase().trim();
    if (t.isEmpty) return false;
    if (!silent) {
      addLog('"$text"', LogSource.voice);
    }

    if (t.contains('emergency')) return true;
    if (t.contains('energy') && t.contains('saver')) {
      energySaver();
      return true;
    }
    if (t.contains('night')) {
      nightMode();
      return true;
    }
    if (t.contains('away')) {
      awayMode();
      return true;
    }

    final wantsOff = RegExp(r'\b(off|shut|disable|power down|deactivate)\b').hasMatch(t);
    final wantsOn = !wantsOff &&
        RegExp(r'\b(on|enable|power up|start|activate|switch on)\b').hasMatch(t);

    final tempMatch = RegExp(r'(\d{2})\s*(?:degree|degrees|°|c)?').firstMatch(t);
    if (t.contains('ac') ||
        t.contains('temperature') ||
        t.contains('degree') ||
        t.contains('air con')) {
      final room = _state.rooms
          .where((r) => t.contains(r.name.toLowerCase().split(' ').first))
          .firstOrNull;
      final ac = _state.devices
          .where((d) =>
              d.type == DeviceType.ac && (room == null || d.roomId == room.id))
          .firstOrNull;
      if (ac != null && tempMatch != null) {
        final temp = int.tryParse(tempMatch.group(1)!) ?? 24;
        updateDevice(ac.id, ac.copyWith(temperature: temp, on: true));
        addLog('${ac.name} set to $temp°C', LogSource.voice);
        return true;
      }
    }

    if (wantsOn || wantsOff) {
      final hasAll = t.contains('all') || t.contains('everything');
      DeviceType? typeWord;
      if (t.contains('light')) {
        typeWord = DeviceType.light;
      } else if (t.contains('ac') || t.contains('air con')) {
        typeWord = DeviceType.ac;
      } else if (t.contains('fan')) {
        typeWord = DeviceType.fan;
      } else if (t.contains('fridge') || t.contains('refriger')) {
        typeWord = DeviceType.fridge;
      } else if (t.contains('tv') || t.contains('television')) {
        typeWord = DeviceType.tv;
      } else if (t.contains('plug')) {
        typeWord = DeviceType.plug;
      }

      final room = _state.rooms
          .where((r) => t.contains(r.name.toLowerCase().split(' ').first))
          .firstOrNull;

      if (hasAll && typeWord == null && room == null) {
        if (wantsOn) {
          allOn();
        } else {
          allOff();
        }
        return true;
      }

      var targets =
          _state.devices.where((d) => d.type != DeviceType.sensor).toList();
      if (typeWord != null) {
        targets = targets.where((d) => d.type == typeWord).toList();
      }
      if (room != null) {
        targets = targets.where((d) => d.roomId == room.id).toList();
      }
      if (typeWord == null && room == null) {
        targets = _state.devices
            .where((d) => d.name
                .toLowerCase()
                .split(RegExp(r'\s+'))
                .any((w) => w.length > 2 && t.contains(w)))
            .toList();
      }

      if (targets.isNotEmpty) {
        final ids = targets.map((d) => d.id).toSet();
        final devices = _state.devices
            .map((d) => ids.contains(d.id) ? d.copyWith(on: wantsOn) : d)
            .toList();
        final scope = targets.length == 1
            ? targets.first.name
            : '${targets.length} ${typeWord != null ? '${typeWord.name}s' : 'devices'}${room != null ? ' in ${room.name}' : ''}';
        _commit(
          _pushLog(
            _syncDevices(_state, devices),
            _makeLog('$scope turned ${wantsOn ? 'ON' : 'OFF'}', LogSource.voice),
          ),
        );
        return true;
      }
    }

    if (!silent) {
      addLog('Intent unresolved, no matching device', LogSource.system);
    }
    return false;
  }

  static const List<Room> _seedRooms = [
    Room(id: 'living', name: 'Living Room'),
    Room(id: 'kitchen', name: 'Kitchen'),
    Room(id: 'bedroom', name: 'Bedroom'),
    Room(id: 'office', name: 'Office'),
  ];

  static const List<Device> _seedDevices = [
    Device(
      id: 'ELLY-LT-01',
      name: 'Ceiling Lights',
      type: DeviceType.light,
      roomId: 'living',
      on: true,
      online: true,
      watts: 28,
      brightness: 80,
      colorTemp: 4000,
    ),
    Device(
      id: 'ELLY-LT-02',
      name: 'Floor Lamp',
      type: DeviceType.light,
      roomId: 'living',
      on: false,
      online: true,
      watts: 12,
      brightness: 60,
      colorTemp: 3000,
      connectionType: 'wifi',
      ipAddress: '192.168.1.100',
    ),
    Device(
      id: 'ELLY-AC-01',
      name: 'Living AC',
      type: DeviceType.ac,
      roomId: 'living',
      on: true,
      online: true,
      watts: 1100,
      temperature: 24,
      fanSpeed: 2,
      mode: 'Cool',
      connectionType: 'wifi',
      ipAddress: '192.168.1.101',
    ),
    Device(
      id: 'ELLY-PL-01',
      name: 'TV Smart Plug',
      type: DeviceType.plug,
      roomId: 'living',
      on: true,
      online: true,
      watts: 95,
      connectionType: 'wifi',
      ipAddress: '192.168.1.102',
    ),
    Device(
      id: 'ELLY-LT-03',
      name: 'Kitchen Lights',
      type: DeviceType.light,
      roomId: 'kitchen',
      on: true,
      online: true,
      watts: 22,
      brightness: 100,
      colorTemp: 5000,
      connectionType: 'wifi',
      ipAddress: '192.168.1.103',
    ),
    Device(
      id: 'ELLY-FR-01',
      name: 'Refrigerator',
      type: DeviceType.fridge,
      roomId: 'kitchen',
      on: true,
      online: true,
      watts: 150,
      connectionType: 'wifi',
      ipAddress: '192.168.1.104',
    ),
    Device(
      id: 'ELLY-AP-01',
      name: 'Coffee Maker',
      type: DeviceType.appliance,
      roomId: 'kitchen',
      on: false,
      online: true,
      watts: 800,
      connectionType: 'wifi',
      ipAddress: '192.168.1.105',
    ),
    Device(
      id: 'ELLY-SN-01',
      name: 'Door Sensor',
      type: DeviceType.sensor,
      roomId: 'kitchen',
      on: true,
      online: true,
      watts: 1,
    ),
    Device(
      id: 'ELLY-AC-02',
      name: 'Bedroom AC',
      type: DeviceType.ac,
      roomId: 'bedroom',
      on: false,
      online: true,
      watts: 950,
      temperature: 23,
      fanSpeed: 1,
      mode: 'Cool',
    ),
    Device(
      id: 'ELLY-LT-04',
      name: 'Bedside Lights',
      type: DeviceType.light,
      roomId: 'bedroom',
      on: false,
      online: true,
      watts: 9,
      brightness: 40,
      colorTemp: 2700,
    ),
    Device(
      id: 'ELLY-FN-01',
      name: 'Ceiling Fan',
      type: DeviceType.fan,
      roomId: 'bedroom',
      on: true,
      online: true,
      watts: 55,
      fanSpeed: 2,
    ),
    Device(
      id: 'ELLY-SN-02',
      name: 'Motion Sensor',
      type: DeviceType.sensor,
      roomId: 'bedroom',
      on: true,
      online: true,
      watts: 1,
    ),
    Device(
      id: 'ELLY-LT-05',
      name: 'Desk Light',
      type: DeviceType.light,
      roomId: 'office',
      on: true,
      online: true,
      watts: 15,
      brightness: 90,
      colorTemp: 5500,
    ),
    Device(
      id: 'ELLY-PL-02',
      name: 'Workstation Plug',
      type: DeviceType.plug,
      roomId: 'office',
      on: true,
      online: true,
      watts: 210,
    ),
    Device(
      id: 'ELLY-WPT-01',
      name: 'Wireless Power Transmitter',
      type: DeviceType.wpt,
      roomId: 'office',
      on: true,
      online: true,
      watts: 320,
      output: 65,
      thermal: 38,
    ),
    Device(
      id: 'ELLY-SN-03',
      name: 'Temperature Sensor',
      type: DeviceType.sensor,
      roomId: 'office',
      on: true,
      online: false,
      watts: 1,
    ),
  ];

  static const List<Automation> _seedAutomations = [
    Automation(
      id: 'au-1',
      name: 'Auto Lights Off',
      type: AutomationType.presence,
      description: 'If no motion detected for 20 minutes -> turn off lights.',
      enabled: true,
    ),
    Automation(
      id: 'au-2',
      name: 'Goodnight Routine',
      type: AutomationType.time,
      description: 'At 11:00 PM -> dim bedroom lights and lower AC.',
      enabled: true,
    ),
    Automation(
      id: 'au-3',
      name: 'Energy Guard',
      type: AutomationType.energy,
      description:
          'If total usage exceeds 3 kW -> notify and pause non-critical plugs.',
      enabled: false,
    ),
    Automation(
      id: 'au-4',
      name: 'Open Door Alert',
      type: AutomationType.sensor,
      description: 'When door sensor opens while Away Mode is on -> send alert.',
      enabled: true,
    ),
  ];

  static const List<FallbackTier> _seedFallback = [
    FallbackTier(
      key: 'lan',
      label: 'Primary',
      path: 'Local LAN / MQTT',
      scenario: 'Direct high-speed local control. Zero internet dependency.',
      status: FallbackStatus.active,
    ),
    FallbackTier(
      key: 'ble',
      label: 'Fallback 1',
      path: 'Bluetooth Low Energy',
      scenario:
          'If Wi-Fi router crashes, control nearby critical devices over BLE.',
      status: FallbackStatus.standby,
    ),
    FallbackTier(
      key: 'cloud',
      label: 'Fallback 2',
      path: 'Vendor Cloud API',
      scenario:
          'Last resort polling of official cloud API if local API is lost.',
      status: FallbackStatus.standby,
    ),
  ];

  static const List<Member> _seedMembers = [
    Member(
      id: 'm-1',
      name: 'Sarah Mitchell',
      role: Role.family,
      scope: AccessScope.all,
      roomIds: [],
      deviceIds: [],
      note: 'Full home access',
    ),
    Member(
      id: 'm-2',
      name: 'Baby Noah',
      role: Role.family,
      scope: AccessScope.devices,
      roomIds: [],
      deviceIds: ['ELLY-LT-04', 'ELLY-FN-01'],
      note: 'Nursery only, bedside light & fan',
    ),
    Member(
      id: 'm-3',
      name: 'Liam (Guest)',
      role: Role.guest,
      scope: AccessScope.rooms,
      roomIds: ['living'],
      deviceIds: [],
      note: 'Living room access during stay',
    ),
    Member(
      id: 'm-4',
      name: 'Emma (Guest)',
      role: Role.guest,
      scope: AccessScope.rooms,
      roomIds: ['kitchen', 'living'],
      deviceIds: [],
      note: 'Kitchen & living room',
    ),
  ];

  static HomeState _seedState() => HomeState(
        appMode: AppMode.live,
        liveDevices: _seedDevices,
        rooms: _seedRooms,
        devices: _seedDevices,
        automations: _seedAutomations,
        role: Role.owner,
        cameraEnabled: false,
        cameraPrivacy: true,
        cameraMotionAlerts: true,
        cameraRecording: false,
        fallback: _seedFallback,
        members: _seedMembers,
        logs: const [
          LogEntry(
            id: 'initial-log-0',
            time: 'System Start',
            source: LogSource.system,
            text: 'ELLY Home Automation online. 16 devices registered.',
          ),
        ],
      );
}
