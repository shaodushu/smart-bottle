import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../services/api/app_api_client.dart';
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

/// 整个 App 共用同一个 HTTP 客户端；Bearer token 由 authProvider 写入。
final apiClientProvider = Provider<AppApiClient>((ref) {
  final client = AppApiClient();
  ref.onDispose(client.close);
  return client;
});

/// 当前 Bearer token，空串表示未登录。
///
/// 放在这里而不是 auth_provider.dart，是为了让 [repositoryProvider] 能只依赖
/// token 而不用反向 import auth provider（否则形成循环依赖）。
/// 初始值从本地会话读取（不在 provider 构建期反向写，Riverpod 禁止）。
final authTokenProvider = StateProvider<String>((ref) {
  if (ApiConfig.useMock) return 'mock-token';
  return ref.watch(localStoreProvider).loadAuth()?.token ?? '';
});

/// 登录/登出（token 变化）时重建，换账号后不残留上一个账号的设备与缓存。
final repositoryProvider = Provider<SmartBottleRepository>((ref) {
  final clock = ref.watch(clockProvider);
  if (ApiConfig.useMock) {
    return MockSmartBottleRepository(clock: clock);
  }
  ref.watch(authTokenProvider);
  final store = ref.watch(localStoreProvider);
  final cached = store.loadDevice();
  return ApiSmartBottleRepository(
    client: ref.watch(apiClientProvider),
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
