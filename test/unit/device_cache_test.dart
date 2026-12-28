import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_bottle/models/app_settings.dart';
import 'package:smart_bottle/models/device.dart';
import 'package:smart_bottle/providers/dependency_providers.dart';
import 'package:smart_bottle/providers/device_provider.dart';
import 'package:smart_bottle/services/storage/local_store.dart';

import '../helpers/fake_repository.dart';

void main() {
  test('applyRemote caches model, firmware and bound camera changes', () async {
    SharedPreferences.setMockInitialValues({
      LocalStore.settingsKey: jsonEncode(
        const AppSettings(onboardingCompleted: true).toJson(),
      ),
    });
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        repositoryProvider.overrideWithValue(FakeSmartBottleRepository()),
      ],
    );
    addTearDown(container.dispose);
    final store = LocalStore(prefs);

    final remote = Device.fromApiJson({
      'id': 'cup-01',
      'name': '水杯',
      'online': true,
      'model': 'bottle-v2',
      'fw_version': '2.0.1',
      'camera': {
        'id': 'cam-01',
        'name': 'SB-CAM-01',
        'model': 'camera-v1',
        'online': true,
        'fw_version': '0.1.0',
        'ip_address': '192.168.3.50',
        'last_seen_at': '2026-12-28T06:00:00Z',
      },
    });
    final notifier = container.read(deviceProvider.notifier);

    await notifier.applyRemote(remote);
    final cached = store.loadDevice();
    expect(cached, isNotNull);
    expect(cached!.model, 'bottle-v2');
    expect(cached.fwVersion, '2.0.1');
    expect(cached.camera?.id, 'cam-01');
    expect(cached.camera?.online, isTrue);
    expect(cached.camera?.ipAddress, '192.168.3.50');
    expect(cached.camera?.fwVersion, '0.1.0');

    // 仅摄像头状态变化（在线 -> 离线）也要写回缓存。
    await notifier.applyRemote(
      remote.copyWith(camera: remote.camera!.copyWith(online: false)),
    );
    expect(store.loadDevice()!.camera!.online, isFalse);
    expect(container.read(deviceProvider).camera!.online, isFalse);

    // 解绑摄像头（camera: null）同样要同步到缓存，不能残留旧关联。
    await notifier.applyRemote(remote.copyWith(camera: null));
    expect(store.loadDevice()!.camera, isNull);
    expect(container.read(deviceProvider).hasSeparateCamera, isFalse);
  });
}
