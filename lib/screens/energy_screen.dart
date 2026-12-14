import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';
import '../widgets/energy_charts.dart';

class EnergyScreen extends StatefulWidget {
  const EnergyScreen({super.key});

  @override
  State<EnergyScreen> createState() => _EnergyScreenState();
}

class _EnergyScreenState extends State<EnergyScreen> {
  String _range = 'daily';
  final Set<String> _appliedIds = {};

  late final Map<String, List<EnergyPoint>> _ranges = {
    'daily': List.generate(
      24,
      (i) => EnergyPoint(
        label: '$i',
        value: (400 + sin(i / 3) * 350 + (i % 5) * 40).roundToDouble(),
      ),
    ),
    'weekly': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
        .asMap()
        .entries
        .map((e) => EnergyPoint(label: e.value, value: 9 + (e.key % 4) * 2.0))
        .toList(),
    'monthly': List.generate(
      4,
      (i) => EnergyPoint(label: 'W${i + 1}', value: 55 + i * 8.0),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final ranking = store.state.devices
        .where((d) => d.on)
        .toList()
      ..sort((a, b) => b.watts.compareTo(a.watts));
    final topConsumers = ranking
        .take(6)
        .map((d) => EnergyPoint(label: d.name, value: d.watts.toDouble()))
        .toList();

    final optimizations = [
      (
        id: 'workstation',
        text: 'Shift Workstation Plug load away from the 2 to 4 PM peak',
        apply: () {
          final d = store.state.devices
              .where((x) => x.name.toLowerCase().contains('workstation'))
              .firstOrNull;
          if (d != null) store.updateDevice(d.id, d.copyWith(on: false));
        },
      ),
      (
        id: 'living-ac',
        text: 'Raise Living AC setpoint by 1°C to save ~110 W',
        apply: () {
          final d = store.state.devices
              .where((x) => x.name.toLowerCase().contains('living ac'))
              .firstOrNull;
          if (d != null) {
            store.updateDevice(
              d.id,
              d.copyWith(temperature: (d.temperature ?? 24) + 1),
            );
          }
        },
      ),
      (
        id: 'coffee',
        text: 'Schedule Coffee Maker outside peak tariff hours',
        apply: () {
          final d = store.state.devices
              .where((x) => x.name.toLowerCase().contains('coffee'))
              .firstOrNull;
          if (d != null) store.updateDevice(d.id, d.copyWith(on: false));
        },
      ),
    ].where((o) => !_appliedIds.contains(o.id)).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        const Text(
          'Energy',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.4,
          children: [
            _StatCard(
              icon: Icons.memory_rounded,
              label: 'Devices connected',
              value: '${store.state.devices.length}',
              color: EllyColors.purple,
            ),
            _StatCard(
              icon: Icons.sensors_rounded,
              label: 'Active now',
              value: '${store.activeCount}',
              color: EllyColors.success,
            ),
            _StatCard(
              icon: Icons.bolt_rounded,
              label: 'Live consumption',
              value: '${(store.totalWatts / 1000).toStringAsFixed(2)} kW',
              color: EllyColors.violet,
            ),
            _StatCard(
              icon: Icons.warning_amber_rounded,
              label: 'Alerts',
              value: '${store.alerts.length}',
              color: EllyColors.orange,
            ),
          ],
        ),
        const SizedBox(height: 16),
        GlassCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Consumption',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'daily', label: Text('Day')),
                      ButtonSegment(value: 'weekly', label: Text('Week')),
                      ButtonSegment(value: 'monthly', label: Text('Mo')),
                    ],
                    selected: {_range},
                    onSelectionChanged: (s) => setState(() => _range = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              EnergyAreaChart(data: _ranges[_range]!, height: 210),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          borderColor: EllyColors.orange.withValues(alpha: 0.4),
          padding: const EdgeInsets.all(14),
          child: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: EllyColors.orange),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Abnormal spike detected around 2–4 PM, 38% above your daily average.',
                  style: TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.trending_up_rounded, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Top consumers',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              EnergyBarChart(data: topConsumers, height: 200),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          borderColor: EllyColors.fuchsia.withValues(alpha: 0.35),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Suggested optimizations',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const SizedBox(height: 10),
              if (optimizations.isEmpty)
                const Text('All optimizations applied. Nice work.')
              else
                for (final o in optimizations)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: EllyColors.fuchsia.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              o.text,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: () {
                              o.apply();
                              setState(() => _appliedIds.add(o.id));
                              showEllyToast(context, 'Optimization applied');
                            },
                            icon: const Icon(Icons.check_rounded, size: 16),
                            label: const Text('Apply'),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);
    return GlassCard(
      borderColor: color.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, color: color, size: 22),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
