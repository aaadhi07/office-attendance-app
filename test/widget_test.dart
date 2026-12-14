import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rebs_hrms/app.dart';
import 'package:rebs_hrms/application/providers.dart';
import 'package:rebs_hrms/application/reviewer_controller.dart';
import 'package:rebs_hrms/core/utils/date_time_utils.dart';
import 'package:rebs_hrms/data/local/app_database.dart';
import 'package:rebs_hrms/data/remote/hrms_api_client.dart';
import 'package:rebs_hrms/data/repositories/hrms_repository.dart';
import 'package:rebs_hrms/domain/models/attendance.dart';
import 'package:rebs_hrms/domain/models/employee.dart';
import 'package:rebs_hrms/domain/models/leave.dart';

class _InMemoryAppDatabase implements AppDatabase {
  EmployeeProfile? _employee;
  LeaveBalance? _leaveBalance;
  final Map<String, AttendanceRecord> _records = {};
  final List<AttendanceEvent> _outbox = [];
  final List<LeaveRequest> _leaves = [];
  int _nextSeq = 1;

  @override
  Future<void> clearAllData() async {
    _employee = null;
    _leaveBalance = null;
    _records.clear();
    _outbox.clear();
    _leaves.clear();
  }

  @override
  Future<void> clearRejectedEvents() async {
    _outbox.removeWhere((e) => e.syncState == AttendanceSyncState.rejected);
  }

  @override
  Future<void> close() async {}

  @override
  Future<AttendanceEvent> enqueueAttendanceEvent(AttendanceEvent event) async {
    final stored = event.copyWith(localSeq: _nextSeq++);
    _outbox.add(stored);
    return stored;
  }

  @override
  Future<List<AttendanceRecord>> getAttendanceRecords() async {
    final list = _records.values.toList()
      ..sort((a, b) => b.workDate.compareTo(a.workDate));
    return list;
  }

  @override
  Future<EmployeeProfile?> getEmployeeProfile() async => _employee;

  @override
  Future<LeaveBalance?> getLeaveBalance() async => _leaveBalance;

  @override
  Future<List<LeaveRequest>> getLeaveRequests() async => List.of(_leaves);

  @override
  Future<List<AttendanceEvent>> getOutboxEvents({
    AttendanceSyncState? syncState,
  }) async {
    if (syncState == null) return List.of(_outbox);
    return _outbox.where((e) => e.syncState == syncState).toList();
  }

  @override
  Future<void> markEventAttemptFailed({
    required String clientEventId,
    required String errorMessage,
  }) async {
    final idx = _outbox.indexWhere((e) => e.clientEventId == clientEventId);
    if (idx != -1) {
      _outbox[idx] = _outbox[idx].copyWith(
        attemptCount: _outbox[idx].attemptCount + 1,
        lastError: errorMessage,
      );
    }
  }

  @override
  Future<void> markEventRejected({
    required String clientEventId,
    required String rejectionReason,
  }) async {
    final idx = _outbox.indexWhere((e) => e.clientEventId == clientEventId);
    if (idx != -1) {
      _outbox[idx] = _outbox[idx].copyWith(
        syncState: AttendanceSyncState.rejected,
        attemptCount: _outbox[idx].attemptCount + 1,
        rejectionReason: rejectionReason,
        lastError: rejectionReason,
      );
    }
  }

  @override
  Future<void> markEventSynced({
    required String clientEventId,
    required DateTime syncedAt,
  }) async {
    final idx = _outbox.indexWhere((e) => e.clientEventId == clientEventId);
    if (idx != -1) {
      _outbox[idx] = _outbox[idx].copyWith(
        syncState: AttendanceSyncState.synced,
        clearLastError: true,
        syncedAt: syncedAt,
      );
    }
  }

  @override
  Future<void> replaceAttendanceRecordsForMonth({
    required String monthPrefix,
    required List<AttendanceRecord> records,
  }) async {
    _records.removeWhere((k, _) => k.startsWith(monthPrefix));
    for (final r in records) {
      _records[r.workDate] = r;
    }
  }

  @override
  Future<void> replaceLeaveRequests(List<LeaveRequest> requests) async {
    _leaves
      ..clear()
      ..addAll(requests);
  }

  @override
  Future<void> saveEmployeeProfile(EmployeeProfile profile) async {
    _employee = profile;
  }

  @override
  Future<void> saveLeaveBalance(LeaveBalance balance) async {
    _leaveBalance = balance;
  }

  @override
  Future<void> upsertAttendanceRecord(AttendanceRecord record) async {
    _records[record.workDate] = record;
  }

  @override
  Future<void> upsertLeaveRequest(LeaveRequest request) async {
    _leaves.removeWhere((r) => r.id == request.id);
    _leaves.insert(0, request);
  }
}

void main() {
  testWidgets('displays loading state while initial workspace fetch is pending', (
    tester,
  ) async {
    final db = _InMemoryAppDatabase();
    final completer = Completer<http.Response>();

    final apiClient = HrmsApiClient(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient((_) => completer.future),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(apiClient),
          effectiveOnlineProvider.overrideWithValue(true),
        ],
        child: const RebsHrmsApp(),
      ),
    );

    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Loading employee workspace...'), findsOneWidget);

    completer.complete(
      http.Response(
        jsonEncode({'code': 'SERVER_ERROR', 'message': 'Done'}),
        500,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('displays error state with retry action when cold start fails', (
    tester,
  ) async {
    final db = _InMemoryAppDatabase();

    final apiClient = HrmsApiClient(
      baseUrl: 'http://localhost:8080',
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'code': 'INTERNAL_SERVER_ERROR',
            'message': 'Simulated backend outage.',
          }),
          500,
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(apiClient),
          effectiveOnlineProvider.overrideWithValue(true),
        ],
        child: const RebsHrmsApp(),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Unable to Load Workspace'), findsOneWidget);
    expect(find.text('Simulated backend outage.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets(
    'displays pending-sync banner and Pending Sync badge for offline attendance',
    (tester) async {
      final db = _InMemoryAppDatabase();
      final now = DateTime.now().toUtc();
      final todayIso = CompanyTimeUtils.toCompanyIsoDate(
        now,
        HrmsRepository.fallbackEmployee.timezone.offsetMinutes,
      );

      await db.saveEmployeeProfile(HrmsRepository.fallbackEmployee);
      await db.saveLeaveBalance(HrmsRepository.fallbackLeaveBalance);
      await db.enqueueAttendanceEvent(
        AttendanceEvent(
          clientEventId: 'pending-evt-1',
          employeeId: 'EMP-1042',
          type: AttendanceEventType.checkIn,
          workDate: todayIso,
          occurredAt: now,
          latitude: 12.9716,
          longitude: 77.5945,
          syncState: AttendanceSyncState.pendingSync,
          createdAt: now,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            effectiveOnlineProvider.overrideWithValue(false),
          ],
          child: const RebsHrmsApp(),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.textContaining('1 pending attendance event(s) saved locally'),
        findsOneWidget,
      );
      expect(find.text('Pending Sync'), findsWidgets);
      expect(find.text('Checked In'), findsOneWidget);
    },
  );
}
