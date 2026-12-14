import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/reviewer_controller.dart';
import '../../application/workspace_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/reviewer_settings.dart';

Future<void> showReviewerToolsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => const _ReviewerToolsSheet(),
  );
}

class _ReviewerToolsSheet extends ConsumerStatefulWidget {
  const _ReviewerToolsSheet();

  @override
  ConsumerState<_ReviewerToolsSheet> createState() =>
      _ReviewerToolsSheetState();
}

class _ReviewerToolsSheetState extends ConsumerState<_ReviewerToolsSheet> {
  late final TextEditingController _urlController;
  late final TextEditingController _customLatController;
  late final TextEditingController _customLngController;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(reviewerControllerProvider);
    _urlController = TextEditingController(text: settings.apiBaseUrl);
    _customLatController = TextEditingController(
      text: settings.customLat.toString(),
    );
    _customLngController = TextEditingController(
      text: settings.customLng.toString(),
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    _customLatController.dispose();
    _customLngController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(reviewerControllerProvider);
    final reviewer = ref.read(reviewerControllerProvider.notifier);
    final workspace = ref.read(workspaceControllerProvider.notifier);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
          children: [
            Text(
              'Reviewer & Simulation Tools',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Simulate offline connectivity, GPS coordinates/permissions, and mock HTTP server behaviors.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            Card(
              child: SwitchListTile(
                title: const Text(
                  'Simulate Offline Mode',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Blocks HTTP calls; turning back off triggers auto-sync.',
                ),
                value: settings.simulateOffline,
                onChanged: reviewer.setSimulateOffline,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Location Simulation',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: MockLocationMode.values.map((mode) {
                final selected = settings.locationMode == mode;
                return ChoiceChip(
                  label: Text(mode.label),
                  selected: selected,
                  onSelected: (_) => reviewer.setLocationMode(mode),
                );
              }).toList(),
            ),
            if (settings.locationMode == MockLocationMode.custom) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customLatController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true, signed: true),
                      decoration: const InputDecoration(labelText: 'Latitude'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _customLngController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true, signed: true),
                      decoration: const InputDecoration(labelText: 'Longitude'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () {
                  final lat = double.tryParse(_customLatController.text.trim());
                  final lng = double.tryParse(_customLngController.text.trim());
                  if (lat != null && lng != null) {
                    reviewer.setCustomCoordinates(lat: lat, lng: lng);
                  }
                },
                child: const Text('Apply Custom Coordinates'),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Mock Server Scenario',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<MockServerScenario>(
              initialValue: settings.mockScenario,
              decoration: const InputDecoration(
                labelText: 'Active HTTP Scenario',
              ),
              items: MockServerScenario.values
                  .map(
                    (s) => DropdownMenuItem(
                      value: s,
                      child: Text(s.label),
                    ),
                  )
                  .toList(),
              onChanged: (scenario) {
                if (scenario != null) {
                  reviewer.setMockScenario(scenario);
                }
              },
            ),
            const SizedBox(height: 16),
            Text(
              'Mock API Base URL',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _urlController,
                    decoration: const InputDecoration(
                      hintText: 'http://10.0.2.2:8080',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    reviewer.setApiBaseUrl(_urlController.text);
                    workspace.refresh();
                  },
                  child: const Text('Apply'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await workspace.refresh();
                      if (context.mounted) Navigator.pop(context);
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh Workspace'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await workspace.resetAllDemoData();
                      if (context.mounted) Navigator.pop(context);
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    icon: const Icon(Icons.restart_alt_rounded),
                    label: const Text('Reset Demo Data'),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
