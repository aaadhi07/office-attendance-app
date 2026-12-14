enum MockLocationMode {
  deviceGps('Device GPS'),
  insideOffice('Sim: Inside Office (~18m)'),
  outsideGeofence('Sim: Outside Geofence (~450m)'),
  custom('Sim: Custom Coordinates'),
  permissionDenied('Sim: Permission Denied'),
  permissionDeniedForever('Sim: Permanently Denied'),
  locationUnavailable('Sim: GPS Unavailable');

  const MockLocationMode(this.label);
  final String label;
}

enum MockServerScenario {
  normal('normal', 'Normal (200/201)'),
  slow('slow', 'Slow Network (2.5s delay)'),
  timeout('timeout', 'Request Timeout'),
  acceptThenTimeout('accept_then_timeout', 'Server Accepts Then Times Out'),
  serverError('server_error', 'Server Error (500)'),
  duplicateConflict('duplicate_conflict', 'Duplicate Attendance (409)'),
  leaveRejection('leave_rejection', 'Leave Policy Rejection (422)'),
  empty('empty', 'Empty Dataset');

  const MockServerScenario(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

class ReviewerSettings {
  const ReviewerSettings({
    required this.apiBaseUrl,
    this.simulateOffline = false,
    this.locationMode = MockLocationMode.insideOffice,
    this.customLat = 12.97172,
    this.customLng = 77.59462,
    this.mockScenario = MockServerScenario.normal,
    this.officeLatOverride,
    this.officeLngOverride,
  });

  final String apiBaseUrl;
  final bool simulateOffline;

  /// Defaults to [MockLocationMode.insideOffice] or device GPS?
  /// Defaulting to device GPS on real phones or insideOffice? Wait: on an Android emulator,
  /// default GPS is Mountain View (outside Bengaluru), so let's make it super clear in UI
  /// or default to [MockLocationMode.deviceGps] AND provide 1-tap toggle in Reviewer Tools + Check-In banner!
  final MockLocationMode locationMode;
  final double customLat;
  final double customLng;
  final MockServerScenario mockScenario;
  final double? officeLatOverride;
  final double? officeLngOverride;

  ReviewerSettings copyWith({
    String? apiBaseUrl,
    bool? simulateOffline,
    MockLocationMode? locationMode,
    double? customLat,
    double? customLng,
    MockServerScenario? mockScenario,
    double? officeLatOverride,
    double? officeLngOverride,
    bool clearOfficeOverride = false,
  }) {
    return ReviewerSettings(
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      simulateOffline: simulateOffline ?? this.simulateOffline,
      locationMode: locationMode ?? this.locationMode,
      customLat: customLat ?? this.customLat,
      customLng: customLng ?? this.customLng,
      mockScenario: mockScenario ?? this.mockScenario,
      officeLatOverride:
          clearOfficeOverride ? null : (officeLatOverride ?? this.officeLatOverride),
      officeLngOverride:
          clearOfficeOverride ? null : (officeLngOverride ?? this.officeLngOverride),
    );
  }
}
