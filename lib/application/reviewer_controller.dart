import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/reviewer_settings.dart';
import 'providers.dart';

class ReviewerController extends Notifier<ReviewerSettings> {
  @override
  ReviewerSettings build() {
    return ReviewerSettings(
      apiBaseUrl: defaultMockApiBaseUrl(),
      locationMode: MockLocationMode.insideOffice,
    );
  }

  void setApiBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return;
    ref.read(apiClientProvider).baseUrl = trimmed;
    state = state.copyWith(apiBaseUrl: trimmed);
  }

  void setSimulateOffline(bool offline) {
    state = state.copyWith(simulateOffline: offline);
  }

  void setLocationMode(MockLocationMode mode) {
    state = state.copyWith(locationMode: mode);
  }

  void setCustomCoordinates({required double lat, required double lng}) {
    state = state.copyWith(
      locationMode: MockLocationMode.custom,
      customLat: lat,
      customLng: lng,
    );
  }

  void setOfficeCoordinatesOverride({
    required double lat,
    required double lng,
  }) {
    state = state.copyWith(
      officeLatOverride: lat,
      officeLngOverride: lng,
    );
  }

  void clearOfficeCoordinatesOverride() {
    state = state.copyWith(clearOfficeOverride: true);
  }

  Future<void> setMockScenario(MockServerScenario scenario) async {
    state = state.copyWith(mockScenario: scenario);
    final api = ref.read(apiClientProvider);
    api.scenario = scenario;
    // Best-effort sync to server global scenario as well
    try {
      await api.setMockScenario(scenario);
    } catch (_) {
      // Header X-Mock-Scenario still carries the scenario per request.
    }
  }

  Future<void> resetMockServer() async {
    final api = ref.read(apiClientProvider);
    api.scenario = MockServerScenario.normal;
    state = state.copyWith(mockScenario: MockServerScenario.normal);
    await api.resetMockServer();
  }
}

final reviewerControllerProvider =
    NotifierProvider<ReviewerController, ReviewerSettings>(
  ReviewerController.new,
);

/// Effective online status combining actual device connectivity and the
/// reviewer's "Simulate Offline Mode" switch.
final effectiveOnlineProvider = Provider<bool>((ref) {
  final reviewer = ref.watch(reviewerControllerProvider);
  if (reviewer.simulateOffline) return false;
  final connectivityAsync = ref.watch(deviceConnectivityStreamProvider);
  return connectivityAsync.when(
    data: (online) => online,
    loading: () => true,
    error: (_, _) => true,
  );
});
