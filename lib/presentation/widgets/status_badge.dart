import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/models/attendance.dart';
import '../../domain/models/leave.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
    this.icon,
  });

  factory StatusBadge.fromSyncState(AttendanceSyncState state) {
    return switch (state) {
      AttendanceSyncState.pendingSync => const StatusBadge(
          label: 'Pending Sync',
          foreground: AppColors.warning,
          background: AppColors.warningBg,
          icon: Icons.schedule_rounded,
        ),
      AttendanceSyncState.synced => const StatusBadge(
          label: 'Synced',
          foreground: AppColors.success,
          background: AppColors.successBg,
          icon: Icons.cloud_done_outlined,
        ),
      AttendanceSyncState.rejected => const StatusBadge(
          label: 'Rejected',
          foreground: AppColors.error,
          background: AppColors.errorBg,
          icon: Icons.error_outline_rounded,
        ),
    };
  }

  factory StatusBadge.fromTodayStatus(TodayAttendanceStatus status) {
    return switch (status) {
      TodayAttendanceStatus.notCheckedIn => const StatusBadge(
          label: 'Not Checked In',
          foreground: AppColors.textSecondary,
          background: AppColors.background,
          icon: Icons.radio_button_unchecked_rounded,
        ),
      TodayAttendanceStatus.checkedIn => const StatusBadge(
          label: 'Checked In',
          foreground: AppColors.success,
          background: AppColors.successBg,
          icon: Icons.login_rounded,
        ),
      TodayAttendanceStatus.checkedOut => const StatusBadge(
          label: 'Checked Out',
          foreground: AppColors.info,
          background: AppColors.infoBg,
          icon: Icons.task_alt_rounded,
        ),
    };
  }

  factory StatusBadge.fromLeaveStatus(LeaveStatus status) {
    return switch (status) {
      LeaveStatus.pending => const StatusBadge(
          label: 'Pending',
          foreground: AppColors.warning,
          background: AppColors.warningBg,
          icon: Icons.hourglass_top_rounded,
        ),
      LeaveStatus.approved => const StatusBadge(
          label: 'Approved',
          foreground: AppColors.success,
          background: AppColors.successBg,
          icon: Icons.check_circle_outline_rounded,
        ),
      LeaveStatus.rejected => const StatusBadge(
          label: 'Rejected',
          foreground: AppColors.error,
          background: AppColors.errorBg,
          icon: Icons.cancel_outlined,
        ),
    };
  }

  final String label;
  final Color foreground;
  final Color background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: foreground.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: foreground,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
