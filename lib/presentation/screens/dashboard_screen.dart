import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers.dart';
import '../../application/reviewer_controller.dart';
import '../../application/workspace_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../domain/models/attendance.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/location.dart';
import '../../domain/services/attendance_rules.dart';
import '../widgets/record_cards.dart';
import '../widgets/state_views.dart';
import '../widgets/status_badge.dart';
import 'reviewer_tools_sheet.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({
    super.key,
    required this.onViewAllAttendance,
    required this.onOpenLeaveTab,
  });

  final VoidCallback onViewAllAttendance;
  final VoidCallback onOpenLeaveTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(workspaceControllerProvider);
    final reviewer = ref.watch(reviewerControllerProvider);
    final controller = ref.read(workspaceControllerProvider.notifier);

    if (state.phase == WorkspaceLoadPhase.initialLoading &&
        state.employee == null) {
      return const WorkspaceLoadingView();
    }

    if (state.phase == WorkspaceLoadPhase.error && state.employee == null) {
      return WorkspaceErrorView(
        message: state.loadErrorMessage ?? 'Failed to load workspace.',
        onRetry: controller.refresh,
      );
    }

    final employee = state.effectiveEmployeeWithOverrides(
      reviewer.officeLatOverride,
      reviewer.officeLngOverride,
    );
    if (employee == null) {
      return const WorkspaceLoadingView();
    }

    final nowUtc = DateTime.now().toUtc();
    final today = state.todayAttendance(nowUtc);
    final latestFive = state.latestFiveRecords;

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          _EmployeeHeaderCard(
            employee: employee,
            isShowingCachedData: state.isShowingCachedData,
            isOnline: state.isOnline,
          ),
          const SizedBox(height: 16),
          if (today != null)
            _TodayAttendanceCard(
              employee: employee,
              today: today,
              isPerformingAction: state.isPerformingAttendance,
              locationModeLabel: reviewer.locationMode.label,
              feedback: state.feedback,
              onCheckIn: () =>
                  controller.performAttendanceAction(AttendanceEventType.checkIn),
              onCheckOut: () => controller
                  .performAttendanceAction(AttendanceEventType.checkOut),
              onOpenLocationSimulator: () => showReviewerToolsSheet(context),
              onOpenAppSettings: () =>
                  ref.read(locationServiceProvider).openAppSettings(),
              onOpenLocationSettings: () =>
                  ref.read(locationServiceProvider).openLocationSettings(),
            ),
          const SizedBox(height: 16),
          _LeaveBalanceSummaryCard(
            state: state,
            onApplyTap: onOpenLeaveTab,
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Latest 5 Attendance Records',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              TextButton(
                onPressed: onViewAllAttendance,
                child: const Text('View All'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (latestFive.isEmpty)
            const WorkspaceEmptyView(
              title: 'No attendance records yet',
              subtitle:
                  'Check in when at the office to start tracking attendance.',
              icon: Icons.event_busy_outlined,
            )
          else
            ...latestFive.map(
              (record) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AttendanceRecordTile(
                  record: record,
                  timezoneOffsetMinutes: employee.timezone.offsetMinutes,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EmployeeHeaderCard extends StatelessWidget {
  const _EmployeeHeaderCard({
    required this.employee,
    required this.isShowingCachedData,
    required this.isOnline,
  });

  final EmployeeProfile employee;
  final bool isShowingCachedData;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, Color(0xFF284D7D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white.withValues(alpha: 0.16),
                child: Text(
                  employee.name
                      .split(' ')
                      .where((p) => p.isNotEmpty)
                      .take(2)
                      .map((p) => p[0])
                      .join(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      employee.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${employee.employeeId} • ${employee.department}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isOnline
                      ? AppColors.secondary.withValues(alpha: 0.25)
                      : AppColors.warning.withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                      size: 13,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      isOnline ? 'Online' : 'Offline',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              _HeaderMetaChip(
                icon: Icons.location_on_outlined,
                text:
                    '${employee.office.name} (${employee.office.radiusMeters.round()}m)',
              ),
              _HeaderMetaChip(
                icon: Icons.public_rounded,
                text: employee.timezone.ianaName,
              ),
              if (isShowingCachedData)
                const _HeaderMetaChip(
                  icon: Icons.storage_rounded,
                  text: 'Cached Snapshot',
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderMetaChip extends StatelessWidget {
  const _HeaderMetaChip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.white70),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(fontSize: 12, color: Colors.white70),
        ),
      ],
    );
  }
}

class _TodayAttendanceCard extends StatelessWidget {
  const _TodayAttendanceCard({
    required this.employee,
    required this.today,
    required this.isPerformingAction,
    required this.locationModeLabel,
    required this.feedback,
    required this.onCheckIn,
    required this.onCheckOut,
    required this.onOpenLocationSimulator,
    required this.onOpenAppSettings,
    required this.onOpenLocationSettings,
  });

  final EmployeeProfile employee;
  final EffectiveTodayAttendance today;
  final bool isPerformingAction;
  final String locationModeLabel;
  final ActionFeedback? feedback;
  final VoidCallback onCheckIn;
  final VoidCallback onCheckOut;
  final VoidCallback onOpenLocationSimulator;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onOpenLocationSettings;

  @override
  Widget build(BuildContext context) {
    final offset = employee.timezone.offsetMinutes;
    final checkInText = today.checkInAt != null
        ? CompanyTimeUtils.formatCompanyTime(today.checkInAt!, offset)
        : '--:--';
    final checkOutText = today.checkOutAt != null
        ? CompanyTimeUtils.formatCompanyTime(today.checkOutAt!, offset)
        : '--:--';

    final canCheckIn = today.status == TodayAttendanceStatus.notCheckedIn;
    final canCheckOut = today.status == TodayAttendanceStatus.checkedIn;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  "Today's Attendance",
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                StatusBadge.fromTodayStatus(today.status),
                if (today.syncState != null)
                  StatusBadge.fromSyncState(today.syncState!),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              CompanyTimeUtils.formatReadableDate(today.workDate),
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _TimeTile(
                    label: 'Check In',
                    value: checkInText,
                    icon: Icons.login_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TimeTile(
                    label: 'Check Out',
                    value: checkOutText,
                    icon: Icons.logout_rounded,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _LiveElapsedTile(today: today),
                ),
              ],
            ),
            if (today.latestRejectionMessage != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.errorBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppColors.error.withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  'Last event rejected: ${today.latestRejectionMessage}',
                  style: const TextStyle(
                    color: AppColors.error,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
            if (feedback != null && feedback!.locationErrorReason != null) ...[
              const SizedBox(height: 12),
              _LocationResolutionBanner(
                feedback: feedback!,
                onOpenAppSettings: onOpenAppSettings,
                onOpenLocationSettings: onOpenLocationSettings,
                onOpenSimulator: onOpenLocationSimulator,
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: canCheckIn
                      ? FilledButton.icon(
                          onPressed: isPerformingAction ? null : onCheckIn,
                          icon: isPerformingAction
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.fingerprint_rounded),
                          label: Text(
                            isPerformingAction ? 'Verifying GPS...' : 'Check In',
                          ),
                        )
                      : canCheckOut
                          ? FilledButton.icon(
                              onPressed: isPerformingAction ? null : onCheckOut,
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.secondary,
                              ),
                              icon: isPerformingAction
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.logout_rounded),
                              label: Text(
                                isPerformingAction
                                    ? 'Verifying GPS...'
                                    : 'Check Out',
                              ),
                            )
                          : OutlinedButton.icon(
                              onPressed: null,
                              icon: const Icon(Icons.check_circle_outline),
                              label: const Text('Completed for Today'),
                            ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            InkWell(
              onTap: onOpenLocationSimulator,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  children: [
                    const Icon(
                      Icons.my_location_rounded,
                      size: 15,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Location source: $locationModeLabel',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    const Text(
                      'Configure',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TimeTile extends StatelessWidget {
  const _TimeTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: AppColors.textSecondary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _LiveElapsedTile extends StatefulWidget {
  const _LiveElapsedTile({required this.today});

  final EffectiveTodayAttendance today;

  @override
  State<_LiveElapsedTile> createState() => _LiveElapsedTileState();
}

class _LiveElapsedTileState extends State<_LiveElapsedTile> {
  Timer? _timer;
  DateTime _now = DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _LiveElapsedTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.today.status != widget.today.status ||
        oldWidget.today.checkInAt != widget.today.checkInAt) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    if (widget.today.status == TodayAttendanceStatus.checkedIn) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() => _now = DateTime.now().toUtc());
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = widget.today.elapsed(_now);
    final formatted = elapsed != null
        ? CompanyTimeUtils.formatDuration(
            elapsed,
            includeSeconds: widget.today.status == TodayAttendanceStatus.checkedIn,
          )
        : '--';

    return _TimeTile(
      label: 'Elapsed',
      value: formatted,
      icon: Icons.timer_outlined,
    );
  }
}

class _LocationResolutionBanner extends StatelessWidget {
  const _LocationResolutionBanner({
    required this.feedback,
    required this.onOpenAppSettings,
    required this.onOpenLocationSettings,
    required this.onOpenSimulator,
  });

  final ActionFeedback feedback;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onOpenLocationSettings;
  final VoidCallback onOpenSimulator;

  @override
  Widget build(BuildContext context) {
    final reason = feedback.locationErrorReason;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.errorBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            feedback.message,
            style: const TextStyle(
              color: AppColors.error,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (reason == LocationErrorReason.permissionDeniedForever)
                OutlinedButton(
                  onPressed: onOpenAppSettings,
                  child: const Text('Open App Settings'),
                ),
              if (reason == LocationErrorReason.serviceDisabled)
                OutlinedButton(
                  onPressed: onOpenLocationSettings,
                  child: const Text('Open GPS Settings'),
                ),
              OutlinedButton(
                onPressed: onOpenSimulator,
                child: const Text('Location Simulator'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LeaveBalanceSummaryCard extends StatelessWidget {
  const _LeaveBalanceSummaryCard({
    required this.state,
    required this.onApplyTap,
  });

  final WorkspaceState state;
  final VoidCallback onApplyTap;

  @override
  Widget build(BuildContext context) {
    final balance = state.leaveBalance;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Available Leave Balance',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  if (balance != null)
                    Text(
                      '${balance.totalAvailable} days total  '
                      '(Casual: ${balance.casual.available} • Sick: ${balance.sick.available})',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    )
                  else
                    const Text(
                      'Balance unavailable',
                      style: TextStyle(color: AppColors.textSecondary),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: onApplyTap,
              child: const Text('Apply Leave'),
            ),
          ],
        ),
      ),
    );
  }
}
