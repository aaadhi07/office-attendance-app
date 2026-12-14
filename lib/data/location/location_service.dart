import 'package:geolocator/geolocator.dart';

import '../../domain/models/employee.dart';
import '../../domain/models/location.dart';
import '../../domain/models/reviewer_settings.dart';

/// Abstraction for acquiring current GPS coordinates or simulated reviewer
/// coordinates & permission error states.
abstract class LocationService {
  Future<LocationResolution> resolveLocation({
    required ReviewerSettings settings,
    required OfficeConfig office,
  });

  Future<bool> openAppSettings();
  Future<bool> openLocationSettings();
}

class GeolocatorLocationService implements LocationService {
  @override
  Future<LocationResolution> resolveLocation({
    required ReviewerSettings settings,
    required OfficeConfig office,
  }) async {
    switch (settings.locationMode) {
      case MockLocationMode.insideOffice:
        // ~18m northeast of office center
        return LocationResolution.success(
          GeoCoordinate(
            latitude: office.latitude + 0.00012,
            longitude: office.longitude + 0.00010,
            isSimulated: true,
          ),
        );
      case MockLocationMode.outsideGeofence:
        // ~450m north of office center (beyond 200m limit)
        return LocationResolution.success(
          GeoCoordinate(
            latitude: office.latitude + 0.00405,
            longitude: office.longitude,
            isSimulated: true,
          ),
        );
      case MockLocationMode.custom:
        return LocationResolution.success(
          GeoCoordinate(
            latitude: settings.customLat,
            longitude: settings.customLng,
            isSimulated: true,
          ),
        );
      case MockLocationMode.permissionDenied:
        return const LocationResolution.failure(
          reason: LocationErrorReason.permissionDenied,
          message:
              'Location permission was denied. Grant permission to verify you are within 200m of the office.',
        );
      case MockLocationMode.permissionDeniedForever:
        return const LocationResolution.failure(
          reason: LocationErrorReason.permissionDeniedForever,
          message:
              'Location permission is permanently denied. Please enable Location access in App Settings.',
        );
      case MockLocationMode.locationUnavailable:
        return const LocationResolution.failure(
          reason: LocationErrorReason.serviceDisabled,
          message:
              'Location services are unavailable or turned off. Enable GPS and try again.',
        );
      case MockLocationMode.deviceGps:
        return _resolveDeviceGps();
    }
  }

  Future<LocationResolution> _resolveDeviceGps() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return const LocationResolution.failure(
          reason: LocationErrorReason.serviceDisabled,
          message:
              'Device location services are disabled. Please turn on GPS and try again.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          return const LocationResolution.failure(
            reason: LocationErrorReason.permissionDenied,
            message:
                'Location permission denied. Attendance requires your current GPS coordinates.',
          );
        }
      }

      if (permission == LocationPermission.deniedForever) {
        return const LocationResolution.failure(
          reason: LocationErrorReason.permissionDeniedForever,
          message:
              'Location permission is permanently denied. Open App Settings to allow location access.',
        );
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return LocationResolution.success(
        GeoCoordinate(
          latitude: pos.latitude,
          longitude: pos.longitude,
          isSimulated: false,
        ),
      );
    } catch (e) {
      return LocationResolution.failure(
        reason: LocationErrorReason.unavailable,
        message: 'Unable to determine current GPS location ($e).',
      );
    }
  }

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();
}
