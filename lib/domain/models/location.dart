class GeoCoordinate {
  const GeoCoordinate({
    required this.latitude,
    required this.longitude,
    this.isSimulated = false,
  });

  final double latitude;
  final double longitude;
  final bool isSimulated;
}

enum LocationErrorReason {
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,
  unavailable,
}

class LocationResolution {
  const LocationResolution._({
    this.coordinate,
    this.errorReason,
    this.errorMessage,
  });

  const LocationResolution.success(GeoCoordinate coordinate)
      : this._(coordinate: coordinate);

  const LocationResolution.failure({
    required LocationErrorReason reason,
    required String message,
  }) : this._(errorReason: reason, errorMessage: message);

  final GeoCoordinate? coordinate;
  final LocationErrorReason? errorReason;
  final String? errorMessage;

  bool get isSuccess => coordinate != null;
}
