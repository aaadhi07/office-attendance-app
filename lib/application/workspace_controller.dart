import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/date_time_utils.dart';
import '../data/remote/hrms_api_client.dart';
import '../data/repositories/hrms_repository.dart';
import '../domain/models/attendance.dart';
import '../domain/models/employee.dart';
import '../domain/models/leave.dart';
import '../domain/models/location.dart';
import '../domain/services/attendance_rules.dart';
import 'providers.dart';
import 'reviewer_controller.dart';

enum WorkspaceLoadPhase { initialLoading, ready, error }

class ActionFeedback {
  const ActionFeedback({
    required this.message,
    this.isError = false,
    this.locationErrorReason,
    this.timestampMs = 0,
  });

  final String message;
  final bool isError;
  final LocationErrorReason? locationErrorReason;
  final int timestampMs;
}

class WorkspaceState {
  const WorkspaceState({
    this.phase = WorkspaceLoadPhase.initialLoading,
    this.isRefreshing = false,
    this.isSyncing = false,
    this.isPerformingAttendance = false,
    this.isSubmittingLeave = false,
    this.isOnline = true,
    this.isShowingCachedData = false,
    this.employee,
    this.attendanceRecords = const [],
    this.outboxEvents = const [],
    this.leaveBalance,
    this.leaveRequests = const [],
    this.loadErrorMessage,
    this.lastSyncSummary,
    this.feedback,
  });

  final WorkspaceLoadPhase phase;
  final bool isRefreshing;
  final bool isSyncing;
  final bool isPerformingAttendance;
  final bool isSubmittingLeave;
  final bool isOnline;
  final bool isShowingCachedData;
  final EmployeeProfile? employee;
  final List<AttendanceRecord> attendanceRecords;
  final List<AttendanceEvent> outboxEvents;
  final LeaveBalance? leaveBalance;
  final List<LeaveRequest> leaveRequests;
  final String? loadErrorMessage;
  final String? lastSyncSummary;
  final ActionFeedback? feedback;

  int get pendingCount => outboxEvents
      .where((e) => e.syncState == AttendanceSyncState.pendingSync)
      .length;

  int get rejectedCount => outboxEvents
      .where((e) => e.syncState == AttendanceSyncState.rejected)
      .length;

  EmployeeProfile? effectiveEmployeeWithOverrides(
    double? latOverride,
    double? lngOverride,
  ) {
    final emp = employee;
    if (emp == null) return null;
    if (latOverride == null || lngOverride == null) return emp;
    return emp.copyWith(
      office: emp.office.copyWith(
        latitude: latOverride,
        longitude: lngOverride,
      ),
    );
  }

  EffectiveTodayAttendance? todayAttendance(DateTime nowUtc) {
    final emp = employee;
    if (emp == null) return null;
    final todayIso = CompanyTimeUtils.toCompanyIsoDate(
      nowUtc,
      emp.timezone.offsetMinutes,
    );
    return AttendanceRules.computeTodayState(
      todayWorkDate: todayIso,
      cachedRecords: attendanceRecords,
      outboxEvents: outboxEvents,
    );
  }

  List<AttendanceRecord> get mergedHistory => AttendanceRules.mergeHistoryRecords(
        cachedRecords: attendanceRecords,
        outboxEvents: outboxEvents,
      );

  List<AttendanceRecord> get latestFiveRecords {
    final merged = mergedHistory;
    return merged.length <= 5 ? merged : merged.sublist(0, 5);
  }

  WorkspaceState copyWith({
    WorkspaceLoadPhase? phase,
    bool? isRefreshing,
    bool? isSyncing,
    bool? isPerformingAttendance,
    bool? isSubmittingLeave,
    bool? isOnline,
    bool? isShowingCachedData,
    EmployeeProfile? employee,
    List<AttendanceRecord>? attendanceRecords,
    List<AttendanceEvent>? outboxEvents,
    LeaveBalance? leaveBalance,
    List<LeaveRequest>? leaveRequests,
    String? loadErrorMessage,
    bool clearLoadError = false,
    String? lastSyncSummary,
    bool clearLastSyncSummary = false,
    ActionFeedback? feedback,
    bool clearFeedback = false,
  }) {
    return WorkspaceState(
      phase: phase ?? this.phase,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      isSyncing: isSyncing ?? this.isSyncing,
      isPerformingAttendance:
          isPerformingAttendance ?? this.isPerformingAttendance,
      isSubmittingLeave: isSubmittingLeave ?? this.isSubmittingLeave,
      isOnline: isOnline ?? this.isOnline,
      isShowingCachedData: isShowingCachedData ?? this.isShowingCachedData,
      employee: employee ?? this.employee,
      attendanceRecords: attendanceRecords ?? this.attendanceRecords,
      outboxEvents: outboxEvents ?? this.outboxEvents,
      leaveBalance: leaveBalance ?? this.leaveBalance,
      leaveRequests: leaveRequests ?? this.leaveRequests,
      loadErrorMessage: clearLoadError
          ? null
          : (loadErrorMessage ?? this.loadErrorMessage),
      lastSyncSummary: clearLastSyncSummary
          ? null
          : (lastSyncSummary ?? this.lastSyncSummary),
      feedback: clearFeedback ? null : (feedback ?? this.feedback),
    );
  }
}

class WorkspaceController extends Notifier<WorkspaceState> {
  bool _initialized = false;
  bool? _lastKnownOnline;

  @override
  WorkspaceState build() {
    final online = ref.watch(effectiveOnlineProvider);

    // Watch connectivity transitions after initialization so returning online
    // automatically triggers pending outbox synchronization.
    if (_initialized && _lastKnownOnline == false && online == true) {
      Future.microtask(() => _onConnectivityRestored());
    }
    _lastKnownOnline = online;

    if (!_initialized) {
      _initialized = true;
      Future.microtask(() => initialize(isOnline: online));
    }

    return WorkspaceState(isOnline: online);
  }

  Future<void> initialize({required bool isOnline}) async {
    final repo = ref.read(repositoryProvider);

    // 1. Immediately hydrate from SQLite cache so the app is usable offline
    //    and preserves pending events across app restarts.
    final cached = await repo.loadCachedSnapshot();
    if (cached != null) {
      state = state.copyWith(
        phase: WorkspaceLoadPhase.ready,
        isOnline: isOnline,
        isShowingCachedData: true,
        employee: cached.employee,
        attendanceRecords: cached.attendanceRecords,
        outboxEvents: cached.outboxEvents,
        leaveBalance: cached.leaveBalance,
        leaveRequests: cached.leaveRequests,
      );
    }

    // 2. If online, sync any pending events in FIFO order first, then refresh.
    if (isOnline) {
      await _syncAndRefresh(showRefreshingIndicator: cached != null);
    } else if (cached == null) {
      // Cold launch while offline with empty DB: load fallback employee shell
      // so the employee can still view cached/empty state and check in offline.
      final snapshot = await repo.refreshWorkspace(isOnline: false);
      state = state.copyWith(
        phase: WorkspaceLoadPhase.ready,
        isOnline: false,
        isShowingCachedData: true,
        employee: snapshot.employee,
        attendanceRecords: snapshot.attendanceRecords,
        outboxEvents: snapshot.outboxEvents,
        leaveBalance: snapshot.leaveBalance,
        leaveRequests: snapshot.leaveRequests,
      );
    }
  }

  Future<void> _onConnectivityRestored() async {
    state = state.copyWith(isOnline: true);
    if (state.pendingCount > 0) {
      await syncNow(isAutoSync: true);
    } else {
      await refresh();
    }
  }

  Future<void> refresh() async {
    final online = ref.read(effectiveOnlineProvider);
    state = state.copyWith(isOnline: online);
    if (!online) {
      final cached = await ref.read(repositoryProvider).loadCachedSnapshot();
      if (cached != null) {
        state = state.copyWith(
          phase: WorkspaceLoadPhase.ready,
          isShowingCachedData: true,
          employee: cached.employee,
          attendanceRecords: cached.attendanceRecords,
          outboxEvents: cached.outboxEvents,
          leaveBalance: cached.leaveBalance,
          leaveRequests: cached.leaveRequests,
          feedback: ActionFeedback(
            message: 'Offline mode: showing locally cached data.',
            timestampMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
      return;
    }
    await _syncAndRefresh(showRefreshingIndicator: true);
  }

  Future<void> _syncAndRefresh({required bool showRefreshingIndicator}) async {
    final repo = ref.read(repositoryProvider);
    state = state.copyWith(
      isRefreshing: showRefreshingIndicator,
      clearLoadError: true,
    );

    try {
      // Sync outbox first so refreshed server history reflects newly synced events
      if (await _hasPendingEvents(repo)) {
        await repo.syncPendingEvents(isOnline: true);
      }

      final snapshot = await repo.refreshWorkspace(isOnline: true);
      state = state.copyWith(
        phase: WorkspaceLoadPhase.ready,
        isRefreshing: false,
        isShowingCachedData: snapshot.isFromCacheOnly,
        employee: snapshot.employee,
        attendanceRecords: snapshot.attendanceRecords,
        outboxEvents: snapshot.outboxEvents,
        leaveBalance: snapshot.leaveBalance,
        leaveRequests: snapshot.leaveRequests,
        clearLoadError: true,
      );
    } on ApiException catch (e) {
      final hasData = state.employee != null;
      state = state.copyWith(
        phase: hasData ? WorkspaceLoadPhase.ready : WorkspaceLoadPhase.error,
        isRefreshing: false,
        isShowingCachedData: hasData,
        loadErrorMessage: e.message,
        feedback: hasData
            ? ActionFeedback(
                message: 'Refresh failed (${e.message}). Showing cached data.',
                isError: true,
                timestampMs: DateTime.now().millisecondsSinceEpoch,
              )
            : null,
      );
    } catch (e) {
      final hasData = state.employee != null;
      state = state.copyWith(
        phase: hasData ? WorkspaceLoadPhase.ready : WorkspaceLoadPhase.error,
        isRefreshing: false,
        loadErrorMessage: 'Unexpected error: $e',
      );
    }
  }

  Future<bool> _hasPendingEvents(HrmsRepository repo) async {
    final events = await repo.getOutboxEvents();
    return events.any((e) => e.syncState == AttendanceSyncState.pendingSync);
  }

  Future<void> performAttendanceAction(AttendanceEventType type) async {
    // In-flight mutex prevents rapid double taps from queueing duplicate events
    if (state.isPerformingAttendance) return;

    final reviewer = ref.read(reviewerControllerProvider);
    final effectiveEmployee = state.effectiveEmployeeWithOverrides(
          reviewer.officeLatOverride,
          reviewer.officeLngOverride,
        ) ??
        HrmsRepository.fallbackEmployee;

    state = state.copyWith(
      isPerformingAttendance: true,
      clearFeedback: true,
    );

    try {
      final locationService = ref.read(locationServiceProvider);
      final locationRes = await locationService.resolveLocation(
        settings: reviewer,
        office: effectiveEmployee.office,
      );

      if (!locationRes.isSuccess) {
        state = state.copyWith(
          isPerformingAttendance: false,
          feedback: ActionFeedback(
            message: locationRes.errorMessage ?? 'Unable to acquire location.',
            isError: true,
            locationErrorReason: locationRes.errorReason,
            timestampMs: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        return;
      }

      final online = ref.read(effectiveOnlineProvider);
      final repo = ref.read(repositoryProvider);
      final outcome = await repo.recordAttendanceAction(
        type: type,
        employee: effectiveEmployee,
        coordinate: locationRes.coordinate!,
        isOnline: online,
      );

      // Refresh local snapshot from SQLite + any newly synced server records
      final cached = await repo.loadCachedSnapshot();
      String message;
      var isError = false;

      if (!online) {
        message =
            '${type.label} saved offline (${outcome.event.workDate}). Will sync when online.';
      } else {
        final syncRes = outcome.syncResult;
        if (syncRes != null && syncRes.rejectedCount > 0) {
          isError = true;
          final latestOutbox = cached?.outboxEvents ?? const [];
          final rejected = latestOutbox
              .where((e) => e.clientEventId == outcome.event.clientEventId)
              .firstOrNull;
          message = rejected?.rejectionReason ??
              'Server rejected ${type.label.toLowerCase()}.';
          // Refresh server attendance so any authoritative record is visible
          try {
            final refreshed = await repo.refreshWorkspace(isOnline: true);
            state = state.copyWith(
              isPerformingAttendance: false,
              attendanceRecords: refreshed.attendanceRecords,
              outboxEvents: refreshed.outboxEvents,
              feedback: ActionFeedback(
                message: message,
                isError: true,
                timestampMs: DateTime.now().millisecondsSinceEpoch,
              ),
            );
            return;
          } catch (_) {}
        } else if (syncRes != null && syncRes.hadTransientFailure) {
          message =
              '${type.label} saved locally (Pending Sync): ${syncRes.stoppedOnTransientError}';
        } else {
          message = '${type.label} recorded and synced successfully.';
        }
      }

      state = state.copyWith(
        isPerformingAttendance: false,
        attendanceRecords: cached?.attendanceRecords ?? state.attendanceRecords,
        outboxEvents: cached?.outboxEvents ?? state.outboxEvents,
        feedback: ActionFeedback(
          message: message,
          isError: isError,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } on StateError catch (e) {
      state = state.copyWith(
        isPerformingAttendance: false,
        feedback: ActionFeedback(
          message: e.message,
          isError: true,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (e) {
      state = state.copyWith(
        isPerformingAttendance: false,
        feedback: ActionFeedback(
          message: 'Failed to record attendance: $e',
          isError: true,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
  }

  Future<void> syncNow({bool isAutoSync = false}) async {
    if (state.isSyncing) return;
    final online = ref.read(effectiveOnlineProvider);
    if (!online) {
      state = state.copyWith(
        feedback: ActionFeedback(
          message: 'Cannot sync while offline. Pending events are safely saved.',
          isError: true,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      return;
    }

    state = state.copyWith(isSyncing: true, clearFeedback: true);
    final repo = ref.read(repositoryProvider);

    try {
      final result = await repo.syncPendingEvents(isOnline: true);
      WorkspaceSnapshot? refreshed;
      try {
        refreshed = await repo.refreshWorkspace(isOnline: true);
      } catch (_) {
        refreshed = await repo.loadCachedSnapshot();
      }

      final parts = <String>[];
      if (result.syncedCount > 0) parts.add('${result.syncedCount} synced');
      if (result.rejectedCount > 0) {
        parts.add('${result.rejectedCount} rejected');
      }
      if (result.remainingPendingCount > 0) {
        parts.add('${result.remainingPendingCount} still pending');
      }
      final summary = parts.isEmpty
          ? 'All attendance events are up to date.'
          : '${isAutoSync ? "Auto-sync" : "Sync"} complete: ${parts.join(", ")}.';

      state = state.copyWith(
        isSyncing: false,
        isShowingCachedData: refreshed?.isFromCacheOnly ?? state.isShowingCachedData,
        employee: refreshed?.employee ?? state.employee,
        attendanceRecords: refreshed?.attendanceRecords ?? state.attendanceRecords,
        outboxEvents: refreshed?.outboxEvents ?? state.outboxEvents,
        leaveBalance: refreshed?.leaveBalance ?? state.leaveBalance,
        leaveRequests: refreshed?.leaveRequests ?? state.leaveRequests,
        lastSyncSummary: summary,
        feedback: ActionFeedback(
          message: result.hadTransientFailure
              ? '$summary (${result.stoppedOnTransientError})'
              : summary,
          isError: result.rejectedCount > 0 || result.hadTransientFailure,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (e) {
      state = state.copyWith(
        isSyncing: false,
        feedback: ActionFeedback(
          message: 'Sync failed: $e',
          isError: true,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
  }

  Future<bool> submitLeave(LeaveSubmissionInput input) async {
    if (state.isSubmittingLeave) return false;
    final online = ref.read(effectiveOnlineProvider);
    final employee = state.employee ?? HrmsRepository.fallbackEmployee;
    final balance = state.leaveBalance ?? HrmsRepository.fallbackLeaveBalance;

    state = state.copyWith(isSubmittingLeave: true, clearFeedback: true);

    try {
      final repo = ref.read(repositoryProvider);
      await repo.applyForLeave(
        employee: employee,
        input: input,
        currentBalance: balance,
        existingRequests: state.leaveRequests,
        isOnline: online,
      );

      final cached = await repo.loadCachedSnapshot();
      state = state.copyWith(
        isSubmittingLeave: false,
        leaveBalance: cached?.leaveBalance ?? state.leaveBalance,
        leaveRequests: cached?.leaveRequests ?? state.leaveRequests,
        feedback: ActionFeedback(
          message: 'Leave application submitted (Status: Pending).',
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      return true;
    } on ApiException catch (e) {
      state = state.copyWith(
        isSubmittingLeave: false,
        feedback: ActionFeedback(
          message: e.message,
          isError: true,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isSubmittingLeave: false,
        feedback: ActionFeedback(
          message: 'Failed to submit leave request: $e',
          isError: true,
          timestampMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      return false;
    }
  }

  Future<void> clearRejectedEvents() async {
    final repo = ref.read(repositoryProvider);
    await repo.clearRejectedEvents();
    final outbox = await repo.getOutboxEvents();
    state = state.copyWith(outboxEvents: outbox);
  }

  Future<void> resetAllDemoData() async {
    final repo = ref.read(repositoryProvider);
    final reviewer = ref.read(reviewerControllerProvider.notifier);
    await repo.clearLocalCache();
    try {
      await reviewer.resetMockServer();
    } catch (_) {}
    final online = ref.read(effectiveOnlineProvider);
    state = WorkspaceState(isOnline: online);
    await initialize(isOnline: online);
  }

  void clearFeedback() {
    state = state.copyWith(clearFeedback: true);
  }
}

final workspaceControllerProvider =
    NotifierProvider<WorkspaceController, WorkspaceState>(
  WorkspaceController.new,
);
