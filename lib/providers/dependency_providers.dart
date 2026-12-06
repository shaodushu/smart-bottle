import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../services/clock.dart';
import '../services/provisioning/http_provisioning_client.dart';
import '../services/provisioning/mock_provisioning_client.dart';
import '../services/provisioning/provisioning_client.dart';
import '../services/repositories/api_smart_bottle_repository.dart';
import '../services/repositories/mock_smart_bottle_repository.dart';
import '../services/repositories/smart_bottle_repository.dart';
import '../services/storage/local_store.dart';
import '../services/voice/voice_processor.dart';

/// 在 main() 里用真实实例覆盖；测试里用 mock 覆盖。
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider 必须在 main 里 override');
});

final localStoreProvider = Provider<LocalStore>((ref) {
  return LocalStore(ref.watch(sharedPreferencesProvider));
});

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final repositoryProvider = Provider<SmartBottleRepository>((ref) {
  final clock = ref.watch(clockProvider);
  if (ApiConfig.useMock) {
    return MockSmartBottleRepository(clock: clock);
  }
  final store = ref.watch(localStoreProvider);
  final cached = store.loadDevice();
  return ApiSmartBottleRepository(
    deviceId: cached != null && cached.paired ? cached.id : null,
  );
});

final provisioningClientProvider = Provider<ProvisioningClient>((ref) {
  if (ApiConfig.useMock) {
    return const MockProvisioningClient();
  }
  return HttpProvisioningClient();
});

final voiceProcessorProvider = Provider<VoiceProcessor>((ref) {
  return const MockVoiceProcessor();
});
