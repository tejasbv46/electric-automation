import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';
import '../widgets/device_icons.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  String _viewMode = 'control'; // 'control' | 'network'
  String? _zoomedRoomId;

  static const _roomLayouts = <String, ({double top, double left, double w, double h, String area})>{
    'living': (top: 0.08, left: 0.06, w: 0.52, h: 0.44, area: '450 sq.ft.'),
    'kitchen': (top: 0.08, left: 0.58, w: 0.36, h: 0.44, area: '210 sq.ft.'),
    'office': (top: 0.52, left: 0.06, w: 0.38, h: 0.40, area: '180 sq.ft.'),
    'bedroom': (top: 0.52, left: 0.44, w: 0.50, h: 0.40, area: '320 sq.ft.'),
  };

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final primary = Theme.of(context).colorScheme.primary;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              IconButton.filledTonal(
                onPressed: () => context.pop(),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Property Plan',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      'SCALE 1:100 · 1160 SQ.FT',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.5,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (_zoomedRoomId != null)
                FilledButton.tonal(
                  onPressed: () => setState(() => _zoomedRoomId = null),
                  child: const Text('Reset'),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'control',
                icon: Icon(Icons.map_outlined, size: 16),
                label: Text('Layout'),
              ),
              ButtonSegment(
                value: 'network',
                icon: Icon(Icons.wifi_rounded, size: 16),
                label: Text('Topology'),
              ),
            ],
            selected: {_viewMode},
            onSelectionChanged: (s) => setState(() => _viewMode = s.first),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                final zoomedLayout = _zoomedRoomId != null
                    ? _roomLayouts[_zoomedRoomId]
                    : null;

                final matrix = Matrix4.identity();
                if (zoomedLayout != null) {
                  final cx = (zoomedLayout.left + zoomedLayout.w / 2) * w;
                  final cy = (zoomedLayout.top + zoomedLayout.h / 2) * h;
                  const scale = 1.85;
                  matrix.translateByDouble(w / 2, h / 2, 0, 1);
                  matrix.scaleByDouble(scale, scale, 1, 1);
                  matrix.translateByDouble(-cx, -cy, 0, 1);
                }

                return ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: Theme.of(context).dividerColor,
                        width: 2,
                      ),
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 450),
                      curve: Curves.easeOutCubic,
                      transform: matrix,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _BlueprintGridPainter(
                                color: muted.withValues(alpha: 0.14),
                              ),
                            ),
                          ),
                          for (final room in store.state.rooms)
                            Builder(builder: (_) {
                              final l = _roomLayouts[room.id] ??
                                  (
                                    top: 0.2,
                                    left: 0.2,
                                    w: 0.35,
                                    h: 0.3,
                                    area: '150 sq.ft.'
                                  );
                              final roomDevices = store.state.devices
                                  .where((d) => d.roomId == room.id)
                                  .toList();
                              final activeCount =
                                  roomDevices.where((d) => d.on).length;
                              final isZoomed = _zoomedRoomId == room.id;

                              return Positioned(
                                top: l.top * h,
                                left: l.left * w,
                                width: l.w * w,
                                height: l.h * h,
                                child: GestureDetector(
                                  onTap: () => setState(() {
                                    _zoomedRoomId =
                                        isZoomed ? null : room.id;
                                  }),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Theme.of(context)
                                          .scaffoldBackgroundColor
                                          .withValues(alpha: 0.88),
                                      border: Border.all(
                                        color: isZoomed
                                            ? primary
                                            : Theme.of(context).dividerColor,
                                        width: isZoomed ? 2.5 : 1.5,
                                      ),
                                    ),
                                    padding: const EdgeInsets.all(8),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                room.name.toUpperCase(),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  letterSpacing: 1.1,
                                                  fontWeight: FontWeight.w800,
                                                  color: muted,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              l.area,
                                              style: TextStyle(
                                                fontSize: 8,
                                                color: muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (isZoomed)
                                          Expanded(
                                            child: Wrap(
                                              alignment: WrapAlignment.center,
                                              runAlignment:
                                                  WrapAlignment.center,
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: roomDevices.map((d) {
                                                final isNet =
                                                    _viewMode == 'network';
                                                return InkWell(
                                                  onTap: () {
                                                    if (store.canEdit &&
                                                        !isNet) {
                                                      store.toggleDevice(d.id);
                                                    }
                                                  },
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                  child: Container(
                                                    width: 34,
                                                    height: 34,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: isNet
                                                          ? (d.online
                                                              ? EllyColors.teal
                                                                  .withValues(
                                                                      alpha:
                                                                          0.25)
                                                              : EllyColors
                                                                  .danger
                                                                  .withValues(
                                                                      alpha:
                                                                          0.25))
                                                          : (d.on
                                                              ? primary
                                                              : Colors.black26),
                                                      border: Border.all(
                                                        color: isNet
                                                            ? (d.online
                                                                ? EllyColors
                                                                    .teal
                                                                : EllyColors
                                                                    .danger)
                                                            : primary,
                                                      ),
                                                    ),
                                                    child: Icon(
                                                      deviceIcon(d.type),
                                                      size: 16,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                          )
                                        else
                                          Column(
                                            children: [
                                              Text(
                                                '${roomDevices.length} DEV',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  color: muted,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              if (activeCount > 0) ...[
                                                const SizedBox(height: 4),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: primary,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: Text(
                                                    '$activeCount ON',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 9,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        const SizedBox(height: 2),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            }),
                          if (_viewMode == 'network' && _zoomedRoomId == null)
                            Positioned(
                              left: w * 0.44 - 24,
                              top: h * 0.50 - 24,
                              child: Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: EllyColors.teal.withValues(alpha: 0.25),
                                  border: Border.all(color: EllyColors.teal),
                                ),
                                child: const Icon(
                                  Icons.hub_rounded,
                                  color: EllyColors.teal,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _BlueprintGridPainter extends CustomPainter {
  final Color color;

  _BlueprintGridPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    const step = 24.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
