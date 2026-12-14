import 'dart:convert';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/home_models.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  static const _facesKey = 'elly_registered_faces_flutter';
  static const _events = [
    (time: '08:42', text: 'Motion detected, front door'),
    (time: '07:15', text: 'Person detected, living room'),
    (time: '23:50', text: 'Night vision engaged'),
    (time: '22:03', text: 'Recording started (event-based)'),
  ];

  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _camIdx = 0;
  bool _starting = false;
  String? _camError;
  bool _talking = false;
  List<RegisteredFace> _faces = [];

  @override
  void initState() {
    super.initState();
    _loadFaces();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _loadFaces() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_facesKey);
    if (raw == null) return;
    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => RegisteredFace.fromJson(e as Map<String, dynamic>))
          .toList();
      if (mounted) setState(() => _faces = list);
    } catch (_) {}
  }

  Future<void> _saveFaces() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _facesKey,
      jsonEncode(_faces.map((f) => f.toJson()).toList()),
    );
  }

  Future<void> _startCamera() async {
    setState(() {
      _starting = true;
      _camError = null;
    });

    try {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        setState(() {
          _starting = false;
          _camError = 'Camera permission denied.';
        });
        return;
      }

      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() {
          _starting = false;
          _camError = 'No camera hardware detected on this device.';
        });
        return;
      }

      await _controller?.dispose();
      final ctrl = CameraController(
        _cameras[_camIdx % _cameras.length],
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _controller = ctrl;
        _starting = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _starting = false;
          _camError = 'Could not initialize camera: $e';
        });
      }
    }
  }

  Future<void> _stopCamera() async {
    await _controller?.dispose();
    if (mounted) {
      setState(() {
        _controller = null;
        _talking = false;
      });
    }
  }

  Future<void> _flipCamera() async {
    if (_cameras.length < 2) return;
    _camIdx = (_camIdx + 1) % _cameras.length;
    await _startCamera();
  }

  Future<void> _openFaceDialog() async {
    final nameCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Face Management'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: "Person's Name",
                    hintText: 'e.g. Adil Sukumar',
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () async {
                    final n = nameCtrl.text.trim();
                    if (n.isEmpty) return;
                    final face = RegisteredFace(
                      id: Random().nextInt(9999).toString().padLeft(4, '0'),
                      name: n,
                      createdAt: DateTime.now().toIso8601String(),
                    );
                    setState(() => _faces.add(face));
                    setLocal(() {});
                    await _saveFaces();
                    nameCtrl.clear();
                    if (mounted) {
                      showEllyToast(
                        context,
                        'User ${face.name} registered (#${face.id})',
                      );
                    }
                  },
                  child: const Text('Register Face'),
                ),
                if (_faces.isNotEmpty) ...[
                  const Divider(height: 24),
                  const Text(
                    'Registered Users',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  for (final f in _faces)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(f.name),
                      subtitle: Text('ID: #${f.id}'),
                      trailing: IconButton(
                        icon: const Icon(Icons.close, color: EllyColors.danger),
                        onPressed: () async {
                          setState(() => _faces.removeWhere((x) => x.id == f.id));
                          setLocal(() {});
                          await _saveFaces();
                        },
                      ),
                    ),
                ],
              ],
            ),
          ),
          actions: [
            if (_faces.isNotEmpty)
              TextButton(
                onPressed: () async {
                  setState(() => _faces.clear());
                  setLocal(() {});
                  await _saveFaces();
                },
                child: const Text(
                  'Wipe All',
                  style: TextStyle(color: EllyColors.danger),
                ),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final s = store.state;
    final active = s.cameraEnabled && !s.cameraPrivacy;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Smart Vision',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            Row(
              children: [
                Text(
                  s.cameraEnabled ? 'CAM ON' : 'CAM OFF',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: s.cameraEnabled ? EllyColors.success : muted,
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: s.cameraEnabled,
                  onChanged: (val) async {
                    store.patchCamera(
                      cameraEnabled: val,
                      cameraPrivacy: val ? false : s.cameraPrivacy,
                    );
                    if (val) {
                      await _startCamera();
                    } else {
                      await _stopCamera();
                    }
                  },
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Camera Feed Card
        GlassCard(
          borderRadius: 28,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ClipRRect(
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                child: SizedBox(
                  height: 240,
                  width: double.infinity,
                  child: active
                      ? (_starting
                          ? const Center(child: CircularProgressIndicator())
                          : (_camError != null
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.videocam_off_rounded,
                                          size: 40,
                                          color: EllyColors.danger,
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          _camError!,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(color: muted),
                                        ),
                                        TextButton.icon(
                                          onPressed: _startCamera,
                                          icon: const Icon(Icons.refresh),
                                          label: const Text('Retry'),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : (_controller != null &&
                                      _controller!.value.isInitialized
                                  ? CameraPreview(_controller!)
                                  : Center(
                                      child: FilledButton(
                                        onPressed: _startCamera,
                                        child: const Text('Start Camera Feed'),
                                      ),
                                    ))))
                      : Container(
                          color: Colors.black54,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.videocam_off_rounded,
                                    size: 42, color: muted),
                                const SizedBox(height: 8),
                                Text(
                                  s.cameraPrivacy
                                      ? 'Privacy mode active'
                                      : 'Camera powered off',
                                  style: TextStyle(color: muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: active ? EllyColors.success : muted,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          active ? 'LIVE · ML KIT READY' : 'STANDBY',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: active ? _flipCamera : null,
                          icon: const Icon(Icons.flip_camera_ios_rounded, size: 16),
                          label: const Text('FLIP'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          onPressed: _openFaceDialog,
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                          label: const Text('Faces'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Controls Grid
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
          childAspectRatio: 1.05,
          children: [
            _CamActionTile(
              icon: Icons.dark_mode_rounded,
              label: 'Privacy',
              active: s.cameraPrivacy,
              enabled: s.cameraEnabled,
              activeColor: EllyColors.purple,
              onTap: () async {
                final next = !s.cameraPrivacy;
                store.patchCamera(cameraPrivacy: next);
                if (next) {
                  await _stopCamera();
                } else {
                  await _startCamera();
                }
              },
            ),
            _CamActionTile(
              icon: Icons.notifications_active_rounded,
              label: 'Alerts',
              active: s.cameraMotionAlerts,
              enabled: active,
              activeColor: EllyColors.purple,
              onTap: () => store.patchCamera(
                cameraMotionAlerts: !s.cameraMotionAlerts,
              ),
            ),
            _CamActionTile(
              icon: Icons.fiber_manual_record_rounded,
              label: 'Record',
              active: s.cameraRecording,
              enabled: active,
              activeColor: EllyColors.blue,
              onTap: () => store.patchCamera(
                cameraRecording: !s.cameraRecording,
              ),
            ),
            _CamActionTile(
              icon: Icons.mic_rounded,
              label: _talking ? 'Speaking...' : 'Talk',
              active: _talking,
              enabled: active,
              activeColor: EllyColors.danger,
              onTap: () {
                setState(() => _talking = !_talking);
                showEllyToast(
                  context,
                  _talking ? 'Two-way audio open' : 'Two-way audio closed',
                );
              },
            ),
            _CamActionTile(
              icon: Icons.nightlight_round,
              label: 'Night',
              active: active,
              enabled: active,
              activeColor: EllyColors.teal,
              onTap: () => showEllyToast(context, 'Auto night vision active'),
            ),
            _CamActionTile(
              icon: Icons.face_retouching_natural_rounded,
              label: '${_faces.length} Faces',
              active: _faces.isNotEmpty,
              enabled: true,
              activeColor: EllyColors.violet,
              onTap: _openFaceDialog,
            ),
          ],
        ),
        const SizedBox(height: 16),

        GlassCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Event History',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              for (final e in _events)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Text(
                        e.time,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                          color: muted,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(e.text)),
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

class _CamActionTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool enabled;
  final Color activeColor;
  final VoidCallback onTap;

  const _CamActionTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.enabled,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: GlassCard(
        onTap: enabled ? onTap : null,
        borderRadius: 20,
        padding: const EdgeInsets.all(10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: active
                  ? activeColor
                  : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
              child: Icon(
                icon,
                size: 20,
                color: active ? Colors.white : null,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
