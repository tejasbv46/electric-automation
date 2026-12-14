import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/elly_theme.dart';

class DevicesHubScreen extends StatelessWidget {
  const DevicesHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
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
            const Text(
              'Devices & Rooms',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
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
          childAspectRatio: 1.15,
          children: [
            _HubCard(
              icon: Icons.memory_rounded,
              label: 'All Devices',
              color: EllyColors.blue,
              onTap: () => context.push('/all-devices'),
            ),
            _HubCard(
              icon: Icons.door_front_door_outlined,
              label: 'Rooms',
              color: EllyColors.purple,
              onTap: () => context.push('/rooms'),
            ),
            _HubCard(
              icon: Icons.add_circle_outline_rounded,
              label: 'Add Device',
              color: EllyColors.success,
              onTap: () => context.push('/add-device'),
            ),
            _HubCard(
              icon: Icons.create_new_folder_outlined,
              label: 'Add Room',
              color: EllyColors.orange,
              onTap: () => context.push('/add-room'),
            ),
            _HubCard(
              icon: Icons.settings_remote_rounded,
              label: 'Remotes',
              color: EllyColors.teal,
              onTap: () => context.push('/remotes'),
            ),
            _HubCard(
              icon: Icons.history_rounded,
              label: 'Activity Log',
              color: EllyColors.fuchsia,
              onTap: () => context.push('/activity'),
            ),
            _HubCard(
              icon: Icons.flash_on_rounded,
              label: 'Quick Actions',
              color: EllyColors.violet,
              onTap: () => context.push('/actions'),
            ),
            _HubCard(
              icon: Icons.map_outlined,
              label: 'Property Map',
              color: EllyColors.warning,
              onTap: () => context.push('/map'),
            ),
          ],
        ),
      ],
    );
  }
}

class _HubCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _HubCard({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      onTap: onTap,
      borderColor: color.withValues(alpha: 0.35),
      glowColor: color,
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.14),
              border: Border.all(color: color.withValues(alpha: 0.3)),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
