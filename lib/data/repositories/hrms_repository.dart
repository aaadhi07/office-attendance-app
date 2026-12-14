import 'package:uuid/uuid.dart';

import '../../core/utils/date_time_utils.dart';
import '../../domain/models/attendance.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/leave.dart';
import '../../domain/models/location.dart';
import '../../domain/services/attendance_rules.dart';
import '../../domain/services/leave_rules.dart';
import '../local/app_database.dart';
import '../remote/hrms_api_client.dart';

class WorkspaceSnapshot {
  const WorkspaceSnapshot({
    required this.employee,
    required this.attendanceRecords,
    required this.outboxEvents,
    required this.leaveBalance,
    required this.leaveRequests,
    required this.isFromCacheOnly,
    this.syncError,
  });

  final EmployeeProfile employee;
  final List<AttendanceRecord> attendanceRecords;
  final List<AttendanceEvent> outboxEvents;
  final LeaveBalance leaveBalance;
  final List<LeaveRequest> leaveRequests;
  final bool isFromCacheOnly;
  final String? syncError;
}

/// Coordinates local SQLite persistence, remote HTTP API calls, and ordered
/// idempotent outbox synchronization.
class HrmsRepository {
  HrmsRepository({
    required AppDatabase database,
    required HrmsApiClient apiClient,
    Uuid? uuid,
    DateTime Function()? clock,
  })  : _db = database,
        _api = apiClient,
        _uuid = uuid ?? const Uuid(),
        _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final HrmsApiClient _api;
  final Uuid _uuid;
  final DateTime Function() _clock;

  bool _syncInFlight = false;

  /// Fallback preconfigured profile used if the very first launch occurs offline
  /// before `/employee/me` has ever been fetched.
  static const EmployeeProfile fallbackEmployee = EmployeeProfile(
    employeeId: 'EMP-1042',
    name: 'Adhithyan C U',
    department: 'Product Engineering',
    role: 'Flutter Developer',
    email: 'aarav.mehta@rebs.io',
    office: OfficeConfig(
      name: 'REBS HQ — Bengaluru',
      latitude: 12.9715987,
      longitude: 77.5945627,
      radiusMeters: 200,
    ),
    timezone: CompanyTimezone(ianaName: 'Asia/Kolkata', offsetMinutes: 330),
  );

  static const LeaveBalance fallbackLeaveBalance = LeaveBalance(
    employeeId: 'EMP-1042',
    casual: LeaveBalanceBucket(total: 12, used: 0, pending: 0, available: 12),
    sick: LeaveBalanceBucket(total: 8, used: 0, pending: 0, available: 8),
    totalAvailable: 20,
  );

  Future<WorkspaceSnapshot?> loadCachedSnapshot() async {
    final employee = await _db.getEmployeeProfile();
    final attendance = await _db.getAttendanceRecords();
    final outbox = await _db.getOutboxEvents();
    final balance = await _db.getLeaveBalance();
    final leaves = await _db.getLeaveRequests();

    if (employee == null &&
        attendance.isEmpty &&
        outbox.isEmpty &&
        balance == null &&
        leaves.isEmpty) {
      return null;
    }

    return WorkspaceSnapshot(
      employee: employee ?? fallbackEmployee,
      attendanceRecords: attendance,
      outboxEvents: outbox,
      leaveBalance: balance ?? fallbackLeaveBalance,
      leaveRequests: leaves,
      isFromCacheOnly: true,
    );
  }

  /// Fetches fresh data from the mock API and updates SQLite caches.
  /// If [isOnline] is false, returns the cached snapshot without network calls.
  Future<WorkspaceSnapshot> refreshWorkspace({
    required bool isOnline,
  }) async {
    if (!isOnline) {
      final cached = await loadCachedSnapshot();
      if (cached != null) return cached;
      return WorkspaceSnapshot(
        employee: fallbackEmployee,
        attendanceRecords: const [],
        outboxEvents: await _db.getOutboxEvents(),
        leaveBalance: fallbackLeaveBalance,
        leaveRequests: const [],
        isFromCacheOnly: true,
      );
    }

    final employee = await _api.fetchEmployeeMe();
    await _db.saveEmployeeProfile(employee);

    final now = _clock().toUtc();
    final monthStr = CompanyTimeUtils.toCompanyIsoDate(
      now,
      employee.timezone.offsetMinutes,
    ).substring(0, 7);

    final results = await Future.wait([
      _api.fetchAttendance(month: monthStr),
      _api.fetchLeaveBalance(),
      _api.fetchLeaveRequests(),
    ]);

    final attendance = results[0] as List<AttendanceRecord>;
    final balance = results[1] as LeaveBalance;
    final leaves = results[2] as List<LeaveRequest>;

    await _db.replaceAttendanceRecordsForMonth(
      monthPrefix: monthStr,
      records: attendance,
    );
    await _db.saveLeaveBalance(balance);
    await _db.replaceLeaveRequests(leaves);

    final outbox = await _db.getOutboxEvents();
    return WorkspaceSnapshot(
      employee: employee,
      attendanceRecords: await _db.getAttendanceRecords(),
      outboxEvents: outbox,
      leaveBalance: balance,
      leaveRequests: leaves,
      isFromCacheOnly: false,
    );
  }

  /// Validates and records a check-in or check-out locally first (outbox),
  /// then immediately attempts synchronization if [isOnline] is true.
  Future<({AttendanceEvent event, SyncBatchResult? syncResult})>
      recordAttendanceAction({
    required AttendanceEventType type,
    required EmployeeProfile employee,
    required GeoCoordinate coordinate,
    required bool isOnline,
  }) async {
    final now = _clock().toUtc();
    final workDate = CompanyTimeUtils.toCompanyIsoDate(
      now,
      employee.timezone.offsetMinutes,
    );

    final cachedRecords = await _db.getAttendanceRecords();
    final outbox = await _db.getOutboxEvents();
    final todayState = AttendanceRules.computeTodayState(
      todayWorkDate: workDate,
      cachedRecords: cachedRecords,
      outboxEvents: outbox,
    );

    final validation = AttendanceRules.validateAction(
      type: type,
      todayStatus: todayState.status,
      coordinate: coordinate,
      office: employee.office,
    );

    if (!validation.isValid) {
      throw StateError(validation.errorMessage ?? 'Invalid attendance action.');
    }

    // Persist locally with a deterministic client-generated idempotency key
    // BEFORE attempting any network call.
    final pendingEvent = await _db.enqueueAttendanceEvent(
      AttendanceEvent(
        clientEventId: _uuid.v4(),
        employeeId: employee.employeeId,
        type: type,
        workDate: workDate,
        occurredAt: now,
        latitude: coordinate.latitude,
        longitude: coordinate.longitude,
        syncState: AttendanceSyncState.pendingSync,
        createdAt: now,
      ),
    );

    if (!isOnline) {
      return (event: pendingEvent, syncResult: null);
    }

    final syncResult = await syncPendingEvents(isOnline: isOnline);
    return (event: pendingEvent, syncResult: syncResult);
  }

  /// Synchronizes all `pendingSync` outbox events in strict FIFO (`localSeq`)
  /// order. Halts immediately on transient errors (timeouts, network drops,
  /// 5xx) to preserve check-in/check-out ordering; marks business conflicts
  /// (409/422/400) as `rejected` with the server's explanation.
  Future<SyncBatchResult> syncPendingEvents({required bool isOnline}) async {
    if (!isOnline) {
      final pending = await _db.getOutboxEvents(
        syncState: AttendanceSyncState.pendingSync,
      );
      return SyncBatchResult(
        remainingPendingCount: pending.length,
        stoppedOnTransientError: 'Device is offline.',
      );
    }

    if (_syncInFlight) {
      final pending = await _db.getOutboxEvents(
        syncState: AttendanceSyncState.pendingSync,
      );
      return SyncBatchResult(remainingPendingCount: pending.length);
    }

    _syncInFlight = true;
    try {
      final pendingQueue = await _db.getOutboxEvents(
        syncState: AttendanceSyncState.pendingSync,
      );

      var syncedCount = 0;
      var rejectedCount = 0;
      String? transientError;

      for (final event in pendingQueue) {
        try {
          final response = await _api.submitAttendanceEvent(event);
          await _db.upsertAttendanceRecord(
            response.record.copyWith(syncState: AttendanceSyncState.synced),
          );
          await _db.markEventSynced(
            clientEventId: event.clientEventId,
            syncedAt: _clock().toUtc(),
          );
          syncedCount++;
        } on ApiException catch (e) {
          if (e.isTransient) {
            // Preserve strict FIFO ordering: do NOT send later events (like
            // check_out) while an earlier event (like check_in) has not been
            // confirmed. Keep the same clientEventId for safe idempotent retry.
            await _db.markEventAttemptFailed(
              clientEventId: event.clientEventId,
              errorMessage: e.message,
            );
            transientError = e.message;
            break;
          } else {
            // Permanent business rejection (e.g., 409 duplicate attendance,
            // 422 outside geofence, 409 check-in required).
            await _db.markEventRejected(
              clientEventId: event.clientEventId,
              rejectionReason: e.message,
            );
            rejectedCount++;
          }
        }
      }

      final remaining = await _db.getOutboxEvents(
        syncState: AttendanceSyncState.pendingSync,
      );
      return SyncBatchResult(
        syncedCount: syncedCount,
        rejectedCount: rejectedCount,
        remainingPendingCount: remaining.length,
        stoppedOnTransientError: transientError,
      );
    } finally {
      _syncInFlight = false;
    }
  }

  /// Validates locally and submits a leave request online. Server validation
  /// errors are surfaced even when local validation passes.
  Future<LeaveSubmissionResponse> applyForLeave({
    required EmployeeProfile employee,
    required LeaveSubmissionInput input,
    required LeaveBalance currentBalance,
    required List<LeaveRequest> existingRequests,
    required bool isOnline,
  }) async {
    if (!isOnline) {
      throw const ApiException(
        message: 'Leave application requires an active internet connection.',
        isNetworkError: true,
      );
    }

    final todayIso = CompanyTimeUtils.toCompanyIsoDate(
      _clock().toUtc(),
      employee.timezone.offsetMinutes,
    );

    final validation = LeaveRules.validate(
      input: input,
      companyTodayIsoDate: todayIso,
      balance: currentBalance,
      existingRequests: existingRequests,
    );

    if (!validation.isValid) {
      throw ApiException(
        statusCode: 422,
        code: 'LOCAL_VALIDATION_FAILED',
        message: validation.errorMessage ?? 'Invalid leave request.',
      );
    }

    final response = await _api.submitLeaveRequest(
      clientRequestId: _uuid.v4(),
      employeeId: employee.employeeId,
      input: input,
    );

    await _db.upsertLeaveRequest(response.request);
    await _db.saveLeaveBalance(response.balance);
    return response;
  }

  Future<List<AttendanceEvent>> getOutboxEvents() => _db.getOutboxEvents();

  Future<void> clearRejectedEvents() => _db.clearRejectedEvents();

  Future<void> clearLocalCache() => _db.clearAllData();
}
