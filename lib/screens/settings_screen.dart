import 'dart:math';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/home_models.dart';
import '../services/ai_chat_service.dart';
import '../services/tv/tv_manager.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final s = store.state;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        const Text(
          'Settings',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          childAspectRatio: 1.35,
          children: [
            _SettingsTile(
              icon: Icons.people_outline_rounded,
              label: 'Users & Access',
              color: EllyColors.purple,
              onTap: () => context.push('/settings-users'),
            ),
            _SettingsTile(
              icon: Icons.wifi_rounded,
              label: 'Network & Fallback',
              color: EllyColors.blue,
              onTap: () => context.push('/settings-network'),
            ),
            _SettingsTile(
              icon: Icons.dns_outlined,
              label: 'Gateways',
              color: EllyColors.orange,
              onTap: () => context.push('/settings-gateways'),
            ),
            _SettingsTile(
              icon: Icons.shield_outlined,
              label: 'Safety',
              color: EllyColors.success,
              onTap: () => context.push('/settings-safety'),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // App Mode & AI Endpoint Card
        GlassCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Runtime Mode',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  SegmentedButton<AppMode>(
                    segments: const [
                      ButtonSegment(value: AppMode.live, label: Text('Live')),
                      ButtonSegment(value: AppMode.demo, label: Text('Demo')),
                    ],
                    selected: {s.appMode},
                    onSelectionChanged: (sel) {
                      store.switchMode(sel.first);
                      showEllyToast(
                        context,
                        'Switched to ${sel.first.name.toUpperCase()} mode',
                      );
                    },
                  ),
                ],
              ),
              const Divider(height: 24),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.auto_awesome_rounded),
                title: const Text('Remote AI Endpoint'),
                subtitle: Text(
                  'Configure optional cloud/local AI API URL',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openAiConfigDialog(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        Text(
          'ACTIVE USERS',
          style: TextStyle(
            fontSize: 10,
            letterSpacing: 2.0,
            fontWeight: FontWeight.w700,
            color: EllyColors.purple,
          ),
        ),
        const SizedBox(height: 8),
        GlassCard(
          borderColor: EllyColors.fuchsia.withValues(alpha: 0.3),
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              for (final m in s.members.take(2))
                ListTile(
                  leading: CircleAvatar(
                    child: Text(
                      m.name
                          .split(' ')
                          .map((p) => p.isNotEmpty ? p[0] : '')
                          .take(2)
                          .join()
                          .toUpperCase(),
                    ),
                  ),
                  title: Text(m.name,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(m.note ?? ''),
                  trailing: Chip(
                    label: Text(
                      m.name.contains('Sarah') ? 'Owner' : m.role.name,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  onTap: () => context.push('/settings-users'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: EllyColors.danger,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          onPressed: s.role == Role.guest
              ? null
              : () {
                  store.emergencyShutdown();
                  showEllyToast(context, 'Emergency power cut executed',
                      isError: true);
                },
          icon: const Icon(Icons.warning_amber_rounded),
          label: const Text(
            'Emergency Power Cut',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Future<void> _openAiConfigDialog(BuildContext context) async {
    final currentUrl = await AiChatService.getApiUrl();
    if (!context.mounted) return;
    final urlCtrl = TextEditingController(text: currentUrl);
    final keyCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ELLY Remote AI Config'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'API URL',
                hintText: 'http://192.168.1.10:3000/api/chat',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: keyCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'API Key (optional)',
                hintText: 'Bearer token for OpenAI-compatible APIs',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await AiChatService.setConfig(
                apiUrl: urlCtrl.text,
                apiKey: keyCtrl.text.isEmpty ? null : keyCtrl.text,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              if (context.mounted) {
                showEllyToast(context, 'AI endpoint saved');
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _SettingsTile({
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
      padding: const EdgeInsets.all(14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(icon, color: color),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class SettingsUsersScreen extends StatelessWidget {
  const SettingsUsersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final s = store.state;
    final isOwner = s.role == Role.owner;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    const roles = [
      (
        id: Role.owner,
        label: 'Owner',
        icon: Icons.workspace_premium_rounded,
        perms: ['Full control', 'Add / remove devices', 'Create automations'],
      ),
      (
        id: Role.family,
        label: 'Family Member',
        icon: Icons.people_rounded,
        perms: ['Control devices', 'Limited automation editing'],
      ),
      (
        id: Role.guest,
        label: 'Guest',
        icon: Icons.person_outline_rounded,
        perms: ['Restricted device control', 'No automation editing'],
      ),
    ];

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
            const Text(
              'Users & Access',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final r in roles) ...[
          GlassCard(
            borderColor: s.role == r.id ? EllyColors.purple : null,
            glowColor: s.role == r.id ? EllyColors.purple : null,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(r.icon, color: EllyColors.purple),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        r.label,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (s.role == r.id)
                      const Chip(label: Text('ACTIVE')),
                  ],
                ),
                const SizedBox(height: 8),
                for (final p in r.perms)
                  Text('• $p', style: TextStyle(fontSize: 12, color: muted)),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: s.role == r.id
                      ? null
                      : () {
                          store.setRole(r.id);
                          showEllyToast(context, 'Now acting as ${r.label}');
                        },
                  child: Text(
                    s.role == r.id ? 'Current role' : 'Switch to ${r.label}',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Household Members',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            if (isOwner)
              FilledButton.tonalIcon(
                onPressed: () => _openAddMemberDialog(context, store),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Give Access'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        for (final m in s.members)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(m.name,
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(width: 8),
                            Chip(
                              label: Text(m.role.name.toUpperCase(),
                                  style: const TextStyle(fontSize: 10)),
                            ),
                          ],
                        ),
                        if (m.note != null && m.note!.isNotEmpty)
                          Text(m.note!,
                              style: TextStyle(fontSize: 12, color: muted)),
                        Text(
                          'Scope: ${m.scope.name}',
                          style: TextStyle(fontSize: 11, color: muted),
                        ),
                      ],
                    ),
                  ),
                  if (isOwner)
                    IconButton(
                      onPressed: () {
                        store.removeMember(m.id);
                        showEllyToast(context, '${m.name} removed');
                      },
                      icon: const Icon(Icons.delete_outline,
                          color: EllyColors.danger),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openAddMemberDialog(
      BuildContext context, HomeStore store) async {
    final nameCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    var role = Role.family;
    var scope = AccessScope.all;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Give Access'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<Role>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: const [
                  DropdownMenuItem(value: Role.family, child: Text('Family')),
                  DropdownMenuItem(value: Role.guest, child: Text('Guest')),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => role = v);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<AccessScope>(
                initialValue: scope,
                decoration: const InputDecoration(labelText: 'Scope'),
                items: const [
                  DropdownMenuItem(
                      value: AccessScope.all, child: Text('Full access')),
                  DropdownMenuItem(
                      value: AccessScope.rooms, child: Text('Specific rooms')),
                  DropdownMenuItem(
                      value: AccessScope.devices,
                      child: Text('Specific devices')),
                ],
                onChanged: (v) {
                  if (v != null) setLocal(() => scope = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final n = nameCtrl.text.trim();
                if (n.isEmpty) return;
                store.addMember(
                  Member(
                    id: 'm-${Random().nextInt(99999)}',
                    name: n,
                    role: role,
                    scope: scope,
                    roomIds: const [],
                    deviceIds: const [],
                    note: noteCtrl.text.trim(),
                  ),
                );
                Navigator.pop(ctx);
                showEllyToast(context, '$n added');
              },
              child: const Text('Give Access'),
            ),
          ],
        ),
      ),
    );
  }
}

class SettingsNetworkScreen extends StatelessWidget {
  const SettingsNetworkScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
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
            const Text(
              'Network & Fallback',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () {
                  store.failover('ble');
                  showEllyToast(context, 'Simulating Wi-Fi outage -> BLE');
                },
                child: const Text('Simulate Outage'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  store.restoreNetwork();
                  showEllyToast(context, 'Network restored');
                },
                icon: const Icon(Icons.restore_rounded, size: 16),
                label: const Text('Restore Primary'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final f in store.state.fallback)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassCard(
              borderColor: f.status == FallbackStatus.active
                  ? EllyColors.success
                  : EllyColors.blue.withValues(alpha: 0.35),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        f.key == 'ble'
                            ? Icons.bluetooth_rounded
                            : f.key == 'cloud'
                                ? Icons.cloud_outlined
                                : Icons.wifi_rounded,
                        color: f.status == FallbackStatus.active
                            ? EllyColors.success
                            : EllyColors.blue,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${f.path} (${f.label})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Chip(label: Text(f.status.name.toUpperCase())),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(f.scenario, style: TextStyle(fontSize: 12, color: muted)),
                  if (f.status != FallbackStatus.active) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        store.failover(f.key);
                        showEllyToast(context, 'Routing via ${f.path}');
                      },
                      child: const Text('Route via this tier ->'),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class SettingsGatewaysScreen extends StatefulWidget {
  const SettingsGatewaysScreen({super.key});

  @override
  State<SettingsGatewaysScreen> createState() => _SettingsGatewaysScreenState();
}

class _SettingsGatewaysScreenState extends State<SettingsGatewaysScreen> {
  final _urlCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final tv = context.read<TvManager>();
      _urlCtrl.text = tv.gateway.gatewayUrl;
      _pinCtrl.text = tv.gateway.gatewayPin;
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tv = context.watch<TvManager>();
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
            const Text(
              'Gateways',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 16),
        GlassCard(
          borderColor: tv.gatewayOnline == true ? EllyColors.success : EllyColors.purple,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.router_rounded,
                    color: tv.gatewayOnline == true ? EllyColors.success : EllyColors.purple,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'PC LAN TV Gateway',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                  ),
                  Chip(
                    label: Text(
                      tv.gatewayOnline == true
                          ? 'ONLINE'
                          : tv.gatewayOnline == false
                              ? 'OFFLINE'
                              : 'CHECKING',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Connect to the Node gateway (port 3001) on your PC for multi-brand TV discovery, Sony/Vizio/Google TV control, and iPhone/Web access.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Gateway URL',
                  hintText: 'http://192.168.1.50:3001',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pinCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(
                  labelText: '6-digit LAN PIN (from PC terminal)',
                  hintText: '123456',
                ),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () async {
                  await tv.gateway.setGatewayUrl(_urlCtrl.text);
                  await tv.gateway.setGatewayPin(_pinCtrl.text);
                  final ok = await tv.checkGateway();
                  if (context.mounted) {
                    showEllyToast(
                      context,
                      ok ? 'PC LAN Gateway connected!' : 'Gateway unreachable at ${_urlCtrl.text}',
                      isError: !ok,
                    );
                  }
                },
                icon: const Icon(Icons.link_rounded),
                label: const Text('Connect & Verify Gateway'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        GlassCard(
          borderColor: EllyColors.orange.withValues(alpha: 0.4),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.memory_rounded, color: EllyColors.orange),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Smart Appliances',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  Text('Wi-Fi · BLE · Zigbee · Matter',
                      style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Icon(Icons.arrow_downward_rounded),
        ),
        GlassCard(
          borderColor: EllyColors.purple,
          glowColor: EllyColors.purple,
          padding: const EdgeInsets.all(16),
          child: const Row(
            children: [
              Icon(Icons.dns_rounded, color: EllyColors.purple),
              SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Local Integration Gateway',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  Text('Home Assistant · MQTT Broker · Node-RED',
                      style: TextStyle(fontSize: 12, color: EllyColors.purple)),
                ],
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Icon(Icons.arrow_downward_rounded),
        ),
        GlassCard(
          borderColor: EllyColors.blue.withValues(alpha: 0.4),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              const Icon(Icons.sensors_rounded, color: EllyColors.blue),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ELLY AI Engine',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  Text('Hybrid Remote API & Local Edge Command Parser',
                      style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsSafetyScreen extends StatelessWidget {
  const SettingsSafetyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const items = [
      (icon: Icons.thermostat_rounded, title: 'Overheating', status: 'NORMAL'),
      (icon: Icons.show_chart_rounded, title: 'Abnormal usage', status: 'NONE'),
      (icon: Icons.security_rounded, title: 'Overload guard', status: 'ARMED'),
    ];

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
              'Safety & Risk',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassCard(
              borderColor: EllyColors.success.withValues(alpha: 0.35),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(item.icon, color: EllyColors.success),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    item.status,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: EllyColors.success,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
