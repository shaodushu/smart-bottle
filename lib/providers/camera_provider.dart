import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/camera/lan_camera_client.dart';
import '../services/storage/local_store.dart';
import 'dependency_providers.dart';

final lanCameraClientProvider = Provider<LanCameraClient>((ref) {
  return const LanCameraClient();
});

class CameraHostNotifier extends StateNotifier<String?> {
  CameraHostNotifier(this._store, this._client, super.initialState);

  final LocalStore _store;
  final LanCameraClient _client;

  Future<void> setHost(String? raw) async {
    final normalized = raw == null ? '' : LanCameraClient.normalizeHost(raw);
    if (normalized.isEmpty) {
      state = null;
      await _store.clearCameraHost();
      return;
    }
    state = normalized;
    await _store.saveCameraHost(normalized);
  }

  Future<void> clear() async {
    state = null;
    await _store.clearCameraHost();
  }

  Future<LanCameraMatch?> autoDiscover({String? expectedDeviceId}) async {
    final match = await _client.discoverOnLan(
      expectedDeviceId: expectedDeviceId,
      currentHost: state,
    );
    if (match != null) {
      await setHost(match.host);
    }
    return match;
  }
}

final cameraHostProvider =
    StateNotifierProvider<CameraHostNotifier, String?>((ref) {
      ref.watch(authTokenProvider);
      final store = ref.watch(localStoreProvider);
      final client = ref.watch(lanCameraClientProvider);
      return CameraHostNotifier(store, client, store.loadCameraHost());
    });
