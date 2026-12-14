import 'package:flutter_test/flutter_test.dart';
import 'package:rebs_hrms/core/utils/geo_utils.dart';
import 'package:rebs_hrms/domain/models/attendance.dart';
import 'package:rebs_hrms/domain/models/employee.dart';
import 'package:rebs_hrms/domain/models/location.dart';
import 'package:rebs_hrms/domain/services/attendance_rules.dart';

void main() {
  const office = OfficeConfig(
    name: 'REBS HQ',
    latitude: 12.9715987,
    longitude: 77.5945627,
    radiusMeters: 200,
  );

  const insideCoord = GeoCoordinate(
    latitude: 12.97170,
    longitude: 77.59460,
  );

  // ~450m north of office
  const outsideCoord = GeoCoordinate(
    latitude: 12.97565,
    longitude: 77.59456,
  );

  group('AttendanceRules', () {
    test('check-out without check-in is rejected', () {
      final result = AttendanceRules.validateAction(
        type: AttendanceEventType.checkOut,
        todayStatus: TodayAttendanceStatus.notCheckedIn,
        coordinate: insideCoord,
        office: office,
      );

      expect(result.isValid, isFalse);
      expect(result.errorMessage, contains('after checking in'));
    });

    test('second check-in on the same working day is rejected', () {
      final result = AttendanceRules.validateAction(
        type: AttendanceEventType.checkIn,
        todayStatus: TodayAttendanceStatus.checkedIn,
        coordinate: insideCoord,
        office: office,
      );

      expect(result.isValid, isFalse);
      expect(result.errorMessage, contains('already checked in'));
    });

    test('check-in outside 200m geofence is rejected with distance', () {
      final distance = GeoUtils.distanceInMeters(
        lat1: outsideCoord.latitude,
        lng1: outsideCoord.longitude,
        lat2: office.latitude,
        lng2: office.longitude,
      );
      expect(distance, greaterThan(200));

      final result = AttendanceRules.validateAction(
        type: AttendanceEventType.checkIn,
        todayStatus: TodayAttendanceStatus.notCheckedIn,
        coordinate: outsideCoord,
        office: office,
      );

      expect(result.isValid, isFalse);
      expect(result.errorMessage, contains('Outside permitted area'));
      expect(result.errorMessage, contains('200m'));
    });

    test('check-in within 200m and subsequent check-out are valid', () {
      final checkIn = AttendanceRules.validateAction(
        type: AttendanceEventType.checkIn,
        todayStatus: TodayAttendanceStatus.notCheckedIn,
        coordinate: insideCoord,
        office: office,
      );
      expect(checkIn.isValid, isTrue);

      final checkOut = AttendanceRules.validateAction(
        type: AttendanceEventType.checkOut,
        todayStatus: TodayAttendanceStatus.checkedIn,
        coordinate: insideCoord,
        office: office,
      );
      expect(checkOut.isValid, isTrue);
    });

    test('computeTodayState distinguishes pendingSync, synced, and rejected', () {
      const workDate = '2026-12-14';
      final now = DateTime.utc(2026, 12, 14, 4, 0);

      // Rejected event should not falsely mark user as checked in
      final rejectedOnly = AttendanceRules.computeTodayState(
        todayWorkDate: workDate,
        cachedRecords: const [],
        outboxEvents: [
          AttendanceEvent(
            localSeq: 1,
            clientEventId: 'evt-rej',
            employeeId: 'EMP-1042',
            type: AttendanceEventType.checkIn,
            workDate: workDate,
            occurredAt: now,
            latitude: office.latitude,
            longitude: office.longitude,
            syncState: AttendanceSyncState.rejected,
            rejectionReason: 'Attendance already exists',
            createdAt: now,
          ),
        ],
      );
      expect(rejectedOnly.status, TodayAttendanceStatus.notCheckedIn);
      expect(rejectedOnly.syncState, AttendanceSyncState.rejected);
      expect(rejectedOnly.latestRejectionMessage, 'Attendance already exists');

      // Pending event updates today status to checkedIn with pendingSync
      final pending = AttendanceRules.computeTodayState(
        todayWorkDate: workDate,
        cachedRecords: const [],
        outboxEvents: [
          AttendanceEvent(
            localSeq: 2,
            clientEventId: 'evt-pend',
            employeeId: 'EMP-1042',
            type: AttendanceEventType.checkIn,
            workDate: workDate,
            occurredAt: now,
            latitude: office.latitude,
            longitude: office.longitude,
            syncState: AttendanceSyncState.pendingSync,
            createdAt: now,
          ),
        ],
      );
      expect(pending.status, TodayAttendanceStatus.checkedIn);
      expect(pending.syncState, AttendanceSyncState.pendingSync);
    });
  });
}
