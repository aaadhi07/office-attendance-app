import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:rebs_hrms/data/local/app_database.dart';
import 'package:rebs_hrms/data/remote/hrms_api_client.dart';
import 'package:rebs_hrms/data/repositories/hrms_repository.dart';
import 'package:rebs_hrms/domain/models/attendance.dart';
import 'package:rebs_hrms/domain/models/location.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late String dbPath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('rebs_hrms_test_');
    dbPath = p.join(tempDir.path, 'test.db');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  const officeCoord = GeoCoordinate(
    latitude: 12.97160,
    longitude: 77.59456,
  );

  test(
    'pending attendance survives persistence across DB reopen and syncs in strict FIFO order',
    () async {
      var clockTime = DateTime.utc(2026, 12, 14, 3, 45);

      // Session 1: Open DB while offline, perform check-in then check-out
      var db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        customPath: dbPath,
      );
      var repo = HrmsRepository(
        database: db,
        apiClient: HrmsApiClient(
          baseUrl: 'http://localhost:8080',
          httpClient: MockClient((_) async => http.Response('{}', 500)),
        ),
        clock: () => clockTime,
      );

      final checkInRes = await repo.recordAttendanceAction(
        type: AttendanceEventType.checkIn,
        employee: HrmsRepository.fallbackEmployee,
        coordinate: officeCoord,
        isOnline: false,
      );
      clockTime = clockTime.add(const Duration(hours: 8));
      final checkOutRes = await repo.recordAttendanceAction(
        type: AttendanceEventType.checkOut,
        employee: HrmsRepository.fallbackEmployee,
        coordinate: officeCoord,
        isOnline: false,
      );

      expect(checkInRes.event.syncState, AttendanceSyncState.pendingSync);
      expect(checkOutRes.event.syncState, AttendanceSyncState.pendingSync);

      // Simulate app termination & restart by closing and reopening SQLite file
      await db.close();

      db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        customPath: dbPath,
      );
      final persistedOutbox = await db.getOutboxEvents();
      expect(persistedOutbox, hasLength(2));
      expect(persistedOutbox[0].type, AttendanceEventType.checkIn);
      expect(persistedOutbox[1].type, AttendanceEventType.checkOut);
      expect(persistedOutbox[0].syncState, AttendanceSyncState.pendingSync);
      expect(persistedOutbox[1].syncState, AttendanceSyncState.pendingSync);

      // Session 2: Sync online and verify strict check-in -> check-out order
      final sentOrder = <String>[];
      final sentEventIds = <String>[];
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentOrder.add(body['type'] as String);
        sentEventIds.add(body['clientEventId'] as String);

        return http.Response(
          jsonEncode({
            'accepted': true,
            'idempotentReplay': false,
            'record': {
              'id': 'att-2026-12-14',
              'employeeId': 'EMP-1042',
              'workDate': '2026-12-14',
              'checkInAt': '2026-12-14T03:45:00.000Z',
              'checkOutAt': body['type'] == 'check_out'
                  ? '2026-12-14T11:45:00.000Z'
                  : null,
              'syncState': 'synced',
            },
          }),
          201,
        );
      });

      repo = HrmsRepository(
        database: db,
        apiClient: HrmsApiClient(
          baseUrl: 'http://localhost:8080',
          httpClient: mockClient,
        ),
        clock: () => clockTime,
      );

      final syncResult = await repo.syncPendingEvents(isOnline: true);
      expect(syncResult.syncedCount, 2);
      expect(syncResult.remainingPendingCount, 0);
      expect(sentOrder, ['check_in', 'check_out']);
      expect(sentEventIds, [
        checkInRes.event.clientEventId,
        checkOutRes.event.clientEventId,
      ]);

      final afterSync = await db.getOutboxEvents();
      expect(
        afterSync.every((e) => e.syncState == AttendanceSyncState.synced),
        isTrue,
      );
      await db.close();
    },
  );

  test(
    'repeated submission or timeout retry does not create duplicate attendance',
    () async {
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        customPath: dbPath,
      );

      // Simulate server committing the event on first attempt then timing out,
      // then returning idempotentReplay on retry with the same clientEventId.
      final seenIdempotencyKeys = <String>{};
      var serverAttendanceCount = 0;
      var attempt = 0;

      final mockClient = MockClient((request) async {
        attempt++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final eventId = body['clientEventId'] as String;
        final headerKey = request.headers['Idempotency-Key'];
        expect(headerKey, eventId);

        final isReplay = seenIdempotencyKeys.contains(eventId);
        if (!isReplay) {
          seenIdempotencyKeys.add(eventId);
          serverAttendanceCount++;
        }

        if (attempt == 1) {
          throw TimeoutException('Simulated post-commit timeout');
        }

        return http.Response(
          jsonEncode({
            'accepted': true,
            'idempotentReplay': isReplay,
            'record': {
              'id': 'att-2026-12-14',
              'employeeId': 'EMP-1042',
              'workDate': '2026-12-14',
              'checkInAt': '2026-12-14T03:45:00.000Z',
              'syncState': 'synced',
            },
          }),
          200,
        );
      });

      final repo = HrmsRepository(
        database: db,
        apiClient: HrmsApiClient(
          baseUrl: 'http://localhost:8080',
          httpClient: mockClient,
        ),
        clock: () => DateTime.utc(2026, 12, 14, 3, 45),
      );

      // First attempt hits timeout; event must remain pendingSync locally
      final firstOutcome = await repo.recordAttendanceAction(
        type: AttendanceEventType.checkIn,
        employee: HrmsRepository.fallbackEmployee,
        coordinate: officeCoord,
        isOnline: true,
      );
      expect(firstOutcome.syncResult?.hadTransientFailure, isTrue);
      expect(firstOutcome.syncResult?.remainingPendingCount, 1);

      // Attempting a second check-in today must be rejected locally
      await expectLater(
        () => repo.recordAttendanceAction(
          type: AttendanceEventType.checkIn,
          employee: HrmsRepository.fallbackEmployee,
          coordinate: officeCoord,
          isOnline: true,
        ),
        throwsStateError,
      );

      // Retrying sync sends the exact same clientEventId and yields 0 duplicates
      final retryOutcome = await repo.syncPendingEvents(isOnline: true);
      expect(retryOutcome.syncedCount, 1);
      expect(retryOutcome.remainingPendingCount, 0);
      expect(serverAttendanceCount, 1);
      expect(seenIdempotencyKeys, hasLength(1));

      final storedRecords = await db.getAttendanceRecords();
      expect(storedRecords, hasLength(1));
      await db.close();
    },
  );

  test(
    'check-out is not sent before check-in when check-in encounters transient timeout',
    () async {
      final db = await AppDatabase.open(
        factory: databaseFactoryFfi,
        customPath: dbPath,
      );

      final sentTypes = <String>[];
      final mockClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        sentTypes.add(body['type'] as String);
        throw TimeoutException('Network stall');
      });

      var now = DateTime.utc(2026, 12, 14, 3, 45);
      final repo = HrmsRepository(
        database: db,
        apiClient: HrmsApiClient(
          baseUrl: 'http://localhost:8080',
          httpClient: mockClient,
        ),
        clock: () => now,
      );

      await repo.recordAttendanceAction(
        type: AttendanceEventType.checkIn,
        employee: HrmsRepository.fallbackEmployee,
        coordinate: officeCoord,
        isOnline: false,
      );
      now = now.add(const Duration(hours: 6));
      await repo.recordAttendanceAction(
        type: AttendanceEventType.checkOut,
        employee: HrmsRepository.fallbackEmployee,
        coordinate: officeCoord,
        isOnline: false,
      );

      final syncRes = await repo.syncPendingEvents(isOnline: true);
      expect(syncRes.hadTransientFailure, isTrue);
      expect(syncRes.remainingPendingCount, 2);
      // Only check_in was attempted; check_out stayed queued behind it
      expect(sentTypes, ['check_in']);
      await db.close();
    },
  );

  test('server 409 duplicate conflict marks event as rejected', () async {
    final db = await AppDatabase.open(
      factory: databaseFactoryFfi,
      customPath: dbPath,
    );

    final mockClient = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'code': 'ATTENDANCE_ALREADY_EXISTS',
          'message': 'Attendance already exists for 2026-12-14.',
        }),
        409,
      ),
    );

    final repo = HrmsRepository(
      database: db,
      apiClient: HrmsApiClient(
        baseUrl: 'http://localhost:8080',
        httpClient: mockClient,
      ),
      clock: () => DateTime.utc(2026, 12, 14, 3, 45),
    );

    final outcome = await repo.recordAttendanceAction(
      type: AttendanceEventType.checkIn,
      employee: HrmsRepository.fallbackEmployee,
      coordinate: officeCoord,
      isOnline: true,
    );

    expect(outcome.syncResult?.rejectedCount, 1);
    final outbox = await db.getOutboxEvents();
    expect(outbox.single.syncState, AttendanceSyncState.rejected);
    expect(outbox.single.rejectionReason, contains('already exists'));
    await db.close();
  });
}
