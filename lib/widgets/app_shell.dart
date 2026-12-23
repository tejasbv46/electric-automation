import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../state/home_store.dart';
import '../state/theme_store.dart';
import '../theme/elly_theme.dart';
import 'elly_logos.dart';
import 'elly_portal_sheet.dart';

class AppShell extends StatelessWidget {
  final Widget child;
  final String location;

  const AppShell({
    super.key,
    required this.child,
    required this.location,
  });

  static const _tabs = [
    (path: '/', label: 'Home', icon: Icons.dashboard_outlined, activeIcon: Icons.dashboard_rounded),
    (path: '/automations', label: 'Flows', icon: Icons.account_tree_outlined, activeIcon: Icons.account_tree_rounded),
    (path: '/energy', label: 'Energy', icon: Icons.speed_outlined, activeIcon: Icons.speed_rounded),
    (path: '/camera', label: 'Vision', icon: Icons.videocam_outlined, activeIcon: Icons.videocam_rounded),
    (path: '/public-cameras', label: 'Public Cameras', icon: Icons.public_outlined, activeIcon: Icons.public_rounded),
    (path: '/radar', label: 'Radar', icon: Icons.radar_outlined, activeIcon: Icons.radar),
    (path: '/settings', label: 'Settings', icon: Icons.settings_outlined, activeIcon: Icons.settings_rounded),
  ];

  int _selectedIndex() {
    if (location == '/') return 0;
    for (int i = 1; i < _tabs.length; i++) {
      if (location.startsWith(_tabs[i].path)) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final themeStore = context.watch<ThemeStore>();
    final alerts = context.select<HomeStore, List<String>>((s) => s.alerts);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);
    final currentIdx = _selectedIndex();

    return Scaffold(
      body: Stack(
        children: [
          // Ambient purple glow orbs
          Positioned(
            top: -80,
            left: -80,
            child: _GlowOrb(
              size: 260,
              color: EllyColors.purple.withValues(alpha: isDark ? 0.20 : 0.10),
            ),
          ),
          Positioned(
            top: 180,
            right: -60,
            child: _GlowOrb(
              size: 220,
              color: EllyColors.violet.withValues(alpha: isDark ? 0.16 : 0.08),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                // Sticky Header
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(context).dividerColor.withValues(alpha: 0.45),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => showEllyPortal(context),
                        child: const ElectraLogo(size: 38),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ElectraWireless',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                height: 1.1,
                              ),
                            ),
                            Text(
                              'Welcome, Adil',
                              style: TextStyle(fontSize: 11, color: muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: themeStore.toggle,
                        tooltip: 'Toggle theme',
                        icon: Icon(
                          themeStore.isDark
                              ? Icons.wb_sunny_outlined
                              : Icons.nightlight_round_outlined,
                          size: 20,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Alerts',
                        onSelected: (_) {},
                        icon: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(Icons.notifications_none_rounded, size: 22),
                            if (alerts.isNotEmpty)
                              Positioned(
                                right: 0,
                                top: 0,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: EllyColors.danger,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        itemBuilder: (_) => alerts.isEmpty
                            ? [
                                const PopupMenuItem(
                                  enabled: false,
                                  child: Text('All systems nominal'),
                                ),
                              ]
                            : alerts
                                .map(
                                  (a) => PopupMenuItem(
                                    value: a,
                                    child: Row(
                                      children: [
                                        const Icon(
                                          Icons.warning_amber_rounded,
                                          color: EllyColors.danger,
                                          size: 18,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(child: Text(a)),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                      ),
                      IconButton(
                        onPressed: () => context.go('/settings'),
                        tooltip: 'Settings',
                        icon: const Icon(Icons.settings_outlined, size: 21),
                      ),
                    ],
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBarTheme(
        data: NavigationBarThemeData(
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return TextStyle(
              fontSize: 10.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              overflow: TextOverflow.ellipsis,
            );
          }),
        ),
        child: NavigationBar(
          selectedIndex: currentIdx,
          height: 72,
          backgroundColor: isDark
              ? Colors.black.withValues(alpha: 0.92)
              : Colors.white.withValues(alpha: 0.95),
          indicatorColor:
              Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
          onDestinationSelected: (idx) => context.go(_tabs[idx].path),
          destinations: [
            for (final t in _tabs)
              NavigationDestination(
                icon: Icon(t.icon, size: 21),
                selectedIcon: Icon(
                  t.activeIcon,
                  size: 21,
                  color: Theme.of(context).colorScheme.primary,
                ),
                label: t.label,
              ),
          ],
        ),
      ),
    );
  }
}

class _GlowOrb extends StatelessWidget {
  final double size;
  final Color color;

  const _GlowOrb({required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
