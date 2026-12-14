import '../../core/utils/geo_utils.dart';
import '../models/attendance.dart';
import '../models/employee.dart';
import '../models/location.dart';

class AttendanceValidationResult {
  const AttendanceValidationResult.valid({required this.distanceMeters})
      : isValid = true,
        errorMessage = null;

  const AttendanceValidationResult.invalid({
    required this.errorMessage,
    this.distanceMeters,
  }) : isValid = false;

  final bool isValid;
  final String? errorMessage;
  final double? distanceMeters;
}

class EffectiveTodayAttendance {
  const EffectiveTodayAttendance({
    required this.workDate,
    required this.status,
    this.checkInAt,
    this.checkOutAt,
    this.syncState,
    this.latestRejectionMessage,
    this.hasPendingEvents = false,
  });

  final String workDate;
  final TodayAttendanceStatus status;
  final DateTime? checkInAt;
  final DateTime? checkOutAt;
  final AttendanceSyncState? syncState;
  final String? latestRejectionMessage;
  final bool hasPendingEvents;

  Duration? elapsed(DateTime now) {
    final start = checkInAt;
    if (start == null) return null;
    final end = checkOutAt ?? now;
    final diff = end.difference(start);
    return diff.isNegative ? Duration.zero : diff;
  }
}

/// Pure business rules for attendance check-in/check-out and local+remote projection.
class AttendanceRules {
  AttendanceRules._();

  /// Computes today's effective attendance state by projecting active local
  /// `pendingSync` events on top of cached server records.
  ///
  /// Rejected local events do NOT count as valid check-in/check-out actions,
  /// ensuring the employee isn't falsely shown as checked in if the server
  /// rejected an event (while surfacing [latestRejectionMessage]).
  static EffectiveTodayAttendance computeTodayState({
    required String todayWorkDate,
    required List<AttendanceRecord> cachedRecords,
    required List<AttendanceEvent> outboxEvents,
  }) {
    final serverToday = cachedRecords
        .where((r) => r.workDate == todayWorkDate)
        .cast<AttendanceRecord?>()
        .firstWhere((_) => true, orElse: () => null);

    DateTime? checkInAt = serverToday?.checkInAt;
    DateTime? checkOutAt = serverToday?.checkOutAt;

    final todayEvents = outboxEvents
        .where((e) => e.workDate == todayWorkDate)
        .toList()
      ..sort((a, b) => (a.localSeq ?? 0).compareTo(b.localSeq ?? 0));

    var hasPending = false;
    String? latestRejection;

    for (final event in todayEvents) {
      if (event.syncState == AttendanceSyncState.pendingSync) {
        hasPending = true;
        if (event.type == AttendanceEventType.checkIn && checkInAt == null) {
          checkInAt = event.occurredAt;
        } else if (event.type == AttendanceEventType.checkOut &&
            checkInAt != null &&
            checkOutAt == null) {
          checkOutAt = event.occurredAt;
        }
      } else if (event.syncState == AttendanceSyncState.rejected) {
        latestRejection = event.rejectionReason ?? 'Rejected by server.';
      }
    }

    final TodayAttendanceStatus status;
    if (checkOutAt != null) {
      status = TodayAttendanceStatus.checkedOut;
    } else if (checkInAt != null) {
      status = TodayAttendanceStatus.checkedIn;
    } else {
      status = TodayAttendanceStatus.notCheckedIn;
    }

    AttendanceSyncState? syncState;
    if (hasPending) {
      syncState = AttendanceSyncState.pendingSync;
    } else if (serverToday != null) {
      syncState = AttendanceSyncState.synced;
    } else if (latestRejection != null) {
      syncState = AttendanceSyncState.rejected;
    }

    return EffectiveTodayAttendance(
      workDate: todayWorkDate,
      status: status,
      checkInAt: checkInAt,
      checkOutAt: checkOutAt,
      syncState: syncState,
      latestRejectionMessage: latestRejection,
      hasPendingEvents: hasPending,
    );
  }

  /// Merges cached server records with local pending/rejected events for display
  /// in the attendance history list, sorted newest-first by `workDate`.
  static List<AttendanceRecord> mergeHistoryRecords({
    required List<AttendanceRecord> cachedRecords,
    required List<AttendanceEvent> outboxEvents,
  }) {
    final byDate = <String, AttendanceRecord>{
      for (final r in cachedRecords) r.workDate: r,
    };

    final pendingAndRejected = outboxEvents
        .where((e) => e.syncState != AttendanceSyncState.synced)
        .toList()
      ..sort((a, b) => (a.localSeq ?? 0).compareTo(b.localSeq ?? 0));

    for (final event in pendingAndRejected) {
      final existing = byDate[event.workDate];
      if (event.syncState == AttendanceSyncState.pendingSync) {
        if (existing == null && event.type == AttendanceEventType.checkIn) {
          byDate[event.workDate] = AttendanceRecord(
            id: 'local-${event.clientEventId}',
            employeeId: event.employeeId,
            workDate: event.workDate,
            checkInAt: event.occurredAt,
            checkInLat: event.latitude,
            checkInLng: event.longitude,
            checkInEventId: event.clientEventId,
            syncState: AttendanceSyncState.pendingSync,
          );
        } else if (existing != null) {
          byDate[event.workDate] = existing.copyWith(
            checkInAt: event.type == AttendanceEventType.checkIn
                ? (existing.checkInAt ?? event.occurredAt)
                : existing.checkInAt,
            checkOutAt: event.type == AttendanceEventType.checkOut
                ? (existing.checkOutAt ?? event.occurredAt)
                : existing.checkOutAt,
            checkOutEventId: event.type == AttendanceEventType.checkOut
                ? event.clientEventId
                : existing.checkOutEventId,
            syncState: AttendanceSyncState.pendingSync,
          );
        }
      } else if (event.syncState == AttendanceSyncState.rejected && existing == null) {
        byDate[event.workDate] = AttendanceRecord(
          id: 'rejected-${event.clientEventId}',
          employeeId: event.employeeId,
          workDate: event.workDate,
          checkInAt: event.type == AttendanceEventType.checkIn ? event.occurredAt : null,
          checkOutAt: event.type == AttendanceEventType.checkOut ? event.occurredAt : null,
          syncState: AttendanceSyncState.rejected,
          rejectionReason: event.rejectionReason,
        );
      }
    }

    final merged = byDate.values.toList()
      ..sort((a, b) => b.workDate.compareTo(a.workDate));
    return merged;
  }

  /// Validates whether [type] can be performed given [todayState], [coordinate],
  /// and [office] geofence configuration.
  static AttendanceValidationResult validateAction({
    required AttendanceEventType type,
    required TodayAttendanceStatus todayStatus,
    required GeoCoordinate coordinate,
    required OfficeConfig office,
  }) {
    if (type == AttendanceEventType.checkIn) {
      if (todayStatus == TodayAttendanceStatus.checkedIn) {
        return const AttendanceValidationResult.invalid(
          errorMessage: 'You have already checked in today.',
        );
      }
      if (todayStatus == TodayAttendanceStatus.checkedOut) {
        return const AttendanceValidationResult.invalid(
          errorMessage: 'Attendance for today is already completed (1 session per day).',
        );
      }
    } else {
      if (todayStatus == TodayAttendanceStatus.notCheckedIn) {
        return const AttendanceValidationResult.invalid(
          errorMessage: 'Check-out is only permitted after checking in.',
        );
      }
      if (todayStatus == TodayAttendanceStatus.checkedOut) {
        return const AttendanceValidationResult.invalid(
          errorMessage: 'You have already checked out today.',
        );
      }
    }

    final distanceMeters = GeoUtils.distanceInMeters(
      lat1: coordinate.latitude,
      lng1: coordinate.longitude,
      lat2: office.latitude,
      lng2: office.longitude,
    );

    if (distanceMeters > office.radiusMeters) {
      final roundedDist = distanceMeters.round();
      final roundedLimit = office.radiusMeters.round();
      return AttendanceValidationResult.invalid(
        distanceMeters: distanceMeters,
        errorMessage:
            'Outside permitted area: you are ${roundedDist}m from ${office.name}. '
            'Check-in/out is only allowed within ${roundedLimit}m.',
      );
    }

    return AttendanceValidationResult.valid(distanceMeters: distanceMeters);
  }
}
