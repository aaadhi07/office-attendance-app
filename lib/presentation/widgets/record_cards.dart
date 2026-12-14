import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../domain/models/attendance.dart';
import '../../domain/models/leave.dart';
import 'status_badge.dart';

class AttendanceRecordTile extends StatelessWidget {
  const AttendanceRecordTile({
    super.key,
    required this.record,
    required this.timezoneOffsetMinutes,
  });

  final AttendanceRecord record;
  final int timezoneOffsetMinutes;

  @override
  Widget build(BuildContext context) {
    final checkInStr = record.checkInAt != null
        ? CompanyTimeUtils.formatCompanyTime(
            record.checkInAt!,
            timezoneOffsetMinutes,
          )
        : '--';
    final checkOutStr = record.checkOutAt != null
        ? CompanyTimeUtils.formatCompanyTime(
            record.checkOutAt!,
            timezoneOffsetMinutes,
          )
        : '--';
    final duration = record.elapsedDuration(DateTime.now().toUtc());
    final durationStr = record.checkOutAt != null && duration != null
        ? CompanyTimeUtils.formatDuration(duration)
        : (record.checkInAt != null ? 'In progress' : '--');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    CompanyTimeUtils.formatReadableDate(record.workDate),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                StatusBadge.fromSyncState(record.syncState),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _MiniMetric(label: 'Check In', value: checkInStr),
                ),
                Expanded(
                  child: _MiniMetric(label: 'Check Out', value: checkOutStr),
                ),
                Expanded(
                  child: _MiniMetric(label: 'Duration', value: durationStr),
                ),
              ],
            ),
            if (record.rejectionReason != null) ...[
              const SizedBox(height: 8),
              Text(
                record.rejectionReason!,
                style: const TextStyle(
                  color: AppColors.error,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniMetric extends StatelessWidget {
  const _MiniMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class LeaveRequestCard extends StatelessWidget {
  const LeaveRequestCard({super.key, required this.request});

  final LeaveRequest request;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${request.leaveType.label} • ${request.days} day${request.days == 1 ? '' : 's'}',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ),
                StatusBadge.fromLeaveStatus(request.status),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${CompanyTimeUtils.formatReadableDate(request.startDate)} → '
              '${CompanyTimeUtils.formatReadableDate(request.endDate)}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              request.reason,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
            if (request.rejectionReason != null &&
                request.rejectionReason!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.errorBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Rejection note: ${request.rejectionReason}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.error,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
