import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/home_models.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';

class ActivityScreen extends StatelessWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final logs = context.watch<HomeStore>().state.logs;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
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
                  'Activity Log',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Recent events and system actions',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        GlassCard(
          padding: const EdgeInsets.all(18),
          borderRadius: 28,
          child: logs.isEmpty
              ? Text('No recent activity.', style: TextStyle(color: muted))
              : Column(
                  children: [
                    for (final l in logs)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.time,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: muted,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                l.text,
                                style: TextStyle(
                                  fontWeight: l.source == LogSource.voice
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: l.source == LogSource.voice
                                      ? EllyColors.purple
                                      : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

class QuickActionsScreen extends StatelessWidget {
  const QuickActionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final canEdit = store.canEdit;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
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
                  'Quick Actions',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Trigger whole-home scenes instantly.',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.25,
          children: [
            _SceneCard(
              icon: Icons.power_settings_new_rounded,
              label: 'All Off',
              enabled: canEdit,
              onTap: () {
                store.allOff();
                showEllyToast(context, 'All non-critical devices off');
              },
            ),
            _SceneCard(
              icon: Icons.nightlight_round,
              label: 'Night Mode',
              enabled: canEdit,
              onTap: () {
                store.nightMode();
                showEllyToast(context, 'Night Mode on');
              },
            ),
            _SceneCard(
              icon: Icons.shield_outlined,
              label: 'Away Mode',
              enabled: canEdit,
              onTap: () {
                store.awayMode();
                showEllyToast(context, 'Away Mode armed');
              },
            ),
            _SceneCard(
              icon: Icons.eco_outlined,
              label: 'Energy Saver',
              enabled: canEdit,
              onTap: () {
                store.energySaver();
                showEllyToast(context, 'Energy Saver applied');
              },
            ),
          ],
        ),
        const SizedBox(height: 16),
        GlassCard(
          onTap: canEdit
              ? () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Emergency Shutdown?'),
                      content: const Text(
                        'This immediately cuts power to all non-critical devices (the refrigerator stays on). Continue?',
                      ),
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
                          child: const Text('Shut down now'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true && context.mounted) {
                    store.emergencyShutdown();
                    showEllyToast(context, 'Emergency shutdown executed',
                        isError: true);
                  }
                }
              : null,
          borderColor: EllyColors.danger.withValues(alpha: 0.4),
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: const Column(
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: EllyColors.danger, size: 30),
              SizedBox(height: 8),
              Text(
                'Emergency Shutdown',
                style: TextStyle(
                  color: EllyColors.danger,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SceneCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _SceneCard({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: GlassCard(
        onTap: enabled ? onTap : null,
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 28),
            const SizedBox(height: 10),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
