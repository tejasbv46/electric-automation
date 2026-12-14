import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../models/home_models.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';
import 'device_icons.dart';

class DeviceTile extends StatelessWidget {
  final Device device;

  const DeviceTile({super.key, required this.device});

  @override
  Widget build(BuildContext context) {
    final store = context.read<HomeStore>();
    final canEdit = context.select<HomeStore, bool>((s) => s.canEdit);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final status = !device.online
        ? 'Offline'
        : device.on
            ? 'On'
            : device.type == DeviceType.sensor
                ? 'Idle'
                : 'Off';

    final primary = Theme.of(context).colorScheme.primary;
    final tileColor = device.on
        ? primary
        : (isDark ? EllyColors.darkCard : EllyColors.lightCard);
    final fg = device.on
        ? Colors.white
        : Theme.of(context).colorScheme.onSurface;
    final muted = device.on
        ? Colors.white.withValues(alpha: 0.72)
        : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tileColor,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: device.on
              ? primary
              : (isDark ? EllyColors.darkBorder : EllyColors.lightBorder),
        ),
        boxShadow: device.on
            ? [
                BoxShadow(
                  color: primary.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: device.on
                      ? Colors.white.withValues(alpha: 0.2)
                      : (isDark
                          ? EllyColors.darkSecondary
                          : EllyColors.lightSecondary),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(deviceIcon(device.type), color: fg, size: 22),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: device.online
                          ? EllyColors.success
                          : EllyColors.danger,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: Icon(Icons.tune_rounded, size: 18, color: muted),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    tooltip: 'Advanced controls',
                    onPressed: () => context.push('/device/${device.id}'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                device.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: fg,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$status · ${device.on ? device.watts : 0} W',
                style: TextStyle(fontSize: 11, color: muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: device.type == DeviceType.light && device.on
                    ? SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: SliderComponentShape.noOverlay,
                          activeTrackColor: Colors.white,
                          inactiveTrackColor:
                              Colors.white.withValues(alpha: 0.28),
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: (device.brightness ?? 50).toDouble().clamp(0, 100),
                          min: 0,
                          max: 100,
                          onChanged: canEdit
                              ? (val) => store.updateDevice(
                                    device.id,
                                    device.copyWith(brightness: val.round()),
                                  )
                              : null,
                        ),
                      )
                    : Text(
                        device.id,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
              ),
              if (device.type != DeviceType.sensor) ...[
                const SizedBox(width: 4),
                SizedBox(
                  height: 28,
                  child: Switch(
                    value: device.on,
                    activeThumbColor: Colors.white,
                    activeTrackColor: Colors.white.withValues(alpha: 0.35),
                    onChanged: canEdit
                        ? (_) async {
                            final res = await store.toggleDevice(device.id);
                            if (context.mounted && res.message != null) {
                              showEllyToast(
                                context,
                                res.message!,
                                isError: !res.success,
                              );
                            }
                          }
                        : null,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
