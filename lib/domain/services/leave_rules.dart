import '../../core/utils/date_time_utils.dart';
import '../models/leave.dart';

class LeaveValidationResult {
  const LeaveValidationResult.valid({required this.requestedDays})
      : isValid = true,
        errorMessage = null;

  const LeaveValidationResult.invalid(this.errorMessage)
      : isValid = false,
        requestedDays = 0;

  final bool isValid;
  final int requestedDays;
  final String? errorMessage;
}

/// Pure business rules for leave application validation.
class LeaveRules {
  LeaveRules._();

  static const int minReasonNonWhitespaceChars = 10;

  /// Counts all calendar days inclusively (`endDate - startDate + 1`).
  /// Weekends and holidays are ignored per assignment specification.
  static int calculateCalendarDays({
    required String startDate,
    required String endDate,
  }) {
    final start = CompanyTimeUtils.parseIsoDate(startDate);
    final end = CompanyTimeUtils.parseIsoDate(endDate);
    return end.difference(start).inDays + 1;
  }

  static int countNonWhitespace(String text) {
    return text.replaceAll(RegExp(r'\s+'), '').length;
  }

  static bool rangesOverlap({
    required String aStart,
    required String aEnd,
    required String bStart,
    required String bEnd,
  }) {
    return aStart.compareTo(bEnd) <= 0 && bStart.compareTo(aEnd) <= 0;
  }

  /// Validates [input] against [companyTodayIsoDate], [balance], and
  /// [existingRequests].
  static LeaveValidationResult validate({
    required LeaveSubmissionInput input,
    required String companyTodayIsoDate,
    required LeaveBalance balance,
    required List<LeaveRequest> existingRequests,
  }) {
    if (input.startDate.compareTo(companyTodayIsoDate) < 0) {
      return LeaveValidationResult.invalid(
        'Start date (${input.startDate}) cannot be before today ($companyTodayIsoDate).',
      );
    }

    if (input.endDate.compareTo(input.startDate) < 0) {
      return const LeaveValidationResult.invalid(
        'End date cannot be before start date.',
      );
    }

    final nonWs = countNonWhitespace(input.reason);
    if (nonWs < minReasonNonWhitespaceChars) {
      return LeaveValidationResult.invalid(
        'Reason must contain at least $minReasonNonWhitespaceChars non-whitespace characters '
        '(currently $nonWs).',
      );
    }

    final requestedDays = calculateCalendarDays(
      startDate: input.startDate,
      endDate: input.endDate,
    );

    final available = balance.availableFor(input.leaveType);
    if (requestedDays > available) {
      return LeaveValidationResult.invalid(
        'Requested $requestedDays day(s) exceeds available ${input.leaveType.label} '
        'balance ($available day(s)).',
      );
    }

    for (final existing in existingRequests) {
      if (existing.status != LeaveStatus.pending &&
          existing.status != LeaveStatus.approved) {
        continue;
      }
      if (rangesOverlap(
        aStart: input.startDate,
        aEnd: input.endDate,
        bStart: existing.startDate,
        bEnd: existing.endDate,
      )) {
        return LeaveValidationResult.invalid(
          'Selected dates overlap with an existing ${existing.status.label} '
          'leave request (${existing.startDate} to ${existing.endDate}).',
        );
      }
    }

    return LeaveValidationResult.valid(requestedDays: requestedDays);
  }
}
