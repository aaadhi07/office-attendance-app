import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/workspace_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../domain/models/leave.dart';
import '../../domain/services/leave_rules.dart';
import '../widgets/record_cards.dart';
import '../widgets/state_views.dart';

class LeaveScreen extends ConsumerStatefulWidget {
  const LeaveScreen({super.key});

  @override
  ConsumerState<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends ConsumerState<LeaveScreen> {
  LeaveType _leaveType = LeaveType.casual;
  late String _startDate;
  late String _endDate;
  final _reasonController = TextEditingController();
  String? _localValidationError;
  bool _datesInitialized = false;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  void _ensureDatesInitialized(int offsetMinutes) {
    if (_datesInitialized) return;
    final todayIso = CompanyTimeUtils.toCompanyIsoDate(
      DateTime.now().toUtc(),
      offsetMinutes,
    );
    _startDate = todayIso;
    _endDate = todayIso;
    _datesInitialized = true;
  }

  Future<void> _pickDate({
    required bool isStart,
    required int offsetMinutes,
  }) async {
    final companyToday = CompanyTimeUtils.toCompanyDateOnly(
      DateTime.now().toUtc(),
      offsetMinutes,
    );
    final initial = CompanyTimeUtils.parseIsoDate(
      isStart ? _startDate : _endDate,
    );
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(companyToday) ? companyToday : initial,
      firstDate: companyToday.subtract(const Duration(days: 30)),
      lastDate: companyToday.add(const Duration(days: 365)),
    );
    if (picked == null) return;
    final iso = CompanyTimeUtils.formatIsoDate(
      DateTime.utc(picked.year, picked.month, picked.day),
    );
    setState(() {
      if (isStart) {
        _startDate = iso;
        if (_endDate.compareTo(_startDate) < 0) {
          _endDate = _startDate;
        }
      } else {
        _endDate = iso;
      }
      _localValidationError = null;
    });
  }

  Future<void> _submit() async {
    final state = ref.read(workspaceControllerProvider);
    final offset = state.employee?.timezone.offsetMinutes ?? 330;
    final todayIso = CompanyTimeUtils.toCompanyIsoDate(
      DateTime.now().toUtc(),
      offset,
    );
    final balance = state.leaveBalance;
    if (balance == null) return;

    final input = LeaveSubmissionInput(
      leaveType: _leaveType,
      startDate: _startDate,
      endDate: _endDate,
      reason: _reasonController.text,
    );

    final validation = LeaveRules.validate(
      input: input,
      companyTodayIsoDate: todayIso,
      balance: balance,
      existingRequests: state.leaveRequests,
    );

    if (!validation.isValid) {
      setState(() => _localValidationError = validation.errorMessage);
      return;
    }

    setState(() => _localValidationError = null);
    final ok = await ref
        .read(workspaceControllerProvider.notifier)
        .submitLeave(input);
    if (ok && mounted) {
      _reasonController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(workspaceControllerProvider);
    final controller = ref.read(workspaceControllerProvider.notifier);
    final offset = state.employee?.timezone.offsetMinutes ?? 330;
    _ensureDatesInitialized(offset);

    final balance = state.leaveBalance;
    final requestedDays = _endDate.compareTo(_startDate) >= 0
        ? LeaveRules.calculateCalendarDays(
            startDate: _startDate,
            endDate: _endDate,
          )
        : 0;
    final nonWsCount = LeaveRules.countNonWhitespace(_reasonController.text);

    return RefreshIndicator(
      onRefresh: controller.refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          if (balance != null)
            Row(
              children: [
                Expanded(
                  child: _BalanceCard(
                    title: 'Casual Leave',
                    bucket: balance.casual,
                    accent: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _BalanceCard(
                    title: 'Sick Leave',
                    bucket: balance.sick,
                    accent: AppColors.secondary,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Apply for Leave',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 12),
                  if (!state.isOnline) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: AppColors.warningBg,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: AppColors.warning.withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Text(
                        'Internet connection required to submit a leave application. '
                        'Previously loaded leave requests remain viewable below.',
                        style: TextStyle(
                          color: AppColors.warning,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  SegmentedButton<LeaveType>(
                    segments: LeaveType.values
                        .map(
                          (t) => ButtonSegment<LeaveType>(
                            value: t,
                            label: Text(t.label),
                          ),
                        )
                        .toList(),
                    selected: {_leaveType},
                    onSelectionChanged: (sel) {
                      setState(() {
                        _leaveType = sel.first;
                        _localValidationError = null;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: _DateSelectorField(
                          label: 'Start Date',
                          value: _startDate,
                          onTap: () =>
                              _pickDate(isStart: true, offsetMinutes: offset),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _DateSelectorField(
                          label: 'End Date',
                          value: _endDate,
                          onTap: () =>
                              _pickDate(isStart: false, offsetMinutes: offset),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Requested duration: $requestedDays calendar day(s) '
                    '(weekends & holidays counted)',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _reasonController,
                    maxLines: 3,
                    onChanged: (_) => setState(() {
                      _localValidationError = null;
                    }),
                    decoration: InputDecoration(
                      labelText: 'Reason',
                      hintText: 'Provide reason (min 10 non-whitespace chars)',
                      helperText:
                          'Non-whitespace characters: $nonWsCount / ${LeaveRules.minReasonNonWhitespaceChars} minimum',
                    ),
                  ),
                  if (_localValidationError != null) ...[
                    const SizedBox(height: 12),
                    _FormErrorBox(message: _localValidationError!),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: (!state.isOnline || state.isSubmittingLeave)
                          ? null
                          : _submit,
                      child: state.isSubmittingLeave
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Submit Leave Application'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Leave Requests (${state.leaveRequests.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 8),
          if (state.leaveRequests.isEmpty)
            const WorkspaceEmptyView(
              title: 'No leave requests found',
              subtitle: 'Submitted leave applications will appear here.',
              icon: Icons.beach_access_outlined,
            )
          else
            ...state.leaveRequests.map(
              (req) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LeaveRequestCard(request: req),
              ),
            ),
        ],
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.title,
    required this.bucket,
    required this.accent,
  });

  final String title;
  final LeaveBalanceBucket bucket;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${bucket.available} days',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Used: ${bucket.used} • Pending: ${bucket.pending} • Quota: ${bucket.total}',
              style: const TextStyle(
                fontSize: 11.5,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateSelectorField extends StatelessWidget {
  const _DateSelectorField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
        ),
        child: Text(
          value,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

class _FormErrorBox extends StatelessWidget {
  const _FormErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.errorBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Text(
        message,
        style: const TextStyle(
          color: AppColors.error,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
