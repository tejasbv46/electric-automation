import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/elly_theme.dart';

class RemotesScreen extends StatelessWidget {
  const RemotesScreen({super.key});

  @override
  Widget build(BuildContext context) {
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
                  'Remotes',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Universal control for your smart appliances',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 18),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 14,
          mainAxisSpacing: 14,
          childAspectRatio: 1.15,
          children: [
            _RemoteTile(
              icon: Icons.tv_rounded,
              label: 'TV',
              color: EllyColors.blue,
              onTap: () => context.push('/tv-remote'),
            ),
            _RemoteTile(
              icon: Icons.kitchen_rounded,
              label: 'Fridge',
              color: EllyColors.teal,
              onTap: () => context.push('/fridge-remote'),
            ),
            _RemoteTile(
              icon: Icons.volume_up_rounded,
              label: 'Audio',
              color: EllyColors.orange,
              onTap: () => context.push('/audio-remote'),
            ),
            _RemoteTile(
              icon: Icons.sports_esports_rounded,
              label: 'Console',
              color: EllyColors.purple,
              onTap: () => context.push('/console-remote'),
            ),
            _RemoteTile(
              icon: Icons.add_rounded,
              label: 'Add',
              color: muted,
              onTap: () => showEllyToast(context, 'Add Remote feature coming soon!'),
            ),
          ],
        ),
      ],
    );
  }
}

class _RemoteTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _RemoteTile({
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
      borderRadius: 28,
      padding: const EdgeInsets.all(18),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: color,
            child: Icon(icon, color: Colors.white, size: 24),
          ),
          const SizedBox(height: 12),
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
        ],
      ),
    );
  }
}
