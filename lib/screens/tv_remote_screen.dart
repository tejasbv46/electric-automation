import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/tv_models.dart';
import '../services/tv/tv_manager.dart';
import '../theme/elly_theme.dart';

class TvRemoteScreen extends StatefulWidget {
  const TvRemoteScreen({super.key});

  @override
  State<TvRemoteScreen> createState() => _TvRemoteScreenState();
}

class _TvRemoteScreenState extends State<TvRemoteScreen> {
  int _tab = 0; // 0: Remote, 1: Apps, 2: Type, 3: Learn
  bool _showNumPad = false;
  bool _trackpadMode = false;
  final _textCtrl = TextEditingController();
  final _toastCtrl = TextEditingController();

  @override
  void dispose() {
    _textCtrl.dispose();
    _toastCtrl.dispose();
    super.dispose();
  }

  Future<void> _press(TvManager mgr, TvKeyId key) async {
    final ok = await mgr.sendKey(key);
    if (!ok && mounted) {
      showEllyToast(context, mgr.lastError ?? 'Command failed', isError: true);
    }
  }

  void _openAddTvSheet(BuildContext context, TvManager mgr) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ChangeNotifierProvider.value(
        value: mgr,
        child: const _TvSetupSheet(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mgr = context.watch<TvManager>();
    final tv = mgr.activeTv;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);
    final caps = tv != null ? getTvCapabilities(tv.brand) : const TvCapabilities();
    final badges = tv != null ? getCapabilityBadges(tv.brand) : const <String>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        // Top header
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => context.pop(),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ELLY TV Hub',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    tv == null
                        ? 'No TV paired yet'
                        : '${tv.name} · ${tvBrandMetaMap[tv.brand]?.shortLabel ?? tv.brand.name}'
                            '${tv.ipAddress != null ? " (${tv.ipAddress})" : ""}',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _openAddTvSheet(context, mgr),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add / Scan'),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Saved TVs switcher
        if (mgr.tvs.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in mgr.tvs) ...[
                  ChoiceChip(
                    avatar: Icon(
                      item.brand == TvBrandId.bluetoothHid
                          ? Icons.bluetooth_rounded
                          : item.brand == TvBrandId.irBlaster
                              ? Icons.settings_remote_rounded
                              : Icons.tv_rounded,
                      size: 16,
                    ),
                    label: Text(item.name),
                    selected: item.id == tv?.id,
                    onSelected: (_) => mgr.selectTv(item.id),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (tv == null) ...[
          GlassCard(
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                const Icon(Icons.tv_off_rounded, size: 48, color: EllyColors.purple),
                const SizedBox(height: 12),
                const Text(
                  'Add your first TV',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  'Supports Panasonic, Samsung, LG webOS, Roku, Google TV, Sony Bravia, Vizio, Philips, Hisense, Bluetooth HID, and ESP32 IR.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: muted),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _openAddTvSheet(context, mgr),
                  icon: const Icon(Icons.radar_rounded),
                  label: const Text('Scan & Pair TV'),
                ),
              ],
            ),
          ),
        ] else ...[
          // Connection status + Retry + Disconnect
          GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      mgr.checkingTv
                          ? Icons.sync_rounded
                          : mgr.tvReachable
                              ? Icons.check_circle_rounded
                              : Icons.warning_amber_rounded,
                      size: 18,
                      color: mgr.checkingTv
                          ? EllyColors.blue
                          : mgr.tvReachable
                              ? EllyColors.success
                              : EllyColors.orange,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        mgr.checkingTv
                            ? 'Checking TV...'
                            : mgr.tvReachable
                                ? 'TV Reachable (${mgr.gatewayOnline == true ? "PC Gateway Online" : "Direct Wi-Fi"})'
                                : "Can't reach the TV (${mgr.gatewayOnline == false ? "Gateway Offline" : "Check Wi-Fi/TV"})",
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                      ),
                    ),
                    TextButton(
                      onPressed: mgr.checkingTv ? null : mgr.checkActiveTvReachable,
                      child: const Text('Retry'),
                    ),
                    IconButton(
                      tooltip: 'Remove TV',
                      onPressed: () => mgr.removeTv(tv.id),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    ),
                  ],
                ),
                if (badges.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final b in badges)
                        ActionChip(
                          label: Text(b, style: const TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            showDialog<void>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('$b — ${tvBrandMetaMap[tv.brand]?.shortLabel}'),
                                content: Text(caps.limit ?? 'Supported on ${tv.name}.'),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('OK'),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
                if (!tv.verified) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: EllyColors.purple.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Confirm your TV responds:',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () => _press(mgr, TvKeyId.volUp),
                          child: const Text('Test Vol+'),
                        ),
                        const SizedBox(width: 6),
                        FilledButton(
                          onPressed: () => mgr.markActiveVerified(true),
                          child: const Text('Yes, it worked'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Tab bar: Remote | Apps | Type | Learn
          SegmentedButton<int>(
            segments: [
              const ButtonSegment(value: 0, label: Text('Remote'), icon: Icon(Icons.gamepad_rounded, size: 16)),
              const ButtonSegment(value: 1, label: Text('Apps'), icon: Icon(Icons.apps_rounded, size: 16)),
              const ButtonSegment(value: 2, label: Text('Type'), icon: Icon(Icons.keyboard_rounded, size: 16)),
              if (caps.irLearn)
                const ButtonSegment(value: 3, label: Text('Learn'), icon: Icon(Icons.sensors_rounded, size: 16)),
            ],
            selected: {_tab},
            onSelectionChanged: (s) {
              final next = s.first;
              setState(() => _tab = next);
              if (next == 1) mgr.loadSmartInfo();
            },
          ),
          const SizedBox(height: 14),

          if (_tab == 0) _buildRemoteTab(context, mgr, tv),
          if (_tab == 1) _buildAppsTab(context, mgr, tv, caps),
          if (_tab == 2) _buildTypeTab(context, mgr, tv, caps),
          if (_tab == 3) _buildLearnTab(context, mgr),
        ],

        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: mgr.buildReport()));
            if (context.mounted) {
              showEllyToast(context, 'Test report copied to clipboard');
            }
          },
          icon: const Icon(Icons.copy_all_rounded, size: 18),
          label: const Text('Copy Test Report'),
        ),
      ],
    );
  }

  Widget _buildRemoteTab(BuildContext context, TvManager mgr, TvDeviceProfile tv) {
    final canTrackpad = tv.brand == TvBrandId.lg || tv.brand == TvBrandId.bluetoothHid;
    return GlassCard(
      padding: const EdgeInsets.all(18),
      borderRadius: 28,
      child: Column(
        children: [
          // Top utility row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _RoundKey(
                icon: Icons.power_settings_new_rounded,
                label: 'Power',
                color: EllyColors.danger,
                onTap: () => _press(mgr, TvKeyId.power),
              ),
              if (tv.macAddress != null && tv.macAddress!.isNotEmpty)
                _RoundKey(
                  icon: Icons.bolt_rounded,
                  label: 'Wake',
                  color: EllyColors.success,
                  onTap: mgr.wakeActiveTv,
                ),
              _RoundKey(
                icon: Icons.input_rounded,
                label: 'Source',
                onTap: () => _press(mgr, TvKeyId.source),
              ),
              _RoundKey(
                icon: Icons.volume_off_rounded,
                label: 'Mute',
                color: EllyColors.orange,
                onTap: () => _press(mgr, TvKeyId.mute),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (canTrackpad)
            Align(
              alignment: Alignment.centerRight,
              child: FilterChip(
                label: const Text('Trackpad'),
                selected: _trackpadMode,
                onSelected: (v) => setState(() => _trackpadMode = v),
              ),
            ),

          if (_trackpadMode && canTrackpad) ...[
            GestureDetector(
              onPanUpdate: (d) => mgr.sendPointerMove(d.delta.dx * 2, d.delta.dy * 2),
              onTap: mgr.sendPointerClick,
              child: Container(
                height: 180,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: EllyColors.purple.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: EllyColors.purple.withValues(alpha: 0.35)),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'Swipe to move cursor\nTap to click',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ] else ...[
            // D-Pad + OK
            SizedBox(
              width: 210,
              height: 210,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 204,
                    height: 204,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    child: IconButton(
                      onPressed: () => _press(mgr, TvKeyId.up),
                      icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 32),
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    child: IconButton(
                      onPressed: () => _press(mgr, TvKeyId.down),
                      icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                    ),
                  ),
                  Positioned(
                    left: 6,
                    child: IconButton(
                      onPressed: () => _press(mgr, TvKeyId.left),
                      icon: const Icon(Icons.keyboard_arrow_left_rounded, size: 32),
                    ),
                  ),
                  Positioned(
                    right: 6,
                    child: IconButton(
                      onPressed: () => _press(mgr, TvKeyId.right),
                      icon: const Icon(Icons.keyboard_arrow_right_rounded, size: 32),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => _press(mgr, TvKeyId.ok),
                    style: FilledButton.styleFrom(
                      shape: const CircleBorder(),
                      minimumSize: const Size(68, 68),
                    ),
                    child: const Text('OK', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Nav row: Back, Home, Info, Settings
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _RoundKey(icon: Icons.arrow_back_rounded, label: 'Back', onTap: () => _press(mgr, TvKeyId.back)),
              _RoundKey(icon: Icons.home_rounded, label: 'Home', color: EllyColors.purple, onTap: () => _press(mgr, TvKeyId.home)),
              _RoundKey(icon: Icons.info_outline_rounded, label: 'Info', onTap: () => _press(mgr, TvKeyId.info)),
              _RoundKey(icon: Icons.settings_rounded, label: 'Settings', onTap: () => _press(mgr, TvKeyId.settings)),
            ],
          ),
          const SizedBox(height: 16),

          // Volume & Channel rockers
          Row(
            children: [
              Expanded(
                child: _Rocker(
                  title: 'VOL',
                  onPlus: () => _press(mgr, TvKeyId.volUp),
                  onMinus: () => _press(mgr, TvKeyId.volDown),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _Rocker(
                  title: 'CH',
                  onPlus: () => _press(mgr, TvKeyId.chUp),
                  onMinus: () => _press(mgr, TvKeyId.chDown),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Media controls
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton.filledTonal(onPressed: () => _press(mgr, TvKeyId.rewind), icon: const Icon(Icons.fast_rewind_rounded)),
              IconButton.filledTonal(onPressed: () => _press(mgr, TvKeyId.play), icon: const Icon(Icons.play_arrow_rounded)),
              IconButton.filledTonal(onPressed: () => _press(mgr, TvKeyId.pause), icon: const Icon(Icons.pause_rounded)),
              IconButton.filledTonal(onPressed: () => _press(mgr, TvKeyId.stop), icon: const Icon(Icons.stop_rounded)),
              IconButton.filledTonal(onPressed: () => _press(mgr, TvKeyId.fastForward), icon: const Icon(Icons.fast_forward_rounded)),
            ],
          ),
          const SizedBox(height: 10),

          // NumPad toggle
          TextButton.icon(
            onPressed: () => setState(() => _showNumPad = !_showNumPad),
            icon: Icon(_showNumPad ? Icons.expand_less_rounded : Icons.dialpad_rounded),
            label: Text(_showNumPad ? 'Hide Number Pad' : 'Number Pad'),
          ),
          if (_showNumPad) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                for (final k in [
                  TvKeyId.num1, TvKeyId.num2, TvKeyId.num3,
                  TvKeyId.num4, TvKeyId.num5, TvKeyId.num6,
                  TvKeyId.num7, TvKeyId.num8, TvKeyId.num9,
                  TvKeyId.num0,
                ])
                  SizedBox(
                    width: 68,
                    height: 44,
                    child: OutlinedButton(
                      onPressed: () => _press(mgr, k),
                      child: Text(k.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAppsTab(BuildContext context, TvManager mgr, TvDeviceProfile tv, TvCapabilities caps) {
    final info = mgr.smartInfo;
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Smart Apps & Inputs', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: mgr.loadSmartInfo,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (info?.model != null || info?.activeApp != null || info?.volume != null) ...[
            Text(
              [
                if (info?.model != null && info!.model!.isNotEmpty) 'Model: ${info.model}',
                if (info?.activeApp != null) 'Active: ${info!.activeApp}',
                if (info?.volume != null) 'Vol: ${info!.volume}${info.muted == true ? " (Muted)" : ""}',
              ].join(' · '),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EllyColors.purple),
            ),
            const SizedBox(height: 12),
          ],
          if (caps.apps == null)
            Text(caps.limit ?? 'Apps are not supported on this TV protocol.')
          else if (info == null || info.apps.isEmpty)
            const Text('Tap refresh to load apps from your TV.')
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final app in info.apps)
                  ActionChip(
                    avatar: const Icon(Icons.play_circle_outline_rounded, size: 16),
                    label: Text(app.name),
                    onPressed: () => mgr.launchApp(app.id),
                  ),
              ],
            ),
          if (caps.inputs && info != null && info.inputs.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('External Inputs', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final inp in info.inputs)
                  OutlinedButton(
                    onPressed: () => mgr.setInput(inp.id),
                    child: Text(inp.label),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTypeTab(BuildContext context, TvManager mgr, TvDeviceProfile tv, TvCapabilities caps) {
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Send Text to TV', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (!caps.keyboard)
            const Text('Text input is supported on LG webOS and Roku TVs.')
          else ...[
            TextField(
              controller: _textCtrl,
              decoration: const InputDecoration(
                labelText: 'Search or type text',
                hintText: 'Type into active TV field...',
              ),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () async {
                final ok = await mgr.sendText(_textCtrl.text);
                if (ok && context.mounted) {
                  _textCtrl.clear();
                  showEllyToast(context, 'Sent text to TV');
                }
              },
              icon: const Icon(Icons.send_rounded),
              label: const Text('Send Text'),
            ),
          ],
          if (caps.toast) ...[
            const SizedBox(height: 18),
            const Text('On-TV Popup Toast (LG)', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            TextField(
              controller: _toastCtrl,
              decoration: const InputDecoration(
                labelText: 'Popup message',
                hintText: 'Dinner is ready!',
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                final ok = await mgr.sendToast(_toastCtrl.text);
                if (ok && context.mounted) {
                  _toastCtrl.clear();
                  showEllyToast(context, 'TV popup sent');
                }
              },
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Show on TV'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLearnTab(BuildContext context, TvManager mgr) {
    const learnKeys = [
      TvKeyId.power, TvKeyId.volUp, TvKeyId.volDown, TvKeyId.mute,
      TvKeyId.up, TvKeyId.down, TvKeyId.left, TvKeyId.right,
      TvKeyId.ok, TvKeyId.back, TvKeyId.home, TvKeyId.source,
    ];
    return GlassCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('ESP32 IR Button Learning', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text('Tap a button below, then point your physical remote at the ESP32 IR receiver.'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in learnKeys)
                OutlinedButton(
                  onPressed: () async {
                    final ok = await mgr.learnIrButton(k.wireName);
                    if (context.mounted) {
                      showEllyToast(context, ok ? 'Learned ${k.label}' : 'IR learn failed', isError: !ok);
                    }
                  },
                  child: Text(k.label),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundKey extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback onTap;

  const _RoundKey({
    required this.icon,
    required this.label,
    this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          onPressed: onTap,
          icon: Icon(icon, color: color),
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
        ),
        const SizedBox(height: 4),
        Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _Rocker extends StatelessWidget {
  final String title;
  final VoidCallback onPlus;
  final VoidCallback onMinus;

  const _Rocker({
    required this.title,
    required this.onPlus,
    required this.onMinus,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(onPressed: onMinus, icon: const Icon(Icons.remove_rounded)),
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          IconButton(onPressed: onPlus, icon: const Icon(Icons.add_rounded)),
        ],
      ),
    );
  }
}

class _TvSetupSheet extends StatefulWidget {
  const _TvSetupSheet();

  @override
  State<_TvSetupSheet> createState() => _TvSetupSheetState();
}

class _TvSetupSheetState extends State<_TvSetupSheet> {
  TvBrandId _brand = TvBrandId.lg;
  final _nameCtrl = TextEditingController();
  final _ipCtrl = TextEditingController();
  final _macCtrl = TextEditingController();
  final _pskCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  bool _awaitingPin = false;
  String? _statusMsg;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _ipCtrl.dispose();
    _macCtrl.dispose();
    _pskCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mgr = context.watch<TvManager>();
    final meta = tvBrandMetaMap[_brand]!;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Scan & Pair Smart TV', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ),
                if (mgr.scanning)
                  TextButton(onPressed: mgr.cancelScan, child: const Text('Cancel Scan'))
                else
                  FilledButton.tonalIcon(
                    onPressed: mgr.scanForTvs,
                    icon: const Icon(Icons.radar_rounded, size: 18),
                    label: const Text('Scan TVs'),
                  ),
              ],
            ),
            if (mgr.scanning) const LinearProgressIndicator(),
            if (mgr.discovered.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('Discovered TVs:', style: TextStyle(fontWeight: FontWeight.w700)),
              for (final c in mgr.discovered)
                ListTile(
                  leading: const Icon(Icons.tv_rounded, color: EllyColors.purple),
                  title: Text(c.name),
                  subtitle: Text('${c.brand.name.toUpperCase()} · ${c.ipAddress ?? ""}'),
                  trailing: FilledButton(
                    onPressed: () {
                      setState(() {
                        _brand = c.brand;
                        _nameCtrl.text = c.name;
                        _ipCtrl.text = c.ipAddress ?? '';
                        _macCtrl.text = c.macAddress ?? '';
                      });
                    },
                    child: const Text('Select'),
                  ),
                ),
            ],
            const SizedBox(height: 12),
            DropdownButtonFormField<TvBrandId>(
              initialValue: _brand,
              decoration: const InputDecoration(labelText: 'TV Brand / Protocol'),
              items: [
                for (final b in TvBrandId.values)
                  DropdownMenuItem(
                    value: b,
                    child: Text(tvBrandMetaMap[b]?.label ?? b.name),
                  ),
              ],
              onChanged: (v) {
                if (v != null) setState(() { _brand = v; _awaitingPin = false; _statusMsg = null; });
              },
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: EllyColors.purple.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('3-Step Setup (${meta.protocol}):', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  const SizedBox(height: 4),
                  for (var i = 0; i < meta.setupSteps.length; i++)
                    Text('${i + 1}. ${meta.setupSteps[i]}', style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(labelText: 'TV Name', hintText: '${meta.shortLabel} TV'),
            ),
            if (_brand != TvBrandId.bluetoothHid) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _ipCtrl,
                decoration: const InputDecoration(labelText: 'TV IP Address', hintText: '192.168.1.42'),
              ),
            ],
            if (meta.supportsWol) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _macCtrl,
                decoration: const InputDecoration(labelText: 'MAC Address (optional, for Wake-on-LAN)', hintText: 'AA:BB:CC:DD:EE:FF'),
              ),
            ],
            if (meta.supportsPsk) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _pskCtrl,
                decoration: const InputDecoration(labelText: 'Pre-Shared Key (Sony PSK)', hintText: '0000'),
              ),
            ],
            if (_awaitingPin) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _pinCtrl,
                decoration: const InputDecoration(labelText: 'PIN shown on TV screen'),
              ),
            ],
            if (_statusMsg != null) ...[
              const SizedBox(height: 8),
              Text(_statusMsg!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: EllyColors.orange)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: () async {
                final profile = TvDeviceProfile(
                  id: '${_brand.name}-${DateTime.now().millisecondsSinceEpoch}',
                  name: _nameCtrl.text.trim().isEmpty ? '${meta.shortLabel} TV' : _nameCtrl.text.trim(),
                  brand: _brand,
                  ipAddress: _ipCtrl.text.trim().isEmpty ? null : _ipCtrl.text.trim(),
                  macAddress: _macCtrl.text.trim().isEmpty ? null : _macCtrl.text.trim(),
                  port: meta.defaultPort,
                  transport: _brand == TvBrandId.bluetoothHid
                      ? TvTransport.bluetoothHid
                      : _brand == TvBrandId.irBlaster
                          ? TvTransport.ir
                          : TvTransport.gateway,
                  psk: _pskCtrl.text.trim().isEmpty ? null : _pskCtrl.text.trim(),
                );
                final outcome = await mgr.pairTv(
                  profile,
                  pin: _pinCtrl.text,
                  psk: _pskCtrl.text,
                  finishPin: _awaitingPin,
                );
                if (!mounted) return;
                if (outcome.needsPin) {
                  setState(() {
                    _awaitingPin = true;
                    _statusMsg = outcome.message ?? outcome.error;
                  });
                } else if (outcome.ok) {
                  if (context.mounted) {
                    Navigator.pop(context);
                    showEllyToast(context, outcome.message ?? 'TV paired!');
                  }
                } else {
                  setState(() => _statusMsg = outcome.error ?? 'Pairing failed');
                }
              },
              child: Text(_awaitingPin ? 'Submit PIN' : 'Pair & Save TV'),
            ),
          ],
        ),
      ),
    );
  }
}
