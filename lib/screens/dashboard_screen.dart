import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../services/ai_chat_service.dart';
import '../services/voice_service.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';
import '../widgets/elly_portal_sheet.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with SingleTickerProviderStateMixin {
  final _voice = VoiceService();
  late Timer _clockTimer;
  late AnimationController _orbCtrl;

  DateTime _now = DateTime.now();
  bool _isListening = false;
  bool _isThinking = false;
  bool _isSpeaking = false;
  String _transcript = 'Tap the core to speak (long-press for chat)';

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _orbCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _clockTimer.cancel();
    _orbCtrl.dispose();
    _voice.stopListening();
    _voice.stopSpeaking();
    super.dispose();
  }

  Future<void> _handleOrbTap() async {
    if (_isListening) {
      await _voice.stopListening();
      setState(() => _isListening = false);
      return;
    }

    await _voice.stopSpeaking();
    setState(() {
      _isSpeaking = false;
      _isListening = true;
      _transcript = 'Listening...';
    });

    await _voice.startListening(
      onResult: (words, isFinal) async {
        if (!mounted) return;
        setState(() => _transcript = '"$words"');
        if (isFinal && words.trim().isNotEmpty) {
          await _processVoice(words.trim());
        }
      },
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _isListening = false);
        }
      },
    );
  }

  Future<void> _processVoice(String text) async {
    setState(() {
      _isListening = false;
      _isThinking = true;
    });
    final store = context.read<HomeStore>();
    final res = await AiChatService.sendMessage(
      prompt: text,
      history: [
        {'role': 'user', 'content': text},
      ],
      state: store.state,
      runVoiceCommand: store.runVoiceCommand,
    );
    if (!mounted) return;
    setState(() {
      _isThinking = false;
      _isSpeaking = true;
      _transcript = res.reply;
    });
    await _voice.speak(res.reply, emotion: res.emotion);
    Future.delayed(Duration(milliseconds: (res.reply.length * 60).clamp(1200, 5000)), () {
      if (mounted) setState(() => _isSpeaking = false);
    });
  }

  String _formattedTime() {
    final h = _now.hour % 12 == 0 ? 12 : _now.hour % 12;
    final m = _now.minute.toString().padLeft(2, '0');
    final suffix = _now.hour >= 12 ? 'PM' : 'AM';
    return '$h:$m $suffix';
  }

  String _formattedDate() {
    const days = [
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
    ];
    const months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    return '${days[_now.weekday - 1]}, ${months[_now.month - 1]} ${_now.day}';
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final onDevices = store.activeCount;
    final totalDevices = store.state.devices.length;
    final primary = Theme.of(context).colorScheme.primary;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        // Status Cards Row
        Row(
          children: [
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(18),
                borderRadius: 28,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'SYSTEM TIME',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.8,
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _formattedTime(),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _formattedDate(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GlassCard(
                padding: const EdgeInsets.all(18),
                borderRadius: 28,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'GRID LOAD',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.8,
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          (store.totalWatts / 1000).toStringAsFixed(2),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text('kW', style: TextStyle(fontSize: 14, color: muted)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$onDevices of $totalDevices on',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Status Pill Row
        Row(
          children: [
            _StatusPill(
              dotColor: EllyColors.success,
              label: 'Online',
              textColor: EllyColors.success,
            ),
            const SizedBox(width: 8),
            _StatusPill(
              icon: Icons.wifi_rounded,
              label: '$onDevices Active',
              textColor: primary,
            ),
            const SizedBox(width: 8),
            _StatusPill(
              icon: Icons.sensors_rounded,
              label: '60+ Protocols',
              textColor: muted,
            ),
          ],
        ),
        const SizedBox(height: 20),

        // ELLY AI Core Orb
        Column(
          children: [
            GestureDetector(
              onTap: _handleOrbTap,
              onLongPress: () => showEllyPortal(context),
              child: AnimatedBuilder(
                animation: _orbCtrl,
                builder: (context, _) {
                  final pulse = _orbCtrl.value;
                  final scale = _isListening
                      ? 0.94 + pulse * 0.06
                      : _isSpeaking
                          ? 1.05 + pulse * 0.08
                          : 1.0 + pulse * 0.04;
                  return Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 152,
                      height: 152,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: primary.withValues(
                              alpha: _isListening || _isSpeaking ? 0.65 : 0.38,
                            ),
                            blurRadius: _isListening ? 44 : 28,
                            spreadRadius: _isListening ? 6 : 2,
                          ),
                        ],
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            primary,
                            EllyColors.violet,
                            EllyColors.fuchsia.withValues(alpha: 0.85),
                          ],
                        ),
                      ),
                      child: Center(
                        child: _isListening
                            ? const Icon(Icons.mic, color: Colors.white, size: 42)
                            : _isThinking
                                ? const CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 3,
                                  )
                                : Container(
                                    width: 68,
                                    height: 68,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.white.withValues(alpha: 0.2),
                                      border: Border.all(
                                        color: Colors.white.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    child: Center(
                                      child: Container(
                                        width: 32,
                                        height: 32,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white.withValues(alpha: 0.82),
                                        ),
                                      ),
                                    ),
                                  ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            Text(
              _transcript,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: _isListening || _isSpeaking ? primary : muted,
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => showEllyPortal(context),
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
              label: const Text('Open ELLY AI Portal'),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Subroutines Divider
        Row(
          children: [
            Expanded(child: Divider(color: primary.withValues(alpha: 0.25))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                'SUBROUTINES',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 2.2,
                  fontWeight: FontWeight.w700,
                  color: primary,
                ),
              ),
            ),
            Expanded(child: Divider(color: primary.withValues(alpha: 0.25))),
          ],
        ),
        const SizedBox(height: 12),

        // Subroutines Grid
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.45,
          children: [
            _SubroutineTile(
              icon: Icons.power_settings_new_rounded,
              label: 'All Off',
              sublabel: 'Power Down',
              color: primary,
              enabled: store.canEdit,
              onTap: () {
                store.allOff();
                showEllyToast(context, 'Powering down all devices.');
              },
            ),
            _SubroutineTile(
              icon: Icons.nightlight_round,
              label: 'Night Mode',
              sublabel: 'Sleep Routine',
              color: EllyColors.violet,
              enabled: store.canEdit,
              onTap: () {
                store.nightMode();
                showEllyToast(context, 'Night mode activated.');
              },
            ),
            _SubroutineTile(
              icon: Icons.shield_outlined,
              label: 'Away Mode',
              sublabel: 'Security On',
              color: EllyColors.success,
              enabled: store.canEdit,
              onTap: () {
                store.awayMode();
                showEllyToast(context, 'Away mode armed.');
              },
            ),
            _SubroutineTile(
              icon: Icons.bolt_rounded,
              label: 'Party Mode',
              sublabel: 'Ambience',
              color: EllyColors.fuchsia,
              enabled: store.canEdit,
              onTap: () => showEllyToast(context, 'Party mode initiated!'),
            ),
            _SubroutineTile(
              icon: Icons.memory_rounded,
              label: 'Device Matrix',
              sublabel: '$totalDevices devices',
              color: EllyColors.blue,
              onTap: () => context.push('/devices'),
            ),
            _SubroutineTile(
              icon: Icons.map_outlined,
              label: 'Spatial Layout',
              sublabel: 'Floor plan view',
              color: EllyColors.orange,
              onTap: () => context.push('/map'),
            ),
            _SubroutineTile(
              icon: Icons.settings_remote_rounded,
              label: 'Remotes',
              sublabel: 'TV, Fridge & Audio',
              color: EllyColors.teal,
              onTap: () => context.push('/remotes'),
            ),
            _SubroutineTile(
              icon: Icons.warning_amber_rounded,
              label: 'Lockdown',
              sublabel: 'Override systems',
              color: EllyColors.danger,
              enabled: store.canEdit,
              onTap: () => _confirmEmergency(context, store),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Protocol Badge Strip
        GlassCard(
          padding: const EdgeInsets.all(16),
          borderRadius: 24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'UNIVERSAL BRIDGE · 60+ PROTOCOLS ACTIVE',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.6,
                  fontWeight: FontWeight.w700,
                  color: primary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: const [
                  'Tuya', 'Shelly', 'Hue', 'ESPHome', 'Z-Wave', 'Zigbee',
                  'Sonos', 'Roku', 'LG TV', 'Samsung', 'IKEA', 'Nest',
                  'Ring', 'WLED', 'Kodi', '+45 more',
                ]
                    .map(
                      (p) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(99),
                          color: primary.withValues(alpha: 0.08),
                          border: Border.all(
                            color: primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Text(
                          p,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: primary,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _confirmEmergency(BuildContext context, HomeStore store) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: EllyColors.danger),
            SizedBox(width: 8),
            Text('OVERRIDE PROTOCOL'),
          ],
        ),
        content: const Text(
          'Execute immediate shutdown of all non-critical power systems? The refrigerator stays powered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Abort'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: EllyColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Execute Lockdown'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      store.emergencyShutdown();
      showEllyToast(context, 'EMERGENCY LOCKDOWN INITIATED', isError: true);
    }
  }
}

class _StatusPill extends StatelessWidget {
  final Color? dotColor;
  final IconData? icon;
  final String label;
  final Color textColor;

  const _StatusPill({
    this.dotColor,
    this.icon,
    required this.label,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        borderRadius: 16,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (dotColor != null)
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              )
            else if (icon != null)
              Icon(icon, size: 13, color: textColor),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SubroutineTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sublabel;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  const _SubroutineTile({
    required this.icon,
    required this.label,
    required this.sublabel,
    required this.color,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: GlassCard(
        onTap: enabled ? onTap : null,
        borderColor: color.withValues(alpha: 0.35),
        glowColor: color,
        borderRadius: 24,
        padding: const EdgeInsets.all(14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 8),
            Text(
              label.toUpperCase(),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 0.6,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              sublabel,
              style: TextStyle(fontSize: 10, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
