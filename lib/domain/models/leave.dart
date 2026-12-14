enum LeaveType {
  casual('casual', 'Casual Leave'),
  sick('sick', 'Sick Leave');

  const LeaveType(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static LeaveType fromApi(String value) {
    return LeaveType.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => LeaveType.casual,
    );
  }
}

enum LeaveStatus {
  pending('pending', 'Pending'),
  approved('approved', 'Approved'),
  rejected('rejected', 'Rejected');

  const LeaveStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static LeaveStatus fromApi(String value) {
    return LeaveStatus.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => LeaveStatus.pending,
    );
  }
}

class LeaveBalanceBucket {
  const LeaveBalanceBucket({
    required this.total,
    required this.used,
    required this.pending,
    required this.available,
  });

  final int total;
  final int used;
  final int pending;
  final int available;

  factory LeaveBalanceBucket.fromJson(Map<String, dynamic> json) {
    return LeaveBalanceBucket(
      total: (json['total'] as num).toInt(),
      used: (json['used'] as num).toInt(),
      pending: (json['pending'] as num).toInt(),
      available: (json['available'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'total': total,
        'used': used,
        'pending': pending,
        'available': available,
      };
}

class LeaveBalance {
  const LeaveBalance({
    required this.employeeId,
    required this.casual,
    required this.sick,
    required this.totalAvailable,
  });

  final String employeeId;
  final LeaveBalanceBucket casual;
  final LeaveBalanceBucket sick;
  final int totalAvailable;

  int availableFor(LeaveType type) => switch (type) {
        LeaveType.casual => casual.available,
        LeaveType.sick => sick.available,
      };

  factory LeaveBalance.fromJson(Map<String, dynamic> json) {
    return LeaveBalance(
      employeeId: json['employeeId'] as String,
      casual: LeaveBalanceBucket.fromJson(json['casual'] as Map<String, dynamic>),
      sick: LeaveBalanceBucket.fromJson(json['sick'] as Map<String, dynamic>),
      totalAvailable: (json['totalAvailable'] as num).toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'employeeId': employeeId,
        'casual': casual.toJson(),
        'sick': sick.toJson(),
        'totalAvailable': totalAvailable,
      };
}

class LeaveRequest {
  const LeaveRequest({
    required this.id,
    this.clientRequestId,
    required this.employeeId,
    required this.leaveType,
    required this.startDate,
    required this.endDate,
    required this.days,
    required this.reason,
    required this.status,
    this.rejectionReason,
    required this.createdAt,
  });

  final String id;
  final String? clientRequestId;
  final String employeeId;
  final LeaveType leaveType;
  final String startDate;
  final String endDate;
  final int days;
  final String reason;
  final LeaveStatus status;
  final String? rejectionReason;
  final DateTime createdAt;

  factory LeaveRequest.fromJson(Map<String, dynamic> json) {
    return LeaveRequest(
      id: json['id'] as String,
      clientRequestId: json['clientRequestId'] as String?,
      employeeId: json['employeeId'] as String,
      leaveType: LeaveType.fromApi(json['leaveType'] as String),
      startDate: json['startDate'] as String,
      endDate: json['endDate'] as String,
      days: (json['days'] as num).toInt(),
      reason: json['reason'] as String,
      status: LeaveStatus.fromApi(json['status'] as String),
      rejectionReason: json['rejectionReason'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'clientRequestId': clientRequestId,
        'employeeId': employeeId,
        'leaveType': leaveType.apiValue,
        'startDate': startDate,
        'endDate': endDate,
        'days': days,
        'reason': reason,
        'status': status.apiValue,
        'rejectionReason': rejectionReason,
        'createdAt': createdAt.toIso8601String(),
      };
}

class LeaveSubmissionInput {
  const LeaveSubmissionInput({
    required this.leaveType,
    required this.startDate,
    required this.endDate,
    required this.reason,
  });

  final LeaveType leaveType;
  final String startDate;
  final String endDate;
  final String reason;
}
