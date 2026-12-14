/// Office geofence configuration returned by `/employee/me`.
class OfficeConfig {
  const OfficeConfig({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.radiusMeters = 200,
  });

  final String name;
  final double latitude;
  final double longitude;
  final double radiusMeters;

  OfficeConfig copyWith({
    String? name,
    double? latitude,
    double? longitude,
    double? radiusMeters,
  }) {
    return OfficeConfig(
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      radiusMeters: radiusMeters ?? this.radiusMeters,
    );
  }

  factory OfficeConfig.fromJson(Map<String, dynamic> json) {
    return OfficeConfig(
      name: json['name'] as String? ?? 'REBS HQ',
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      radiusMeters: (json['radiusMeters'] as num?)?.toDouble() ?? 200.0,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
      };
}

/// Company timezone configuration used for working-day date resolution.
class CompanyTimezone {
  const CompanyTimezone({
    required this.ianaName,
    required this.offsetMinutes,
  });

  final String ianaName;
  final int offsetMinutes;

  factory CompanyTimezone.fromJson(Map<String, dynamic> json) {
    return CompanyTimezone(
      ianaName: json['ianaName'] as String? ?? 'Asia/Kolkata',
      offsetMinutes: (json['offsetMinutes'] as num?)?.toInt() ?? 330,
    );
  }

  Map<String, dynamic> toJson() => {
        'ianaName': ianaName,
        'offsetMinutes': offsetMinutes,
      };
}

/// Preconfigured employee profile and workspace rules.
class EmployeeProfile {
  const EmployeeProfile({
    required this.employeeId,
    required this.name,
    required this.department,
    required this.role,
    required this.email,
    required this.office,
    required this.timezone,
  });

  final String employeeId;
  final String name;
  final String department;
  final String role;
  final String email;
  final OfficeConfig office;
  final CompanyTimezone timezone;

  EmployeeProfile copyWith({
    OfficeConfig? office,
    CompanyTimezone? timezone,
  }) {
    return EmployeeProfile(
      employeeId: employeeId,
      name: name,
      department: department,
      role: role,
      email: email,
      office: office ?? this.office,
      timezone: timezone ?? this.timezone,
    );
  }

  factory EmployeeProfile.fromJson(Map<String, dynamic> json) {
    return EmployeeProfile(
      employeeId: json['employeeId'] as String,
      name: json['name'] as String,
      department: json['department'] as String,
      role: json['role'] as String? ?? 'Employee',
      email: json['email'] as String? ?? '',
      office: OfficeConfig.fromJson(json['office'] as Map<String, dynamic>),
      timezone: CompanyTimezone.fromJson(
        json['timezone'] as Map<String, dynamic>? ?? const {},
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'employeeId': employeeId,
        'name': name,
        'department': department,
        'role': role,
        'email': email,
        'office': office.toJson(),
        'timezone': timezone.toJson(),
      };
}
