import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/home_models.dart';
import '../services/tv_services.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';

class TvRemoteScreen extends StatefulWidget {
  const TvRemoteScreen({super.key});

  @override
  State<TvRemoteScreen> createState() => _TvRemoteScreenState();
}

class _TvRemoteScreenState extends State<TvRemoteScreen> {
  bool _tvOn = false;
  bool _scanning = false;
  bool _showManual = false;
  String? _tvIp;
  TvBrand? _tvBrand;

  final _ipCtrl = TextEditingController();
  TvBrand _manualBrand = TvBrand.panasonic;

  @override
  void initState() {
    super.initState();
    _loadSaved();
  }

  @override
  void dispose() {
    _ipCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSaved() async {
    final prefs = await SharedPreferences.getInstance();
    final ip = prefs.getString('tv_ip') ?? prefs.getString('panasonic_ip');
    final brandStr = prefs.getString('tv_brand');
    TvBrand? brand;
    if (brandStr == 'samsung') brand = TvBrand.samsung;
    if (brandStr == 'panasonic') brand = TvBrand.panasonic;
    if (brandStr == 'lg') brand = TvBrand.lg;
    if (mounted) {
      setState(() {
        _tvIp = ip;
        _tvBrand = brand ?? (ip != null ? TvBrand.panasonic : null);
      });
    }
  }

  Future<void> _saveConnection(String ip, TvBrand brand) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('tv_ip', ip);
    await prefs.setString('tv_brand', brand.name);
    if (mounted) {
      setState(() {
        _tvIp = ip;
        _tvBrand = brand;
        _showManual = false;
      });
    }
  }

  Future<void> _connectManual() async {
    final ip = _ipCtrl.text.trim();
    if (!RegExp(r'^(\d{1,3}\.){3}\d{1,3}$').hasMatch(ip)) {
      showEllyToast(context, 'Enter a valid IP address, e.g. 192.168.1.42',
          isError: true);
      return;
    }
    await _saveConnection(ip, _manualBrand);
    if (mounted) {
      showEllyToast(context, 'Connected to ${_manualBrand.name.toUpperCase()} TV at $ip');
    }
  }

  Future<void> _startDiscovery() async {
    setState(() => _scanning = true);
    showEllyToast(context, 'Scanning local network for Smart TVs...');

    var samsungIp = await TvDiscoveryService.autoDiscoverSamsungTV();
    String? panasonicIp;
    if (samsungIp == null) {
      panasonicIp = await TvDiscoveryService.autoDiscoverPanasonicTV();
    }

    if (samsungIp != null) {
      await _saveConnection(samsungIp, TvBrand.samsung);
      if (mounted) showEllyToast(context, 'Connected to Samsung TV at $samsungIp');
    } else if (panasonicIp != null) {
      await _saveConnection(panasonicIp, TvBrand.panasonic);
      if (mounted) showEllyToast(context, 'Connected to Panasonic TV at $panasonicIp');
    } else if (mounted) {
      showEllyToast(
        context,
        'TV not found on network. Try manual IP entry.',
        isError: true,
      );
    }

    if (mounted) setState(() => _scanning = false);
  }

  Future<void> _sendKey(String label, String keyId) async {
    final mode = context.read<HomeStore>().state.appMode;
    if (mode == AppMode.demo || _tvIp == null || _tvBrand == null) {
      showEllyToast(context, label);
      return;
    }

    bool ok = false;
    switch (_tvBrand!) {
      case TvBrand.samsung:
        final cmd = samsungKeys[keyId];
        if (cmd != null) ok = await TvDiscoveryService.sendSamsungCommand(_tvIp!, cmd);
        break;
      case TvBrand.panasonic:
        final cmd = panasonicKeys[keyId];
        if (cmd != null) {
          ok = await TvDiscoveryService.sendPanasonicCommand(_tvIp!, cmd);
        }
        break;
      case TvBrand.lg:
        ok = await TvDiscoveryService.sendLGCommand(keyId);
        break;
    }

    if (!ok && mounted) {
      showEllyToast(
        context,
        _tvBrand == TvBrand.samsung
            ? 'Command failed. Check TV screen for pairing prompt.'
            : 'Failed to send command. Is the TV on?',
        isError: true,
      );
    }
  }

  String _tvSubtitle() {
    switch (_tvBrand) {
      case TvBrand.samsung:
        return 'Samsung Smart TV ($_tvIp)';
      case TvBrand.panasonic:
        return 'Panasonic Viera TV ($_tvIp)';
      case TvBrand.lg:
        return 'LG webOS TV ($_tvIp)';
      case null:
        return 'Smart TV Unpaired';
    }
  }

  @override
  Widget build(BuildContext context) {
    final appMode = context.select<HomeStore, AppMode>((s) => s.state.appMode);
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
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Living Room TV',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  Text(_tvSubtitle(), style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ),
            if (appMode == AppMode.live) ...[
              FilledButton.tonalIcon(
                onPressed: _scanning ? null : _startDiscovery,
                icon: _scanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_rounded, size: 16),
                label: Text(_scanning
                    ? 'SCAN'
                    : _tvIp != null
                        ? 'LINKED'
                        : 'SCAN'),
              ),
              IconButton(
                onPressed: () {
                  _ipCtrl.text = _tvIp ?? '';
                  _manualBrand = _tvBrand ?? TvBrand.panasonic;
                  setState(() => _showManual = !_showManual);
                },
                icon: const Icon(Icons.edit_outlined, size: 20),
              ),
            ],
          ],
        ),
        if (_showManual) ...[
          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Connect Manually',
                    style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    DropdownButton<TvBrand>(
                      value: _manualBrand,
                      items: const [
                        DropdownMenuItem(
                            value: TvBrand.panasonic, child: Text('Panasonic')),
                        DropdownMenuItem(
                            value: TvBrand.samsung, child: Text('Samsung')),
                        DropdownMenuItem(
                            value: TvBrand.lg, child: Text('LG webOS')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _manualBrand = v);
                      },
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _ipCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          hintText: '192.168.1.42',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: _connectManual,
                  child: const Text('Connect'),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        GlassCard(
          padding: const EdgeInsets.all(22),
          borderRadius: 32,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton.filled(
                    onPressed: () {
                      setState(() => _tvOn = !_tvOn);
                      _sendKey('TV turned ${_tvOn ? 'ON' : 'OFF'}', 'POWER');
                    },
                    style: IconButton.styleFrom(
                      backgroundColor:
                          _tvOn ? EllyColors.danger : Colors.grey.shade800,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(56, 56),
                    ),
                    icon: const Icon(Icons.power_settings_new_rounded),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _sendKey('Input Source', 'SOURCE'),
                    child: const Text('SOURCE'),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // D-Pad
              Container(
                width: 210,
                height: 210,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.06),
                  border: Border.all(color: Theme.of(context).dividerColor),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned(
                      top: 6,
                      child: IconButton(
                        onPressed: () => _sendKey('Up', 'UP'),
                        icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 32),
                      ),
                    ),
                    Positioned(
                      bottom: 6,
                      child: IconButton(
                        onPressed: () => _sendKey('Down', 'DOWN'),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                      ),
                    ),
                    Positioned(
                      left: 6,
                      child: IconButton(
                        onPressed: () => _sendKey('Left', 'LEFT'),
                        icon: const Icon(Icons.keyboard_arrow_left_rounded, size: 32),
                      ),
                    ),
                    Positioned(
                      right: 6,
                      child: IconButton(
                        onPressed: () => _sendKey('Right', 'RIGHT'),
                        icon: const Icon(Icons.keyboard_arrow_right_rounded, size: 32),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: () => _sendKey('OK', 'OK'),
                      style: FilledButton.styleFrom(
                        shape: const CircleBorder(),
                        minimumSize: const Size(74, 74),
                      ),
                      child: const Text(
                        'OK',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // Vol & Ch
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _RockerPill(
                    label: 'VOL',
                    onUp: () => _sendKey('Volume Up', 'VOL_UP'),
                    onDown: () => _sendKey('Volume Down', 'VOL_DOWN'),
                  ),
                  IconButton.filledTonal(
                    onPressed: () => _sendKey('Mute', 'MUTE'),
                    icon: const Icon(Icons.volume_off_rounded),
                  ),
                  _RockerPill(
                    label: 'CH',
                    onUp: () => _sendKey('Channel Up', 'CH_UP'),
                    onDown: () => _sendKey('Channel Down', 'CH_DOWN'),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Keypad
              GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 1.8,
                children: [
                  for (int n = 1; n <= 9; n++)
                    FilledButton.tonal(
                      onPressed: () => _sendKey('Channel $n', 'NUM_$n'),
                      child: Text('$n'),
                    ),
                  const SizedBox.shrink(),
                  FilledButton.tonal(
                    onPressed: () => _sendKey('Channel 0', 'NUM_0'),
                    child: const Text('0'),
                  ),
                  const SizedBox.shrink(),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => _sendKey('Apps', 'APPS'),
                      child: const Text('APPS'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: () => _sendKey('Home', 'HOME'),
                      child: const Text('HOME'),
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

class _RockerPill extends StatelessWidget {
  final String label;
  final VoidCallback onUp;
  final VoidCallback onDown;

  const _RockerPill({
    required this.label,
    required this.onUp,
    required this.onDown,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        children: [
          IconButton(
            onPressed: onUp,
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
          ),
          Text(
            label,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
          ),
          IconButton(
            onPressed: onDown,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
        ],
      ),
    );
  }
}
