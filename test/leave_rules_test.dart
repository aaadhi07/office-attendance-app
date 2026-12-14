import 'package:flutter_test/flutter_test.dart';
import 'package:rebs_hrms/domain/models/leave.dart';
import 'package:rebs_hrms/domain/services/leave_rules.dart';

void main() {
  const balance = LeaveBalance(
    employeeId: 'EMP-1042',
    casual: LeaveBalanceBucket(total: 12, used: 2, pending: 2, available: 8),
    sick: LeaveBalanceBucket(total: 8, used: 1, pending: 0, available: 7),
    totalAvailable: 15,
  );

  final existingRequests = [
    LeaveRequest(
      id: 'leave-1',
      employeeId: 'EMP-1042',
      leaveType: LeaveType.casual,
      startDate: '2026-12-20',
      endDate: '2026-12-22',
      days: 3,
      reason: 'Family function out of town.',
      status: LeaveStatus.pending,
      createdAt: DateTime.utc(2026, 12, 10),
    ),
    LeaveRequest(
      id: 'leave-2',
      employeeId: 'EMP-1042',
      leaveType: LeaveType.sick,
      startDate: '2026-12-25',
      endDate: '2026-12-26',
      days: 2,
      reason: 'Scheduled dental surgery recovery.',
      status: LeaveStatus.approved,
      createdAt: DateTime.utc(2026, 12, 11),
    ),
    LeaveRequest(
      id: 'leave-3',
      employeeId: 'EMP-1042',
      leaveType: LeaveType.casual,
      startDate: '2026-12-28',
      endDate: '2026-12-29',
      days: 2,
      reason: 'Previously rejected request.',
      status: LeaveStatus.rejected,
      createdAt: DateTime.utc(2026, 12, 12),
    ),
  ];

  group('LeaveRules', () {
    test('rejects dates overlapping an existing Pending leave request', () {
      final res = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.casual,
          startDate: '2026-12-19',
          endDate: '2026-12-20',
          reason: 'Attending an urgent family event.',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );

      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('overlap'));
      expect(res.errorMessage, contains('Pending'));
    });

    test('rejects dates overlapping an existing Approved leave request', () {
      final res = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.sick,
          startDate: '2026-12-26',
          endDate: '2026-12-27',
          reason: 'Follow-up medical appointment.',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );

      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('overlap'));
      expect(res.errorMessage, contains('Approved'));
    });

    test('allows dates overlapping only a Rejected request', () {
      final res = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.casual,
          startDate: '2026-12-28',
          endDate: '2026-12-29',
          reason: 'Resubmitting leave with updated coverage plan.',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );

      expect(res.isValid, isTrue);
      expect(res.requestedDays, 2);
    });

    test('rejects reason with fewer than 10 non-whitespace characters', () {
      final res = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.casual,
          startDate: '2026-12-15',
          endDate: '2026-12-15',
          reason: '   short   msg  ',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );

      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('10 non-whitespace'));
    });

    test('rejects start date before current company date and end before start', () {
      final pastStart = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.casual,
          startDate: '2026-12-13',
          endDate: '2026-12-14',
          reason: 'Valid long enough reason text.',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );
      expect(pastStart.isValid, isFalse);
      expect(pastStart.errorMessage, contains('cannot be before today'));

      final endBeforeStart = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.casual,
          startDate: '2026-12-16',
          endDate: '2026-12-15',
          reason: 'Valid long enough reason text.',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );
      expect(endBeforeStart.isValid, isFalse);
      expect(endBeforeStart.errorMessage, contains('End date cannot be before start'));
    });

    test('rejects requested calendar days exceeding available balance', () {
      final res = LeaveRules.validate(
        input: const LeaveSubmissionInput(
          leaveType: LeaveType.sick,
          startDate: '2027-01-01',
          endDate: '2027-01-10',
          reason: 'Extended recovery period after surgery.',
        ),
        companyTodayIsoDate: '2026-12-14',
        balance: balance,
        existingRequests: existingRequests,
      );

      expect(res.isValid, isFalse);
      expect(res.errorMessage, contains('exceeds available'));
    });
  });
}
