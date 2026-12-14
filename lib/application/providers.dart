import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/local/app_database.dart';
import '../data/location/location_service.dart';
import '../data/remote/hrms_api_client.dart';
import '../data/repositories/hrms_repository.dart';

String defaultMockApiBaseUrl() {
  if (!kIsWeb && Platform.isAndroid) {
    return 'http://10.0.2.2:8080';
  }
  return 'http://127.0.0.1:8080';
}

/// Must be overridden in `ProviderScope` at startup after opening SQLite,
/// or overridden in widget/unit tests with an in-memory/FFI database.
final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('databaseProvider must be overridden in ProviderScope');
});

final apiClientProvider = Provider<HrmsApiClient>((ref) {
  return HrmsApiClient(baseUrl: defaultMockApiBaseUrl());
});

final locationServiceProvider = Provider<LocationService>((ref) {
  return GeolocatorLocationService();
});

final repositoryProvider = Provider<HrmsRepository>((ref) {
  return HrmsRepository(
    database: ref.watch(databaseProvider),
    apiClient: ref.watch(apiClientProvider),
  );
});

/// Emits `true` when device connectivity reports at least one active transport
/// (Wi-Fi, mobile, ethernet, etc.), `false` when `ConnectivityResult.none`.
final deviceConnectivityStreamProvider = StreamProvider<bool>((ref) async* {
  final connectivity = Connectivity();
  final initial = await connectivity.checkConnectivity();
  yield _hasConnection(initial);

  await for (final results in connectivity.onConnectivityChanged) {
    yield _hasConnection(results);
  }
});

bool _hasConnection(List<ConnectivityResult> results) {
  return results.any((r) => r != ConnectivityResult.none);
}
