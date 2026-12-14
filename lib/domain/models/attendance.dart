enum AttendanceEventType {
  checkIn('check_in', 'Check In'),
  checkOut('check_out', 'Check Out');

  const AttendanceEventType(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static AttendanceEventType fromApi(String value) {
    return AttendanceEventType.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => throw ArgumentError('Unknown event type: $value'),
    );
  }
}

enum AttendanceSyncState {
  pendingSync('pending_sync', 'Pending Sync'),
  synced('synced', 'Synced'),
  rejected('rejected', 'Rejected');

  const AttendanceSyncState(this.storageValue, this.label);
  final String storageValue;
  final String label;

  static AttendanceSyncState fromStorage(String value) {
    return AttendanceSyncState.values.firstWhere(
      (e) => e.storageValue == value,
      orElse: () => AttendanceSyncState.pendingSync,
    );
  }
}

enum TodayAttendanceStatus {
  notCheckedIn('Not Checked In'),
  checkedIn('Checked In'),
  checkedOut('Checked Out');

  const TodayAttendanceStatus(this.label);
  final String label;
}

/// Daily attendance session record (cached from server or projected locally).
class AttendanceRecord {
  const AttendanceRecord({
    required this.id,
    required this.employeeId,
    required this.workDate,
    this.checkInAt,
    this.checkInLat,
    this.checkInLng,
    this.checkInEventId,
    this.checkOutAt,
    this.checkOutLat,
    this.checkOutLng,
    this.checkOutEventId,
    this.syncState = AttendanceSyncState.synced,
    this.rejectionReason,
  });

  final String id;
  final String employeeId;
  final String workDate;
  final DateTime? checkInAt;
  final double? checkInLat;
  final double? checkInLng;
  final String? checkInEventId;
  final DateTime? checkOutAt;
  final double? checkOutLat;
  final double? checkOutLng;
  final String? checkOutEventId;
  final AttendanceSyncState syncState;
  final String? rejectionReason;

  TodayAttendanceStatus get todayStatus {
    if (checkOutAt != null) return TodayAttendanceStatus.checkedOut;
    if (checkInAt != null) return TodayAttendanceStatus.checkedIn;
    return TodayAttendanceStatus.notCheckedIn;
  }

  Duration? elapsedDuration(DateTime now) {
    final inTime = checkInAt;
    if (inTime == null) return null;
    final endTime = checkOutAt ?? now;
    final diff = endTime.difference(inTime);
    return diff.isNegative ? Duration.zero : diff;
  }

  AttendanceRecord copyWith({
    String? id,
    DateTime? checkInAt,
    double? checkInLat,
    double? checkInLng,
    String? checkInEventId,
    DateTime? checkOutAt,
    double? checkOutLat,
    double? checkOutLng,
    String? checkOutEventId,
    AttendanceSyncState? syncState,
    String? rejectionReason,
  }) {
    return AttendanceRecord(
      id: id ?? this.id,
      employeeId: employeeId,
      workDate: workDate,
      checkInAt: checkInAt ?? this.checkInAt,
      checkInLat: checkInLat ?? this.checkInLat,
      checkInLng: checkInLng ?? this.checkInLng,
      checkInEventId: checkInEventId ?? this.checkInEventId,
      checkOutAt: checkOutAt ?? this.checkOutAt,
      checkOutLat: checkOutLat ?? this.checkOutLat,
      checkOutLng: checkOutLng ?? this.checkOutLng,
      checkOutEventId: checkOutEventId ?? this.checkOutEventId,
      syncState: syncState ?? this.syncState,
      rejectionReason: rejectionReason ?? this.rejectionReason,
    );
  }

  factory AttendanceRecord.fromJson(Map<String, dynamic> json) {
    return AttendanceRecord(
      id: json['id'] as String,
      employeeId: json['employeeId'] as String,
      workDate: json['workDate'] as String,
      checkInAt: json['checkInAt'] != null
          ? DateTime.parse(json['checkInAt'] as String).toUtc()
          : null,
      checkInLat: (json['checkInLat'] as num?)?.toDouble(),
      checkInLng: (json['checkInLng'] as num?)?.toDouble(),
      checkInEventId: json['checkInEventId'] as String?,
      checkOutAt: json['checkOutAt'] != null
          ? DateTime.parse(json['checkOutAt'] as String).toUtc()
          : null,
      checkOutLat: (json['checkOutLat'] as num?)?.toDouble(),
      checkOutLng: (json['checkOutLng'] as num?)?.toDouble(),
      checkOutEventId: json['checkOutEventId'] as String?,
      syncState: json['syncState'] != null
          ? AttendanceSyncState.fromStorage(json['syncState'] as String)
          : AttendanceSyncState.synced,
      rejectionReason: json['rejectionReason'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'employeeId': employeeId,
        'workDate': workDate,
        'checkInAt': checkInAt?.toIso8601String(),
        'checkInLat': checkInLat,
        'checkInLng': checkInLng,
        'checkInEventId': checkInEventId,
        'checkOutAt': checkOutAt?.toIso8601String(),
        'checkOutLat': checkOutLat,
        'checkOutLng': checkOutLng,
        'checkOutEventId': checkOutEventId,
        'syncState': syncState.storageValue,
        'rejectionReason': rejectionReason,
      };
}

/// Persistent local outbox event representing a user check-in or check-out action.
class AttendanceEvent {
  const AttendanceEvent({
    this.localSeq,
    required this.clientEventId,
    required this.employeeId,
    required this.type,
    required this.workDate,
    required this.occurredAt,
    required this.latitude,
    required this.longitude,
    required this.syncState,
    this.attemptCount = 0,
    this.lastError,
    this.rejectionReason,
    required this.createdAt,
    this.syncedAt,
  });

  /// Monotonic SQLite row ID ensuring strict FIFO check-in/check-out ordering.
  final int? localSeq;

  /// Client-generated UUID v4 used as the server idempotency key.
  final String clientEventId;
  final String employeeId;
  final AttendanceEventType type;
  final String workDate;
  final DateTime occurredAt;
  final double latitude;
  final double longitude;
  final AttendanceSyncState syncState;
  final int attemptCount;
  final String? lastError;
  final String? rejectionReason;
  final DateTime createdAt;
  final DateTime? syncedAt;

  AttendanceEvent copyWith({
    int? localSeq,
    AttendanceSyncState? syncState,
    int? attemptCount,
    String? lastError,
    bool clearLastError = false,
    String? rejectionReason,
    DateTime? syncedAt,
  }) {
    return AttendanceEvent(
      localSeq: localSeq ?? this.localSeq,
      clientEventId: clientEventId,
      employeeId: employeeId,
      type: type,
      workDate: workDate,
      occurredAt: occurredAt,
      latitude: latitude,
      longitude: longitude,
      syncState: syncState ?? this.syncState,
      attemptCount: attemptCount ?? this.attemptCount,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
      rejectionReason: rejectionReason ?? this.rejectionReason,
      createdAt: createdAt,
      syncedAt: syncedAt ?? this.syncedAt,
    );
  }

  Map<String, dynamic> toApiPayload() => {
        'clientEventId': clientEventId,
        'employeeId': employeeId,
        'type': type.apiValue,
        'occurredAt': occurredAt.toUtc().toIso8601String(),
        'latitude': latitude,
        'longitude': longitude,
      };
}

/// Summary returned after running a sync pass over the local outbox.
class SyncBatchResult {
  const SyncBatchResult({
    this.syncedCount = 0,
    this.rejectedCount = 0,
    this.remainingPendingCount = 0,
    this.stoppedOnTransientError,
  });

  final int syncedCount;
  final int rejectedCount;
  final int remainingPendingCount;
  final String? stoppedOnTransientError;

  bool get hadTransientFailure => stoppedOnTransientError != null;
}
