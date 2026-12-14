import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/home_models.dart';
import '../state/home_store.dart';
import '../theme/elly_theme.dart';

class AutomationsScreen extends StatefulWidget {
  const AutomationsScreen({super.key});

  @override
  State<AutomationsScreen> createState() => _AutomationsScreenState();
}

class _AutomationsScreenState extends State<AutomationsScreen> {
  bool _suggestionOpen = true;

  IconData _typeIcon(AutomationType type) {
    switch (type) {
      case AutomationType.time:
        return Icons.access_time_rounded;
      case AutomationType.condition:
        return Icons.alt_route_rounded;
      case AutomationType.sensor:
        return Icons.sensors_rounded;
      case AutomationType.energy:
        return Icons.bolt_rounded;
      case AutomationType.presence:
        return Icons.directions_walk_rounded;
    }
  }

  Future<void> _openCreateDialog() async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    var selectedType = AutomationType.time;

    final created = await showDialog<Automation>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Create Automation'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    hintText: 'e.g. Morning Routine',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AutomationType>(
                  initialValue: selectedType,
                  decoration: const InputDecoration(labelText: 'Trigger type'),
                  items: AutomationType.values
                      .map(
                        (t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.name.toUpperCase()),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => selectedType = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    hintText: 'If ... then ...',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.pop(
                  ctx,
                  Automation(
                    id: 'au-${Random().nextInt(99999)}',
                    name: nameCtrl.text.trim(),
                    type: selectedType,
                    description: descCtrl.text.trim().isEmpty
                        ? 'Custom rule.'
                        : descCtrl.text.trim(),
                    enabled: true,
                  ),
                );
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );

    if (created != null && mounted) {
      context.read<HomeStore>().addAutomation(created);
      showEllyToast(context, 'Automation created');
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<HomeStore>();
    final primary = Theme.of(context).colorScheme.primary;
    final muted = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.65);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Automations',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
            ),
            if (store.canEdit)
              FilledButton.icon(
                onPressed: _openCreateDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Rule'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_suggestionOpen) ...[
          GlassCard(
            borderColor: EllyColors.fuchsia.withValues(alpha: 0.4),
            glowColor: EllyColors.fuchsia,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, color: EllyColors.fuchsia),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'High usage 2 to 4 PM daily. Auto-optimize?',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton(
                      onPressed: store.canEdit
                          ? () {
                              store.addAutomation(
                                Automation(
                                  id: 'au-${Random().nextInt(99999)}',
                                  name: 'Afternoon Optimization',
                                  type: AutomationType.energy,
                                  description:
                                      '2 to 4 PM, reduce non-critical loads automatically.',
                                  enabled: true,
                                ),
                              );
                              setState(() => _suggestionOpen = false);
                              showEllyToast(context, 'Suggestion approved');
                            }
                          : null,
                      child: const Text('Approve'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () {
                        setState(() => _suggestionOpen = false);
                        showEllyToast(context, 'Suggestion dismissed');
                      },
                      child: const Text('Dismiss'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        for (final a in store.state.automations)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: GlassCard(
              borderColor: primary.withValues(alpha: 0.3),
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(_typeIcon(a.type), color: primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                a.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                a.type.name,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          a.description,
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: a.enabled,
                    onChanged: store.canEdit
                        ? (_) => store.toggleAutomation(a.id)
                        : null,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
