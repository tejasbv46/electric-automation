import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/home_models.dart';
import '../services/bluetooth_service.dart';
import '../services/tv_services.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';

class AddDeviceScreen extends StatefulWidget {
  const AddDeviceScreen({super.key});

  @override
  State<AddDeviceScreen> createState() => _AddDeviceScreenState();
}

class _AddDeviceScreenState extends State<AddDeviceScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _radarCtrl;
  final List<DiscoveredHardware> _discovered = [];
  DiscoveredHardware? _selected;
  bool _scanning = true;

  final _nameCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();
  String _roomId = 'living';
  DeviceType _type = DeviceType.light;

  @override
  void initState() {
    super.initState();
    _radarCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    final rooms = context.read<HomeStore>().state.rooms;
    if (rooms.isNotEmpty) _roomId = rooms.first.id;
    _startScan();
  }

  @override
  void dispose() {
    _radarCtrl.dispose();
    _nameCtrl.dispose();
    _addrCtrl.dispose();
    super.dispose();
  }

  Future<void> _startScan() async {
    setState(() {
      _scanning = true;
      _discovered.clear();
    });

    // Parallel BLE + TV discovery
    final bleFuture = BleService.scanDevices().then((list) {
      if (!mounted) return;
      for (final item in list) {
        if (!_discovered.any((d) => d.address == item.address)) {
          setState(() => _discovered.add(item));
        }
      }
    });

    final samsungFuture = TvDiscoveryService.autoDiscoverSamsungTV().then((ip) {
      if (!mounted || ip == null) return;
      if (!_discovered.any((d) => d.address == ip)) {
        setState(() => _discovered.add(DiscoveredHardware(
              id: 'samsung-${ip.replaceAll('.', '')}',
              name: 'Samsung Smart TV',
              type: 'wifi',
              address: ip,
              ecosystem: 'samsung_tv',
            )));
      }
    });

    final panasonicFuture = TvDiscoveryService.autoDiscoverPanasonicTV().then((ip) {
      if (!mounted || ip == null) return;
      if (!_discovered.any((d) => d.address == ip)) {
        setState(() => _discovered.add(DiscoveredHardware(
              id: 'panasonic-${ip.replaceAll('.', '')}',
              name: 'Panasonic Smart TV',
              type: 'wifi',
              address: ip,
              ecosystem: 'panasonic',
            )));
      }
    });

    await Future.wait([bleFuture, samsungFuture, panasonicFuture]);
    if (mounted) setState(() => _scanning = false);
  }

  void _selectHardware(DiscoveredHardware hw) {
    final lower = hw.name.toLowerCase();
    var guessed = DeviceType.light;
    if (lower.contains('plug') || lower.contains('socket')) {
      guessed = DeviceType.plug;
    } else if (lower.contains('ac') || lower.contains('air')) {
      guessed = DeviceType.ac;
    } else if (lower.contains('fan')) {
      guessed = DeviceType.fan;
    } else if (lower.contains('tv') || lower.contains('panasonic')) {
      guessed = DeviceType.tv;
    }

    setState(() {
      _selected = hw;
      _nameCtrl.text = hw.name;
      _addrCtrl.text = hw.address;
      _type = guessed;
    });
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final addr = _addrCtrl.text.trim();
    if (name.isEmpty) {
      showEllyToast(context, 'Please enter a device name.', isError: true);
      return;
    }

    final isIp = addr.contains('.');
    final watts = _type == DeviceType.light
        ? 10
        : _type == DeviceType.ac
            ? 1000
            : _type == DeviceType.tv
                ? 120
                : 50;

    final device = Device(
      id: _selected?.id ?? 'ELLY-DEV-${Random().nextInt(9999)}',
      name: name,
      type: _type,
      roomId: _roomId,
      on: false,
      online: true,
      watts: watts,
      connectionType: (_type == DeviceType.tv || isIp) ? 'wifi' : 'ble',
      ecosystem: _selected?.ecosystem ?? 'generic',
      ipAddress: isIp ? addr : null,
      macAddress: !isIp && addr.isNotEmpty ? addr : null,
    );

    context.read<HomeStore>().addDevice(device);
    showEllyToast(context, 'Device "${device.name}" added successfully.');
    context.go('/all-devices');
  }

  @override
  Widget build(BuildContext context) {
    final rooms = context.watch<HomeStore>().state.rooms;
    final primary = Theme.of(context).colorScheme.primary;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () {
                if (_selected != null) {
                  setState(() => _selected = null);
                } else {
                  context.pop();
                }
              },
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _selected == null ? 'Discover Devices' : 'Setup Device',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    _selected == null
                        ? 'Scanning for local smart appliances...'
                        : 'Configure your new smart device.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            if (_selected == null)
              TextButton.icon(
                onPressed: () => _selectHardware(
                  const DiscoveredHardware(
                    id: 'MANUAL-DEV',
                    name: 'Custom Device',
                    type: 'wifi',
                    address: '192.168.1.120',
                  ),
                ),
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Manual'),
              ),
          ],
        ),
        const SizedBox(height: 18),
        if (_selected == null) ...[
          // Radar animation
          SizedBox(
            height: 170,
            child: AnimatedBuilder(
              animation: _radarCtrl,
              builder: (context, _) {
                final v = _radarCtrl.value;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 90 + v * 70,
                      height: 90 + v * 70,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: primary.withValues(alpha: (1 - v) * 0.5),
                          width: 2,
                        ),
                      ),
                    ),
                    Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: primary.withValues(alpha: 0.25)),
                      ),
                    ),
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: primary,
                        boxShadow: [
                          BoxShadow(
                            color: primary.withValues(alpha: 0.45),
                            blurRadius: 24,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.radar_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'DISCOVERED IN AREA',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
              if (_scanning)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                TextButton(
                  onPressed: _startScan,
                  child: const Text('Rescan'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_discovered.isEmpty)
            GlassCard(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  _scanning
                      ? 'Listening for BLE & Wi-Fi signals...'
                      : 'No hardware found. Tap Manual above to add by IP/MAC.',
                  style: TextStyle(color: muted),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            for (final dev in _discovered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  onTap: () => _selectHardware(dev),
                  padding: const EdgeInsets.all(14),
                  borderRadius: 20,
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: primary.withValues(alpha: 0.14),
                        child: Icon(
                          dev.type == 'wifi'
                              ? Icons.wifi_rounded
                              : Icons.bluetooth_rounded,
                          color: primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    dev.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (dev.isPaired) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: EllyColors.success
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: const Text(
                                      'PAIRED',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        color: EllyColors.success,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            Text(
                              dev.address,
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.add_rounded),
                    ],
                  ),
                ),
              ),
        ] else ...[
          GlassCard(
            padding: const EdgeInsets.all(20),
            borderRadius: 28,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'DEVICE NAME',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    hintText: 'e.g. Living Room TV',
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'NETWORK ADDRESS (IP OR MAC)',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _addrCtrl,
                  decoration: InputDecoration(
                    hintText: '192.168.1.100 or 00:11:22:33:44:55',
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'ROOM',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: _roomId,
                  decoration: InputDecoration(
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  items: rooms
                      .map(
                        (r) => DropdownMenuItem(
                          value: r.id,
                          child: Text(r.name),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _roomId = v);
                  },
                ),
                const SizedBox(height: 14),
                const Text(
                  'DEVICE TYPE',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                DropdownButtonFormField<DeviceType>(
                  initialValue: _type,
                  decoration: InputDecoration(
                    filled: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  items: DeviceType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(deviceTypeLabel(t)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _type = v);
                  },
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submit,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text(
                    'Add Device to Home',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
