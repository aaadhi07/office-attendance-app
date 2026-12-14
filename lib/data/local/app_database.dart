import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/models/attendance.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/leave.dart';

/// Persistent SQLite storage for cached workspace data and the ordered
/// attendance synchronization outbox.
class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static const int _schemaVersion = 1;

  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? customPath,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath = customPath ??
        p.join(await dbFactory.getDatabasesPath(), 'rebs_hrms_v1.db');

    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE cached_kv (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE attendance_records (
              work_date TEXT PRIMARY KEY,
              employee_id TEXT NOT NULL,
              payload_json TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE attendance_outbox (
              local_seq INTEGER PRIMARY KEY AUTOINCREMENT,
              client_event_id TEXT NOT NULL UNIQUE,
              employee_id TEXT NOT NULL,
              type TEXT NOT NULL,
              work_date TEXT NOT NULL,
              occurred_at TEXT NOT NULL,
              latitude REAL NOT NULL,
              longitude REAL NOT NULL,
              sync_state TEXT NOT NULL,
              attempt_count INTEGER NOT NULL DEFAULT 0,
              last_error TEXT,
              rejection_reason TEXT,
              created_at TEXT NOT NULL,
              synced_at TEXT
            )
          ''');

          await db.execute('''
            CREATE TABLE leave_requests (
              id TEXT PRIMARY KEY,
              created_at TEXT NOT NULL,
              payload_json TEXT NOT NULL
            )
          ''');
        },
      ),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => _db.close();

  // --- Key-Value Cache ---

  Future<void> _putKv(String key, Map<String, dynamic> jsonMap) async {
    await _db.insert(
      'cached_kv',
      {
        'key': key,
        'value': jsonEncode(jsonMap),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> _getKv(String key) async {
    final rows = await _db.query(
      'cached_kv',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return jsonDecode(rows.first['value'] as String) as Map<String, dynamic>;
  }

  Future<void> saveEmployeeProfile(EmployeeProfile profile) =>
      _putKv('employee_profile', profile.toJson());

  Future<EmployeeProfile?> getEmployeeProfile() async {
    final json = await _getKv('employee_profile');
    if (json == null) return null;
    return EmployeeProfile.fromJson(json);
  }

  Future<void> saveLeaveBalance(LeaveBalance balance) =>
      _putKv('leave_balance', balance.toJson());

  Future<LeaveBalance?> getLeaveBalance() async {
    final json = await _getKv('leave_balance');
    if (json == null) return null;
    return LeaveBalance.fromJson(json);
  }

  // --- Attendance Records Cache ---

  Future<void> replaceAttendanceRecordsForMonth({
    required String monthPrefix,
    required List<AttendanceRecord> records,
  }) async {
    await _db.transaction((txn) async {
      await txn.delete(
        'attendance_records',
        where: 'work_date LIKE ?',
        whereArgs: ['$monthPrefix%'],
      );
      final now = DateTime.now().toUtc().toIso8601String();
      for (final record in records) {
        await txn.insert(
          'attendance_records',
          {
            'work_date': record.workDate,
            'employee_id': record.employeeId,
            'payload_json': jsonEncode(record.toJson()),
            'updated_at': now,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertAttendanceRecord(AttendanceRecord record) async {
    await _db.insert(
      'attendance_records',
      {
        'work_date': record.workDate,
        'employee_id': record.employeeId,
        'payload_json': jsonEncode(record.toJson()),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<AttendanceRecord>> getAttendanceRecords() async {
    final rows = await _db.query(
      'attendance_records',
      orderBy: 'work_date DESC',
    );
    return rows
        .map(
          (row) => AttendanceRecord.fromJson(
            jsonDecode(row['payload_json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  // --- Attendance Outbox (Ordered Persistent Queue) ---

  Future<AttendanceEvent> enqueueAttendanceEvent(AttendanceEvent event) async {
    final seq = await _db.insert(
      'attendance_outbox',
      {
        'client_event_id': event.clientEventId,
        'employee_id': event.employeeId,
        'type': event.type.apiValue,
        'work_date': event.workDate,
        'occurred_at': event.occurredAt.toUtc().toIso8601String(),
        'latitude': event.latitude,
        'longitude': event.longitude,
        'sync_state': event.syncState.storageValue,
        'attempt_count': event.attemptCount,
        'last_error': event.lastError,
        'rejection_reason': event.rejectionReason,
        'created_at': event.createdAt.toUtc().toIso8601String(),
        'synced_at': event.syncedAt?.toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    return event.copyWith(localSeq: seq);
  }

  Future<List<AttendanceEvent>> getOutboxEvents({
    AttendanceSyncState? syncState,
  }) async {
    final rows = await _db.query(
      'attendance_outbox',
      where: syncState != null ? 'sync_state = ?' : null,
      whereArgs: syncState != null ? [syncState.storageValue] : null,
      orderBy: 'local_seq ASC',
    );
    return rows.map(_mapOutboxRow).toList();
  }

  Future<void> markEventSynced({
    required String clientEventId,
    required DateTime syncedAt,
  }) async {
    await _db.update(
      'attendance_outbox',
      {
        'sync_state': AttendanceSyncState.synced.storageValue,
        'last_error': null,
        'rejection_reason': null,
        'synced_at': syncedAt.toUtc().toIso8601String(),
      },
      where: 'client_event_id = ?',
      whereArgs: [clientEventId],
    );
  }

  Future<void> markEventAttemptFailed({
    required String clientEventId,
    required String errorMessage,
  }) async {
    await _db.rawUpdate(
      '''
      UPDATE attendance_outbox
      SET attempt_count = attempt_count + 1,
          last_error = ?
      WHERE client_event_id = ?
      ''',
      [errorMessage, clientEventId],
    );
  }

  Future<void> markEventRejected({
    required String clientEventId,
    required String rejectionReason,
  }) async {
    await _db.rawUpdate(
      '''
      UPDATE attendance_outbox
      SET sync_state = ?,
          attempt_count = attempt_count + 1,
          rejection_reason = ?,
          last_error = ?
      WHERE client_event_id = ?
      ''',
      [
        AttendanceSyncState.rejected.storageValue,
        rejectionReason,
        rejectionReason,
        clientEventId,
      ],
    );
  }

  Future<void> clearRejectedEvents() async {
    await _db.delete(
      'attendance_outbox',
      where: 'sync_state = ?',
      whereArgs: [AttendanceSyncState.rejected.storageValue],
    );
  }

  /// Clears all cached server records and outbox events (for reviewer reset).
  Future<void> clearAllData() async {
    await _db.transaction((txn) async {
      await txn.delete('cached_kv');
      await txn.delete('attendance_records');
      await txn.delete('attendance_outbox');
      await txn.delete('leave_requests');
    });
  }

  // --- Leave Requests Cache ---

  Future<void> replaceLeaveRequests(List<LeaveRequest> requests) async {
    await _db.transaction((txn) async {
      await txn.delete('leave_requests');
      for (final req in requests) {
        await txn.insert(
          'leave_requests',
          {
            'id': req.id,
            'created_at': req.createdAt.toUtc().toIso8601String(),
            'payload_json': jsonEncode(req.toJson()),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> upsertLeaveRequest(LeaveRequest request) async {
    await _db.insert(
      'leave_requests',
      {
        'id': request.id,
        'created_at': request.createdAt.toUtc().toIso8601String(),
        'payload_json': jsonEncode(request.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<LeaveRequest>> getLeaveRequests() async {
    final rows = await _db.query(
      'leave_requests',
      orderBy: 'created_at DESC',
    );
    return rows
        .map(
          (row) => LeaveRequest.fromJson(
            jsonDecode(row['payload_json'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  AttendanceEvent _mapOutboxRow(Map<String, Object?> row) {
    return AttendanceEvent(
      localSeq: row['local_seq'] as int,
      clientEventId: row['client_event_id'] as String,
      employeeId: row['employee_id'] as String,
      type: AttendanceEventType.fromApi(row['type'] as String),
      workDate: row['work_date'] as String,
      occurredAt: DateTime.parse(row['occurred_at'] as String).toUtc(),
      latitude: (row['latitude'] as num).toDouble(),
      longitude: (row['longitude'] as num).toDouble(),
      syncState: AttendanceSyncState.fromStorage(row['sync_state'] as String),
      attemptCount: (row['attempt_count'] as num?)?.toInt() ?? 0,
      lastError: row['last_error'] as String?,
      rejectionReason: row['rejection_reason'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
      syncedAt: row['synced_at'] != null
          ? DateTime.parse(row['synced_at'] as String).toUtc()
          : null,
    );
  }
}
