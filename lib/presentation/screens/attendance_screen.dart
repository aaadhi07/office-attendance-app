import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/reviewer_controller.dart';
import '../../application/workspace_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../domain/models/attendance.dart';
import '../widgets/record_cards.dart';
import '../widgets/state_views.dart';
import '../widgets/status_badge.dart';

class AttendanceScreen extends ConsumerWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workspaceControllerProvider);
    final reviewer = ref.watch(reviewerControllerProvider);
    final controller = ref.read(workspaceControllerProvider.notifier);

    final employee = state.effectiveEmployeeWithOverrides(
      reviewer.officeLatOverride,
      reviewer.officeLngOverride,
    );
    final offset = employee?.timezone.offsetMinutes ?? 330;
    final history = state.mergedHistory;
    final outbox = state.outboxEvents.reversed.toList();

    final pendingCount = state.pendingCount;
    final rejectedCount = state.rejectedCount;
    final syncedCount = outbox
        .where((e) => e.syncState == AttendanceSyncState.synced)
        .length;

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Sync Queue & Event Ledger',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: state.isSyncing ? null : () => controller.syncNow(),
                        icon: state.isSyncing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 18),
                        label: Text(state.isSyncing ? 'Syncing' : 'Sync Now'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _CountChip(
                        label: 'Pending Sync: $pendingCount',
                        color: AppColors.warning,
                        bg: AppColors.warningBg,
                      ),
                      _CountChip(
                        label: 'Synced: $syncedCount',
                        color: AppColors.success,
                        bg: AppColors.successBg,
                      ),
                      _CountChip(
                        label: 'Rejected: $rejectedCount',
                        color: AppColors.error,
                        bg: AppColors.errorBg,
                      ),
                    ],
                  ),
                  if (rejectedCount > 0) ...[
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: controller.clearRejectedEvents,
                        icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                        label: const Text('Clear Rejected Events'),
                      ),
                    ),
                  ],
                  if (outbox.isEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'No local check-in/check-out events recorded in this device queue yet.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    ...outbox.map(
                      (event) => _OutboxEventRow(
                        event: event,
                        timezoneOffsetMinutes: offset,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Attendance History (${history.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          if (history.isEmpty)
            const WorkspaceEmptyView(
              title: 'No attendance history',
              subtitle:
                  'Attendance records for the current month will appear here.',
              icon: Icons.history_toggle_off_rounded,
            )
          else
            ...history.map(
              (record) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AttendanceRecordTile(
                  record: record,
                  timezoneOffsetMinutes: offset,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({
    required this.label,
    required this.color,
    required this.bg,
  });

  final String label;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _OutboxEventRow extends StatelessWidget {
  const _OutboxEventRow({
    required this.event,
    required this.timezoneOffsetMinutes,
  });

  final AttendanceEvent event;
  final int timezoneOffsetMinutes;

  @override
  Widget build(BuildContext context) {
    final timeStr = CompanyTimeUtils.formatCompanyTime(
      event.occurredAt,
      timezoneOffsetMinutes,
    );
    final shortId = event.clientEventId.length > 8
        ? event.clientEventId.substring(0, 8)
        : event.clientEventId;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '#${event.localSeq ?? '-'} • ${event.type.label} (${event.workDate} $timeStr)',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
              StatusBadge.fromSyncState(event.syncState),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Idempotency Key: $shortId… • Attempts: ${event.attemptCount}',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
            ),
          ),
          if (event.rejectionReason != null) ...[
            const SizedBox(height: 4),
            Text(
              'Rejected: ${event.rejectionReason}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ] else if (event.lastError != null) ...[
            const SizedBox(height: 4),
            Text(
              'Last error: ${event.lastError}',
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.warning,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
