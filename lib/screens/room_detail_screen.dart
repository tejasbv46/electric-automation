import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../state/home_store.dart';
import '../widgets/device_tile.dart';

class RoomDetailScreen extends StatelessWidget {
  final String roomId;

  const RoomDetailScreen({super.key, required this.roomId});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final room = store.state.rooms.where((r) => r.id == roomId).firstOrNull;
    if (room == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Room not found.'),
            TextButton(
              onPressed: () => context.go('/'),
              child: const Text('Back to dashboard'),
            ),
          ],
        ),
      );
    }

    final devices =
        store.state.devices.where((d) => d.roomId == roomId).toList();
    final active = devices.where((d) => d.on).length;
    final watts = devices.where((d) => d.on).fold<int>(0, (s, d) => s + d.watts);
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
                Text(
                  room.name,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '$active of ${devices.length} active · $watts W in use',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (devices.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: Text(
                'No devices in this room yet.',
                style: TextStyle(color: muted),
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: devices.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 0.94,
            ),
            itemBuilder: (_, i) => DeviceTile(device: devices[i]),
          ),
      ],
    );
  }
}
