import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../models/public_camera_models.dart';
import '../state/public_camera_store.dart';
import '../theme/elly_theme.dart';

class PublicCameraInfoPanel extends StatelessWidget {
  final PublicCamera camera;
  final VoidCallback onClose;
  final ValueChanged<PublicCamera> onSelectCamera;

  const PublicCameraInfoPanel({
    super.key,
    required this.camera,
    required this.onClose,
    required this.onSelectCamera,
  });

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PublicCameraStore>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final activeCam = store.selectedCamera?.id == camera.id
        ? store.selectedCamera!
        : camera;
    final nearby = store.nearbyCameras
        .where((c) => c.id != activeCam.id)
        .take(12)
        .toList();

    return GlassCard(
      padding: EdgeInsets.zero,
      borderRadius: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _feedAccent(activeCam).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    activeCam.feedType.isVideo
                        ? Icons.videocam_rounded
                        : Icons.photo_camera_rounded,
                    color: _feedAccent(activeCam),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeCam.name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _BadgePill(
                            label: activeCam.feedType.displayLabel,
                            color: _feedAccent(activeCam),
                          ),
                          _BadgePill(
                            label: activeCam.status.label,
                            color: _statusColor(activeCam.status),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Full-screen preview',
                  icon: const Icon(Icons.fullscreen_rounded),
                  onPressed: () => _openFullScreen(context, activeCam),
                ),
                IconButton(
                  tooltip: 'Close panel',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClose,
                ),
              ],
            ),
          ),

          // Scrollable body
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CameraFeedPreview(
                    camera: activeCam,
                    aspectRatio: 16 / 9,
                    onTapFullScreen: () => _openFullScreen(context, activeCam),
                  ),
                  const SizedBox(height: 12),

                  // Previous / Next controls
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: store.selectPreviousCamera,
                          icon: const Icon(Icons.chevron_left_rounded, size: 18),
                          label: const Text('Previous'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: store.selectNextCamera,
                          icon: const Icon(Icons.chevron_right_rounded, size: 18),
                          label: const Text('Next'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Metadata grid
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (isDark ? Colors.white : Colors.black)
                          .withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      children: [
                        if (activeCam.street.isNotEmpty)
                          _MetaRow(
                            icon: Icons.signpost_outlined,
                            label: 'Location / Street',
                            value: activeCam.street,
                          ),
                        _MetaRow(
                          icon: Icons.location_city_outlined,
                          label: 'City / Region',
                          value: activeCam.state.isNotEmpty &&
                                  activeCam.state.toLowerCase() !=
                                      activeCam.city.toLowerCase()
                              ? '${activeCam.city}, ${activeCam.state}'
                              : (activeCam.city.isNotEmpty
                                  ? activeCam.city
                                  : 'Unknown'),
                        ),
                        _MetaRow(
                          icon: Icons.public_outlined,
                          label: 'Country',
                          value: activeCam.country.isNotEmpty
                              ? activeCam.country
                              : 'International',
                        ),
                        _MetaRow(
                          icon: Icons.account_balance_outlined,
                          label: 'Provider',
                          value: activeCam.provider,
                        ),
                        _MetaRow(
                          icon: Icons.schedule_outlined,
                          label: 'Update Cadence',
                          value: activeCam.refreshScheduleNote,
                        ),
                        _MetaRow(
                          icon: Icons.update_outlined,
                          label: 'Last Updated',
                          value: _formatTime(activeCam.lastUpdatedAt),
                        ),
                        if (activeCam.license.isNotEmpty)
                          _MetaRow(
                            icon: Icons.verified_user_outlined,
                            label: 'Attribution',
                            value: activeCam.license,
                          ),
                        _MetaRow(
                          icon: Icons.my_location_outlined,
                          label: 'Coordinates',
                          value:
                              '${activeCam.lat.toStringAsFixed(5)}, ${activeCam.lon.toStringAsFixed(5)}',
                        ),
                      ],
                    ),
                  ),

                  if (activeCam.status == CameraStatus.offline &&
                      activeCam.lastError != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: EllyColors.danger.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline,
                              color: EllyColors.danger, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              activeCam.lastError!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: EllyColors.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(Icons.radar_rounded, size: 16),
                      const SizedBox(width: 6),
                      Text(
                        'Nearby Public Cameras (${nearby.length})',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (store.loadingNearby) ...[
                        const SizedBox(width: 8),
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (nearby.isEmpty)
                    Text(
                      'No other public CCTV cameras found within 15 km.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isDark
                            ? EllyColors.darkMuted
                            : EllyColors.lightMuted,
                      ),
                    )
                  else
                    Column(
                      children: nearby.map((cam) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => onSelectCamera(cam),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: (isDark ? Colors.white : Colors.black)
                                    .withValues(alpha: 0.04),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    cam.feedType.isVideo
                                        ? Icons.videocam_rounded
                                        : Icons.photo_camera_rounded,
                                    size: 16,
                                    color: _feedAccent(cam),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          cam.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${cam.provider} • ${cam.feedType.shortTag}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (cam.distanceKm != null)
                                    Text(
                                      '${cam.distanceKm!.toStringAsFixed(1)} km',
                                      style:
                                          theme.textTheme.labelSmall?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openFullScreen(BuildContext context, PublicCamera cam) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _FullScreenCameraPage(initialCamera: cam),
      ),
    );
  }
}

class CameraFeedPreview extends StatefulWidget {
  final PublicCamera camera;
  final double aspectRatio;
  final VoidCallback? onTapFullScreen;
  final bool interactiveZoom;

  const CameraFeedPreview({
    super.key,
    required this.camera,
    this.aspectRatio = 16 / 9,
    this.onTapFullScreen,
    this.interactiveZoom = false,
  });

  @override
  State<CameraFeedPreview> createState() => _CameraFeedPreviewState();
}

class _CameraFeedPreviewState extends State<CameraFeedPreview> {
  VideoPlayerController? _videoController;
  Timer? _refreshTimer;
  int _frameNonce = 0;
  bool _videoInitializing = false;
  String? _videoError;
  bool _imageFailed = false;
  bool _imageLoadedOnce = false;

  bool get _supportsVideoPlayer =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    _setupCameraFeed();
  }

  @override
  void didUpdateWidget(covariant CameraFeedPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.camera.id != widget.camera.id ||
        oldWidget.camera.feedType != widget.camera.feedType) {
      _disposeResources();
      _frameNonce = 0;
      _imageFailed = false;
      _imageLoadedOnce = false;
      _videoError = null;
      _setupCameraFeed();
    }
  }

  @override
  void dispose() {
    _disposeResources();
    super.dispose();
  }

  void _disposeResources() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
    _videoController?.dispose();
    _videoController = null;
  }

  Future<void> _setupCameraFeed() async {
    final cam = widget.camera;
    final store = context.read<PublicCameraStore>();

    if (cam.feedType.isVideo && cam.mediaPath != null && _supportsVideoPlayer) {
      setState(() {
        _videoInitializing = true;
        _videoError = null;
      });
      final mediaUrl = store.resolveMediaUrl(cam.mediaPath!);
      final controller = VideoPlayerController.networkUrl(Uri.parse(mediaUrl));
      _videoController = controller;
      try {
        await controller.initialize();
        await controller.setLooping(cam.feedType == CameraFeedType.mp4);
        await controller.setVolume(0);
        await controller.play();
        if (!mounted || _videoController != controller) return;
        setState(() {
          _videoInitializing = false;
        });
        store.markCameraStatusLocal(cam.id, CameraStatus.online);
        unawaited(store.syncCameraStatusFromBackend(cam.id));
      } catch (e) {
        if (!mounted || _videoController != controller) return;
        setState(() {
          _videoInitializing = false;
          _videoError = 'Video stream unavailable or blocked ($e)';
        });
        // If snapshot exists, still allow snapshot fallback below
        if (cam.framePath == null) {
          store.markCameraStatusLocal(
            cam.id,
            CameraStatus.offline,
            error: _videoError,
          );
        }
      }
    } else if (!cam.feedType.isVideo || cam.framePath != null) {
      final intervalMs =
          cam.frameRefreshMs < 20000 ? 20000 : cam.frameRefreshMs;
      _refreshTimer = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
        if (!mounted) return;
        setState(() {
          _frameNonce += 1;
          _imageFailed = false;
        });
      });
    }
  }

  void _manualRefresh() {
    if (widget.camera.feedType.isVideo &&
        widget.camera.mediaPath != null &&
        _supportsVideoPlayer) {
      _disposeResources();
      _setupCameraFeed();
    } else {
      setState(() {
        _frameNonce += 1;
        _imageFailed = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.read<PublicCameraStore>();
    final cam = widget.camera;

    Widget content;
    final vc = _videoController;
    if (cam.feedType.isVideo && _supportsVideoPlayer && _videoError == null) {
      if (_videoInitializing || vc == null || !vc.value.isInitialized) {
        content = _buildLoading(cam.feedType.displayLabel);
      } else {
        content = Center(
          child: AspectRatio(
            aspectRatio:
                vc.value.aspectRatio > 0 ? vc.value.aspectRatio : 16 / 9,
            child: VideoPlayer(vc),
          ),
        );
      }
    } else if (cam.framePath != null) {
      final base = store.resolveMediaUrl(cam.framePath!);
      final sep = base.contains('?') ? '&' : '?';
      final url = _frameNonce == 0 ? base : '$base${sep}r=$_frameNonce';
      final img = Image.network(
        url,
        key: ValueKey('${cam.id}-$_frameNonce'),
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
        loadingBuilder: (ctx, child, progress) {
          if (progress == null) {
            if (!_imageLoadedOnce) {
              _imageLoadedOnce = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  store.markCameraStatusLocal(cam.id, CameraStatus.online);
                  unawaited(store.syncCameraStatusFromBackend(cam.id));
                }
              });
            }
            return child;
          }
          return _buildLoading('Loading camera frame...');
        },
        errorBuilder: (ctx, err, stack) {
          if (!_imageFailed) {
            _imageFailed = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                store.markCameraStatusLocal(
                  cam.id,
                  CameraStatus.offline,
                  error: 'Upstream camera feed unavailable or timed out.',
                );
                unawaited(store.syncCameraStatusFromBackend(cam.id));
              }
            });
          }
          return _buildOfflineState();
        },
      );
      content = widget.interactiveZoom ? InteractiveViewer(child: img) : img;
    } else {
      content = _buildOfflineState(
        message: _videoError ??
            (!_supportsVideoPlayer
                ? 'Live HLS video playback requires Web, Android, or iOS.'
                : 'No live frame or video stream available for this camera.'),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        color: Colors.black,
        child: AspectRatio(
          aspectRatio: widget.aspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: [
              content,
              // Subtle top-left status overlay
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.68),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cam.status == CameraStatus.offline
                              ? EllyColors.danger
                              : (cam.feedType == CameraFeedType.hls
                                  ? EllyColors.success
                                  : EllyColors.warning),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        cam.feedType.shortTag,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _OverlayIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'Refresh feed',
                      onTap: _manualRefresh,
                    ),
                    if (widget.onTapFullScreen != null) ...[
                      const SizedBox(width: 4),
                      _OverlayIconButton(
                        icon: Icons.open_in_full_rounded,
                        tooltip: 'Full screen',
                        onTap: widget.onTapFullScreen!,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoading(String label) {
    return Container(
      color: const Color(0xFF0A0A12),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(height: 10),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineState({String? message}) {
    return Container(
      color: const Color(0xFF100A14),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_outlined,
                color: EllyColors.danger, size: 34),
            const SizedBox(height: 8),
            const Text(
              'Camera Feed Unavailable / Offline',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message ??
                  'Upstream provider failed to respond or returned an invalid frame.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: _manualRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class StreetLevelPhotoPanel extends StatelessWidget {
  final StreetLevelPhoto photo;
  final VoidCallback onClose;

  const StreetLevelPhotoPanel({
    super.key,
    required this.photo,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PublicCameraStore>();
    final theme = Theme.of(context);
    final url = store.resolveMediaUrl(photo.imagePath);

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderRadius: 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: EllyColors.warning.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.streetview_rounded,
                        size: 14, color: EllyColors.warning),
                    SizedBox(width: 5),
                    Text(
                      'STREET-LEVEL IMAGERY (NOT CCTV)',
                      style: TextStyle(
                        color: EllyColors.warning,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: onClose,
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                color: Colors.black,
                child: InteractiveViewer(
                  child: Image.network(
                    url,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Center(
                      child: Text(
                        'Street-level photo failed to load.',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _MetaRow(
            icon: Icons.layers_outlined,
            label: 'Source',
            value: '${photo.provider} (Static Street Photo)',
          ),
          _MetaRow(
            icon: Icons.person_outline,
            label: 'Contributor',
            value: photo.author,
          ),
          _MetaRow(
            icon: Icons.copyright_outlined,
            label: 'License',
            value: photo.license,
          ),
          if (photo.capturedAt != null)
            _MetaRow(
              icon: Icons.calendar_today_outlined,
              label: 'Captured',
              value: _formatTime(photo.capturedAt),
            ),
          Text(
            store.streetLevelDisclaimer,
            style: theme.textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

class _FullScreenCameraPage extends StatelessWidget {
  final PublicCamera initialCamera;

  const _FullScreenCameraPage({required this.initialCamera});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<PublicCameraStore>();
    final cam = store.selectedCamera ?? initialCamera;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(cam.name, style: const TextStyle(fontSize: 15)),
            Text(
              '${cam.provider} • ${cam.feedType.displayLabel}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Previous camera',
            icon: const Icon(Icons.skip_previous_rounded),
            onPressed: store.selectPreviousCamera,
          ),
          IconButton(
            tooltip: 'Next camera',
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: store.selectNextCamera,
          ),
        ],
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: CameraFeedPreview(
            camera: cam,
            aspectRatio: 16 / 9,
            interactiveZoom: true,
          ),
        ),
      ),
    );
  }
}

class _OverlayIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _OverlayIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, color: Colors.white, size: 17),
          ),
        ),
      ),
    );
  }
}

class _BadgePill extends StatelessWidget {
  final String label;
  final Color color;

  const _BadgePill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MetaRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 15,
            color: isDark ? EllyColors.darkMuted : EllyColors.lightMuted,
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 102,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isDark ? EllyColors.darkMuted : EllyColors.lightMuted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Color _feedAccent(PublicCamera cam) {
  if (cam.feedType == CameraFeedType.hls) return EllyColors.success;
  if (cam.feedType == CameraFeedType.mp4) return EllyColors.violet;
  return EllyColors.warning;
}

Color _statusColor(CameraStatus status) {
  switch (status) {
    case CameraStatus.online:
      return EllyColors.success;
    case CameraStatus.offline:
      return EllyColors.danger;
    case CameraStatus.unknown:
      return EllyColors.lightMuted;
  }
}

String _formatTime(DateTime? dt) {
  if (dt == null) return 'On demand / not yet fetched';
  final local = dt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)} '
      '${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
}
