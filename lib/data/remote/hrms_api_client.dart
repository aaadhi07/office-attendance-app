import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/models/attendance.dart';
import '../../domain/models/employee.dart';
import '../../domain/models/leave.dart';
import '../../domain/models/reviewer_settings.dart';

class ApiException implements Exception {
  const ApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.field,
    this.isTimeout = false,
    this.isNetworkError = false,
  });

  final String message;
  final int? statusCode;
  final String? code;
  final String? field;
  final bool isTimeout;
  final bool isNetworkError;

  /// Transient errors leave queued outbox events in `pendingSync` so they can
  /// be safely retried with the same idempotency key without losing FIFO order.
  bool get isTransient =>
      isTimeout ||
      isNetworkError ||
      statusCode == null ||
      statusCode! >= 500 ||
      statusCode == 408 ||
      statusCode == 429;

  bool get isDuplicateAttendance =>
      statusCode == 409 && code == 'ATTENDANCE_ALREADY_EXISTS';

  @override
  String toString() =>
      'ApiException(statusCode: $statusCode, code: $code, message: $message)';
}

class AttendanceEventSubmissionResponse {
  const AttendanceEventSubmissionResponse({
    required this.accepted,
    required this.idempotentReplay,
    required this.record,
  });

  final bool accepted;
  final bool idempotentReplay;
  final AttendanceRecord record;
}

class LeaveSubmissionResponse {
  const LeaveSubmissionResponse({
    required this.request,
    required this.balance,
  });

  final LeaveRequest request;
  final LeaveBalance balance;
}

/// HTTP client communicating with the REBS HRMS API (or local mock API).
class HrmsApiClient {
  HrmsApiClient({
    required this.baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 6),
    this.scenario = MockServerScenario.normal,
  }) : _client = httpClient ?? http.Client();

  String baseUrl;
  MockServerScenario scenario;
  final http.Client _client;
  final Duration timeout;

  Uri _uri(String path, [Map<String, String>? query]) {
    final trimmed = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$trimmed$path').replace(queryParameters: query);
  }

  Map<String, String> _headers({String? idempotencyKey}) => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (scenario != MockServerScenario.normal)
          'X-Mock-Scenario': scenario.apiValue,
        'Idempotency-Key': ?idempotencyKey,
      };

  Future<Map<String, dynamic>> _requestJson(
    Future<http.Response> Function() call,
  ) async {
    try {
      final response = await call().timeout(timeout);
      Map<String, dynamic> decoded = const {};
      if (response.body.isNotEmpty) {
        final raw = jsonDecode(response.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        }
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }
      throw ApiException(
        statusCode: response.statusCode,
        code: decoded['code'] as String?,
        field: decoded['field'] as String?,
        message: decoded['message'] as String? ??
            'Server returned HTTP ${response.statusCode}.',
      );
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw const ApiException(
        message:
            'Request timed out. The server may have already processed this request; retrying safely with the same idempotency key.',
        isTimeout: true,
      );
    } on SocketException catch (e) {
      throw ApiException(
        message: 'Network unreachable: ${e.message}',
        isNetworkError: true,
      );
    } on http.ClientException catch (e) {
      throw ApiException(
        message: 'Connection failed: ${e.message}',
        isNetworkError: true,
      );
    } on FormatException catch (e) {
      throw ApiException(
        message: 'Malformed JSON from server: ${e.message}',
      );
    }
  }

  Future<EmployeeProfile> fetchEmployeeMe() async {
    final data = await _requestJson(
      () => _client.get(_uri('/employee/me'), headers: _headers()),
    );
    return EmployeeProfile.fromJson(data);
  }

  Future<List<AttendanceRecord>> fetchAttendance({required String month}) async {
    final data = await _requestJson(
      () => _client.get(
        _uri('/attendance', {'month': month}),
        headers: _headers(),
      ),
    );
    final rawList = (data['records'] as List<dynamic>? ?? const []);
    return rawList
        .map((e) => AttendanceRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<AttendanceEventSubmissionResponse> submitAttendanceEvent(
    AttendanceEvent event,
  ) async {
    final data = await _requestJson(
      () => _client.post(
        _uri('/attendance/events'),
        headers: _headers(idempotencyKey: event.clientEventId),
        body: jsonEncode(event.toApiPayload()),
      ),
    );
    return AttendanceEventSubmissionResponse(
      accepted: data['accepted'] as bool? ?? true,
      idempotentReplay: data['idempotentReplay'] as bool? ?? false,
      record: AttendanceRecord.fromJson(data['record'] as Map<String, dynamic>),
    );
  }

  Future<LeaveBalance> fetchLeaveBalance() async {
    final data = await _requestJson(
      () => _client.get(_uri('/leave/balance'), headers: _headers()),
    );
    return LeaveBalance.fromJson(data);
  }

  Future<List<LeaveRequest>> fetchLeaveRequests() async {
    final data = await _requestJson(
      () => _client.get(_uri('/leave/requests'), headers: _headers()),
    );
    final rawList = (data['requests'] as List<dynamic>? ?? const []);
    return rawList
        .map((e) => LeaveRequest.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<LeaveSubmissionResponse> submitLeaveRequest({
    required String clientRequestId,
    required String employeeId,
    required LeaveSubmissionInput input,
  }) async {
    final data = await _requestJson(
      () => _client.post(
        _uri('/leave/requests'),
        headers: _headers(idempotencyKey: clientRequestId),
        body: jsonEncode({
          'clientRequestId': clientRequestId,
          'employeeId': employeeId,
          'leaveType': input.leaveType.apiValue,
          'startDate': input.startDate,
          'endDate': input.endDate,
          'reason': input.reason.trim(),
        }),
      ),
    );
    return LeaveSubmissionResponse(
      request: LeaveRequest.fromJson(data['request'] as Map<String, dynamic>),
      balance: LeaveBalance.fromJson(data['balance'] as Map<String, dynamic>),
    );
  }

  Future<void> setMockScenario(MockServerScenario newScenario) async {
    scenario = newScenario;
    await _requestJson(
      () => _client.post(
        _uri('/_mock/scenario'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'scenario': newScenario.apiValue}),
      ),
    );
  }

  Future<void> resetMockServer() async {
    await _requestJson(
      () => _client.post(
        _uri('/_mock/reset'),
        headers: {'Content-Type': 'application/json'},
      ),
    );
  }
}
