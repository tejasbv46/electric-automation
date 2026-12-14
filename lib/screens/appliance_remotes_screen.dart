import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/elly_theme.dart';

class FridgeRemoteScreen extends StatefulWidget {
  const FridgeRemoteScreen({super.key});

  @override
  State<FridgeRemoteScreen> createState() => _FridgeRemoteScreenState();
}

class _FridgeRemoteScreenState extends State<FridgeRemoteScreen> {
  double _fridgeTemp = 3;
  double _freezerTemp = -18;
  String _iceMaker = 'Cubed';
  String _mode = 'Normal';

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Smart Fridge',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Temperature, Ice Maker, Settings',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Fridge', style: TextStyle(fontWeight: FontWeight.w700)),
                  Text('${_fridgeTemp.round()}°C',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          color: EllyColors.teal)),
                ],
              ),
              Slider(
                value: _fridgeTemp,
                min: 1,
                max: 7,
                divisions: 6,
                onChanged: (v) => setState(() => _fridgeTemp = v),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Freezer',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  Text('${_freezerTemp.round()}°C',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          color: EllyColors.blue)),
                ],
              ),
              Slider(
                value: _freezerTemp,
                min: -24,
                max: -14,
                divisions: 10,
                onChanged: (v) => setState(() => _freezerTemp = v),
              ),
              const SizedBox(height: 16),
              const Text('Ice Maker',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Cubed', label: Text('Cubed')),
                  ButtonSegment(value: 'Crushed', label: Text('Crushed')),
                  ButtonSegment(value: 'Off', label: Text('Off')),
                ],
                selected: {_iceMaker},
                onSelectionChanged: (s) => setState(() => _iceMaker = s.first),
              ),
              const SizedBox(height: 18),
              const Text('Mode', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Quick Cool')),
                      selected: _mode == 'Quick Cool',
                      onSelected: (_) {
                        setState(() => _mode = 'Quick Cool');
                        showEllyToast(context, 'Quick Cool activated');
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Energy Saver')),
                      selected: _mode == 'Energy Saver',
                      onSelected: (_) {
                        setState(() => _mode = 'Energy Saver');
                        showEllyToast(context, 'Energy Saver activated');
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AudioRemoteScreen extends StatefulWidget {
  const AudioRemoteScreen({super.key});

  @override
  State<AudioRemoteScreen> createState() => _AudioRemoteScreenState();
}

class _AudioRemoteScreenState extends State<AudioRemoteScreen> {
  bool _playing = true;
  double _volume = 65;
  String _source = 'Wi-Fi';
  double _bass = 5;
  double _treble = 5;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Home Audio System',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Sonos Surround · ${_playing ? 'Playing' : 'Paused'}',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'Wi-Fi', label: Text('Wi-Fi')),
                  ButtonSegment(value: 'Bluetooth', label: Text('Bluetooth')),
                  ButtonSegment(value: 'TV Audio', label: Text('TV Audio')),
                ],
                selected: {_source},
                onSelectionChanged: (s) {
                  setState(() => _source = s.first);
                  showEllyToast(context, 'Source switched to $_source');
                },
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    iconSize: 32,
                    onPressed: () => showEllyToast(context, 'Skip Back'),
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  const SizedBox(width: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      minimumSize: const Size(74, 74),
                      backgroundColor: EllyColors.orange,
                    ),
                    onPressed: () => setState(() => _playing = !_playing),
                    child: Icon(
                      _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      size: 36,
                    ),
                  ),
                  const SizedBox(width: 16),
                  IconButton(
                    iconSize: 32,
                    onPressed: () => showEllyToast(context, 'Skip Forward'),
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Icon(Icons.volume_up_rounded, size: 18),
                  Text('${_volume.round()}%',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ],
              ),
              Slider(
                value: _volume,
                min: 0,
                max: 100,
                onChanged: (v) => setState(() => _volume = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Text('Bass: ${_bass.round()}'),
                        Slider(
                          value: _bass,
                          min: -10,
                          max: 10,
                          divisions: 20,
                          onChanged: (v) => setState(() => _bass = v),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text('Treble: ${_treble.round()}'),
                        Slider(
                          value: _treble,
                          min: -10,
                          max: 10,
                          divisions: 20,
                          onChanged: (v) => setState(() => _treble = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class ConsoleRemoteScreen extends StatefulWidget {
  const ConsoleRemoteScreen({super.key});

  @override
  State<ConsoleRemoteScreen> createState() => _ConsoleRemoteScreenState();
}

class _ConsoleRemoteScreenState extends State<ConsoleRemoteScreen> {
  String _state = 'Standby';

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Game Console',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(
                  'PlayStation 5 · $_state',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        GlassCard(
          padding: const EdgeInsets.all(20),
          borderRadius: 28,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  for (final item in [
                    (label: 'Wake', state: 'Active', msg: 'Waking Console...'),
                    (label: 'Rest', state: 'Standby', msg: 'Console set to Rest Mode'),
                    (label: 'Off', state: 'Off', msg: 'Console Powered Off'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: ChoiceChip(
                          label: Center(child: Text(item.label)),
                          selected: _state == item.state,
                          onSelected: (_) {
                            setState(() => _state = item.state);
                            showEllyToast(context, item.msg);
                          },
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              GlassCard(
                padding: const EdgeInsets.all(14),
                borderRadius: 18,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.battery_charging_full_rounded,
                            color: EllyColors.success),
                        SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Controller 1',
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            Text('65% · Charging', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ],
                    ),
                    IconButton.filledTonal(
                      onPressed: () => showEllyToast(context, 'Disc Ejected'),
                      icon: const Icon(Icons.eject_rounded),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const Text('Recent Games',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final g in ['RPG', 'RACING', 'MEDIA'])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: GlassCard(
                          onTap: () => showEllyToast(context, 'Launching $g'),
                          borderRadius: 18,
                          padding: const EdgeInsets.symmetric(vertical: 26),
                          child: Center(
                            child: Text(
                              g,
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
