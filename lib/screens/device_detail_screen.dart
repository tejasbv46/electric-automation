import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/home_models.dart';
import '../services/bluetooth_service.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';
import '../widgets/device_icons.dart';
import '../widgets/energy_charts.dart';

class DeviceDetailScreen extends StatefulWidget {
  final String deviceId;

  const DeviceDetailScreen({super.key, required this.deviceId});

  @override
  State<DeviceDetailScreen> createState() => _DeviceDetailScreenState();
}

class _DeviceDetailScreenState extends State<DeviceDetailScreen> {
  bool _isLinking = false;
  bool _isScanning = false;
  List<DiscoveredHardware> _scanResults = [];

  List<EnergyPoint> _makeSeries(int base) {
    final rng = Random(widget.deviceId.hashCode);
    return List.generate(
      12,
      (i) => EnergyPoint(
        label: '${i * 2}h',
        value: (base * (0.5 + sin(i / 2) * 0.3 + rng.nextDouble() * 0.2))
            .clamp(0, 5000)
            .toDouble(),
      ),
    );
  }

  Future<void> _scanBluetooth() async {
    setState(() => _isScanning = true);
    final found = await BleService.scanDevices();
    if (!mounted) return;
    setState(() {
      _scanResults = found;
      _isScanning = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final device =
        store.state.devices.where((d) => d.id == widget.deviceId).firstOrNull;
    if (device == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Device not found.'),
            TextButton(
              onPressed: () => context.go('/'),
              child: const Text('Back to dashboard'),
            ),
          ],
        ),
      );
    }

    final room =
        store.state.rooms.where((r) => r.id == device.roomId).firstOrNull;
    final linkedAutomations =
        store.state.automations.where((a) => a.enabled).take(3).toList();
    final canEdit = store.canEdit;
    final primary = Theme.of(context).colorScheme.primary;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        // Header
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 10),
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                color: primary.withValues(alpha: 0.14),
              ),
              child: Icon(deviceIcon(device.type), color: primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    device.name,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    '${deviceTypeLabel(device.type)} · ${room?.name ?? ''}',
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
            if (device.type != DeviceType.sensor)
              Switch(
                value: device.activated,
                onChanged: canEdit
                    ? (_) async {
                        await store.toggleActivation(device.id);
                      }
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 18),

        // Controls Card
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Controls',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
              const SizedBox(height: 14),
              if (device.type != DeviceType.sensor)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Master Switch',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                    ),
                    FilledButton(
                      onPressed: canEdit
                          ? () async {
                              final res = await store.toggleDevice(device.id);
                              if (context.mounted && res.message != null) {
                                showEllyToast(
                                  context,
                                  res.message!,
                                  isError: !res.success,
                                );
                              }
                            }
                          : null,
                      child: Text(device.on ? 'TURN OFF' : 'TURN ON'),
                    ),
                  ],
                ),

              // Light controls
              if (device.type == DeviceType.light) ...[
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Brightness',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    Text('${device.brightness ?? 0}%',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
                Slider(
                  value: (device.brightness ?? 0).toDouble().clamp(0, 100),
                  min: 0,
                  max: 100,
                  onChanged: device.on && canEdit
                      ? (v) => store.updateDevice(
                            device.id,
                            device.copyWith(brightness: v.round()),
                          )
                      : null,
                ),
                const SizedBox(height: 8),
                const Text('Tone', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final tone in [
                      (label: 'Warm', val: 2700, color: Colors.amber),
                      (label: 'Normal', val: 4000, color: Colors.white),
                      (label: 'Cool', val: 6500, color: Colors.lightBlueAccent),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: OutlinedButton(
                            onPressed: device.on && canEdit
                                ? () => store.updateDevice(
                                      device.id,
                                      device.copyWith(
                                        colorTemp: tone.val,
                                        clearColor: true,
                                      ),
                                    )
                                : null,
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: device.colorTemp == tone.val &&
                                        device.color == null
                                    ? primary
                                    : Theme.of(context).dividerColor,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: Column(
                              children: [
                                CircleAvatar(
                                  radius: 10,
                                  backgroundColor: tone.color,
                                ),
                                const SizedBox(height: 6),
                                Text(tone.label),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('RGB Color',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: const [
                    '#ef4444', '#f97316', '#eab308', '#22c55e',
                    '#0ea5e9', '#3b82f6', '#a855f7', '#ec4899',
                  ].map((hex) {
                    final col = Color(
                      int.parse(hex.substring(1), radix: 16) + 0xFF000000,
                    );
                    final selected = device.color == hex;
                    return GestureDetector(
                      onTap: device.on && canEdit
                          ? () => store.updateDevice(
                                device.id,
                                device.copyWith(color: hex),
                              )
                          : null,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: col,
                          border: Border.all(
                            color: selected ? Colors.white : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],

              // TV controls
              if (device.type == DeviceType.tv) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => context.push('/tv-remote'),
                    icon: const Icon(Icons.settings_remote_rounded),
                    label: const Text('Open Smart Remote'),
                  ),
                ),
              ],

              // AC & Fan controls
              if (device.type == DeviceType.ac || device.type == DeviceType.fan) ...[
                if (device.type == DeviceType.ac) ...[
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Temperature',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      Text('${device.temperature ?? 24}°C',
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ],
                  ),
                  Slider(
                    value: (device.temperature ?? 24).toDouble().clamp(16, 30),
                    min: 16,
                    max: 30,
                    divisions: 14,
                    onChanged: device.on && canEdit
                        ? (v) => store.updateDevice(
                              device.id,
                              device.copyWith(temperature: v.round()),
                            )
                        : null,
                  ),
                ],
                const SizedBox(height: 8),
                const Text('Fan Speed',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (int i = 0; i < 4; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: ChoiceChip(
                            label: Text(['Off', 'Low', 'Med', 'High'][i]),
                            selected: (device.fanSpeed ?? 0) == i,
                            onSelected: device.on && canEdit
                                ? (_) => store.updateDevice(
                                      device.id,
                                      device.copyWith(fanSpeed: i),
                                    )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
                if (device.type == DeviceType.ac) ...[
                  const SizedBox(height: 12),
                  const Text('Mode', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Row(
                    children: ['Cool', 'Heat', 'Auto', 'Dry']
                        .map(
                          (m) => Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: ChoiceChip(
                                label: Text(m),
                                selected: device.mode == m,
                                onSelected: device.on && canEdit
                                    ? (_) => store.updateDevice(
                                          device.id,
                                          device.copyWith(mode: m),
                                        )
                                    : null,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],

              // WPT controls
              if (device.type == DeviceType.wpt) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Power output',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    Text('${device.output ?? 0}%',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
                Slider(
                  value: (device.output ?? 0).toDouble().clamp(0, 100),
                  min: 0,
                  max: 100,
                  divisions: 20,
                  onChanged: device.on && canEdit
                      ? (v) => store.updateDevice(
                            device.id,
                            device.copyWith(
                              output: v.round(),
                              watts: (v * 5).round(),
                            ),
                          )
                      : null,
                ),
                Row(
                  children: [
                    Expanded(
                      child: GlassCard(
                        padding: const EdgeInsets.all(14),
                        borderColor: (device.thermal ?? 0) > 55
                            ? EllyColors.danger
                            : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Thermal', style: TextStyle(color: muted, fontSize: 12)),
                            const SizedBox(height: 4),
                            Text(
                              '${device.thermal ?? 0}°C',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: (device.thermal ?? 0) > 55
                                    ? EllyColors.danger
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: GlassCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Connected', style: TextStyle(color: muted, fontSize: 12)),
                            const SizedBox(height: 4),
                            const Text(
                              '2 devices',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              // Sensor info
              if (device.type == DeviceType.sensor)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    'Reporting normally · Connected to automation trigger',
                    style: TextStyle(color: muted),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Energy 24h chart
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Energy, last 24h',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
              const SizedBox(height: 16),
              EnergyAreaChart(
                data: _makeSeries(device.watts == 0 ? 10 : device.watts),
                height: 180,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Bluetooth Setup & Details
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.bluetooth_rounded, color: EllyColors.blue, size: 18),
                  SizedBox(width: 8),
                  Text('Bluetooth Setup',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 12),
              if (device.macAddress != null && device.macAddress!.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Linked MAC:', style: TextStyle(color: muted)),
                        Text(device.macAddress!,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        store.updateDevice(
                          device.id,
                          device.copyWith(clearMacAddress: true),
                        );
                        showEllyToast(context, 'Bluetooth module forgotten.');
                      },
                      icon: const Icon(Icons.link_off_rounded),
                      label: const Text('Reset Module'),
                    ),
                  ],
                )
              else ...[
                if (!_isLinking)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        setState(() => _isLinking = true);
                        _scanBluetooth();
                      },
                      icon: const Icon(Icons.link_rounded),
                      label: const Text('Link Bluetooth Device'),
                    ),
                  )
                else ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Select discovered device',
                          style: TextStyle(fontWeight: FontWeight.w600)),
                      TextButton(
                        onPressed: _isScanning ? null : _scanBluetooth,
                        child: Text(_isScanning ? 'Scanning...' : 'Refresh'),
                      ),
                    ],
                  ),
                  for (final bt in _scanResults)
                    ListTile(
                      dense: true,
                      title: Text(bt.name),
                      subtitle: Text(bt.address),
                      onTap: () {
                        store.updateDevice(
                          device.id,
                          device.copyWith(macAddress: bt.address),
                        );
                        setState(() => _isLinking = false);
                        showEllyToast(
                          context,
                          'Linked ${bt.name} (${bt.address})!',
                        );
                      },
                    ),
                  TextButton(
                    onPressed: () => setState(() => _isLinking = false),
                    child: const Text('Cancel'),
                  ),
                ],
              ],
              const Divider(height: 28),
              _DetailRow('Device ID', device.id),
              _DetailRow('Room', room?.name ?? '-'),
              _DetailRow(
                'Connection',
                device.online ? 'Online' : 'Offline',
                valueColor: device.online ? EllyColors.success : EllyColors.danger,
              ),
              _DetailRow('Live draw', '${device.on ? device.watts : 0} W'),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Linked Automations
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Linked Automations',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
              const SizedBox(height: 12),
              if (linkedAutomations.isEmpty)
                Text('None enabled.', style: TextStyle(color: muted))
              else
                for (final a in linkedAutomations)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(a.name,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        Chip(label: Text(a.type.name)),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: EllyColors.danger,
            side: const BorderSide(color: EllyColors.danger),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Delete Device?'),
                content: Text('Delete ${device.name}? This cannot be undone.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: EllyColors.danger,
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Delete'),
                  ),
                ],
              ),
            );
            if (ok == true && context.mounted) {
              store.removeDevice(device.id);
              showEllyToast(context, '${device.name} deleted.');
              context.go('/');
            }
          },
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('Delete Device Completely'),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _DetailRow(this.label, this.value, {this.valueColor});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(color: muted)),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.w700, color: valueColor),
          ),
        ],
      ),
    );
  }
}
