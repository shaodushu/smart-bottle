import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../config/api_config.dart';

/// 扫描到的 WiFi 热点。
class WifiNetwork {
  const WifiNetwork({
    required this.ssid,
    required this.signal,
    required this.band,
  });

  final String ssid;
  final int signal; // 0-100
  final String band; // "2.4 GHz" / "5 GHz" / ""

  bool get is24G => band.isEmpty || band.contains('2.4');
}

/// 自动查找附近 WiFi（Windows）。
///
/// 直接读 `netsh wlan show networks` 只能看到 Windows 的 WLAN 缓存（往往只有
/// 当前连着的那一个 5G 热点），所以先用 wlanapi 的 WlanScan 主动扫一轮，
/// 再解析结果。用 PowerShell 辅助脚本完成扫描，结果写到 UTF-8 文件再读，
/// 避开 GUI 进程里 systemEncoding 与 netsh 输出编码不一致的问题。
class WifiScanner {
  const WifiScanner._();

  /// 最近一次扫描失败的原因（权限被拒/定位未开等），供界面展示。
  static String? lastError;

  static const String _psScript = r'''
param([string]$Out)
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class SbWlanNative {
    [DllImport("wlanapi.dll")]
    public static extern int WlanOpenHandle(uint dwClientVersion, IntPtr pReserved, out uint pdwNegotiatedVersion, out IntPtr phClientHandle);
    [DllImport("wlanapi.dll")]
    public static extern int WlanCloseHandle(IntPtr hClientHandle, IntPtr pReserved);
    [DllImport("wlanapi.dll")]
    public static extern int WlanEnumInterfaces(IntPtr hClientHandle, IntPtr pReserved, out IntPtr ppInterfaceList);
    [DllImport("wlanapi.dll")]
    public static extern int WlanScan(IntPtr hClientHandle, ref Guid pInterfaceGuid, IntPtr pDot11Ssid, IntPtr pIeData, IntPtr pReserved);
    [DllImport("wlanapi.dll")]
    public static extern void WlanFreeMemory(IntPtr pMemory);
}
"@
try {
    $handle = [IntPtr]::Zero
    $neg = 0
    $rc = [SbWlanNative]::WlanOpenHandle(2, [IntPtr]::Zero, [ref]$neg, [ref]$handle)
    if ($rc -eq 0) {
        $listPtr = [IntPtr]::Zero
        $rc = [SbWlanNative]::WlanEnumInterfaces($handle, [IntPtr]::Zero, [ref]$listPtr)
        if ($rc -eq 0) {
            $count = [System.Runtime.InteropServices.Marshal]::ReadInt32($listPtr)
            $base = [IntPtr]::Add($listPtr, 8)
            for ($i = 0; $i -lt $count; $i++) {
                $info = [IntPtr]::Add($base, $i * (16 + 512 + 4))
                $guidBytes = New-Object byte[] 16
                [System.Runtime.InteropServices.Marshal]::Copy($info, $guidBytes, 0, 16)
                $guid = New-Object Guid (, $guidBytes)
                [void][SbWlanNative]::WlanScan($handle, [ref]$guid, [IntPtr]::Zero, [IntPtr]::Zero, [IntPtr]::Zero)
            }
            [SbWlanNative]::WlanFreeMemory($listPtr)
        }
        [SbWlanNative]::WlanCloseHandle($handle, [IntPtr]::Zero)
    }
} catch { }
Start-Sleep -Milliseconds 2600
try { & chcp.com 65001 | Out-Null } catch { }
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }
$netshOut = netsh wlan show networks mode=bssid 2>&1 | Out-String
[System.IO.File]::WriteAllText($Out, $netshOut, (New-Object System.Text.UTF8Encoding($false)))
''';

  static Future<void> _debug(String line) async {
    try {
      final f = File(r'E:\做个杯子\_meta\wifi_scan_debug.txt');
      await f.writeAsString(
        '${DateTime.now().toIso8601String()} $line\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (_) {
      // ignore
    }
  }

  /// Android 原生扫描（WifiManager，手机自己扫附近热点；云端版也能用）。
  static Future<List<WifiNetwork>> _scanAndroidNative() async {
    try {
      const channel = MethodChannel('smart_bottle/wifi');
      final raw = await channel.invokeMethod<String>('scanNetworks');
      if (raw == null || raw.isEmpty) return const [];
      final data = jsonDecode(raw);
      final list = <WifiNetwork>[];
      if (data is List) {
        for (final item in data) {
          if (item is Map) {
            final ssid = '${item['ssid'] ?? ''}'.trim();
            if (ssid.isEmpty) continue;
            list.add(
              WifiNetwork(
                ssid: ssid,
                signal: int.tryParse('${item['signal'] ?? 0}') ?? 0,
                band: '${item['band'] ?? ''}',
              ),
            );
          }
        }
      }
      list.sort((a, b) {
        if (a.is24G != b.is24G) return a.is24G ? -1 : 1;
        return b.signal.compareTo(a.signal);
      });
      if (list.isNotEmpty) lastError = null;
      return list;
    } on PlatformException catch (e) {
      lastError = e.message ?? '扫描附近 WiFi 失败';
      await _debug('android native scan error: ${e.code} ${e.message}');
      return const [];
    } catch (e) {
      await _debug('android native scan EX $e');
      return const [];
    }
  }

  static Future<List<WifiNetwork>> scan() async {
    lastError = null;
    await _debug('scan start');
    // 0) Android 优先用手机原生扫描（WifiManager），这样云端版也能自动列出附近 WiFi。
    if (Platform.isAndroid) {
      final native = await _scanAndroidNative();
      if (native.isNotEmpty) return native;
    }
    // 1) 后端代扫：App 进程在部分 Windows 环境下没有位置权限/临时目录
    //    写权限，直接跑 netsh 会被系统拒绝；后端进程权限正常。
    try {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4);
      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/app/wifi/networks');
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 25));
      final body = await resp.transform(utf8.decoder).join();
      client.close(force: true);
      await _debug('backend scan status=${resp.statusCode} len=${body.length}');
      if (resp.statusCode == 200) {
        final data = jsonDecode(body);
        final raw = (data is Map ? data['networks'] : null) as List<dynamic>? ??
            const [];
        final list = <WifiNetwork>[];
        for (final item in raw) {
          if (item is Map) {
            list.add(
              WifiNetwork(
                ssid: '${item['ssid'] ?? ''}',
                signal: int.tryParse('${item['signal'] ?? 0}') ?? 0,
                band: '${item['band'] ?? ''}',
              ),
            );
          }
        }
        list.sort((a, b) {
          if (a.is24G != b.is24G) return a.is24G ? -1 : 1;
          return b.signal.compareTo(a.signal);
        });
        if (list.isNotEmpty) return list;
      }
    } catch (e) {
      await _debug('backend scan EX $e');
    }
    // Android 手机不能跑 netsh/wlanapi：后端代扫拿不到结果就只能手动输入。
    if (!Platform.isWindows) return const [];
    // 2) 本机直接扫描（后端不可用时的兜底）
    const base = r'E:\做个杯子\_meta';
    final script = File('$base\\sb_wifi_scan.ps1');
    final out = File('$base\\sb_wifi_scan.txt');
    await _debug('scan start base=$base');
    try {
      await script.writeAsString(_psScript, flush: true);
      if (await out.exists()) await out.delete();
      const ps = r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';
      final r = await Process.run(
        ps,
        [
          '-NoProfile',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          script.path,
          '-Out',
          out.path,
        ],
      ).timeout(const Duration(seconds: 35));
      await _debug(
        'ps done exit=${r.exitCode} outExists=${await out.exists()} stderr=${r.stderr}',
      );
      if (await out.exists()) {
        var text = await out.readAsString();
        if (text.startsWith('\uFEFF')) text = text.substring(1);
        final parsed = parse(text);
        await _debug('parsed=${parsed.length} outLen=${text.length}');
        if (parsed.isNotEmpty) return parsed;
      }
    } catch (e) {
      await _debug('ps step EX $e');
    }
    try {
      final result = await Process.run(
        'netsh',
        ['wlan', 'show', 'networks', 'mode=bssid'],
        stdoutEncoding: systemEncoding,
        stderrEncoding: systemEncoding,
      );
      await _debug(
        'fallback netsh exit=${result.exitCode} len=${(result.stdout as String).length} err=${(result.stderr as String).trim()}',
      );
      if (result.exitCode == 0) return parse(result.stdout as String);
    } catch (e) {
      await _debug('fallback netsh EX $e');
    }
    return const [];
  }

  static List<WifiNetwork> parse(String output) {
    final lines = output.split(RegExp(r'\r?\n'));
    final ssidRe = RegExp(r'^\s*SSID\s+\d+\s*:\s*(.*)$');
    final entries = <WifiNetwork>[];
    String? currentSsid;
    var maxSignal = 0;
    var band = '';

    void flush() {
      final name = currentSsid?.trim() ?? '';
      if (name.isNotEmpty) {
        entries.add(WifiNetwork(ssid: name, signal: maxSignal, band: band));
      }
      currentSsid = null;
      maxSignal = 0;
      band = '';
    }

    for (final line in lines) {
      final m = ssidRe.firstMatch(line);
      if (m != null) {
        flush();
        currentSsid = m.group(1) ?? '';
        continue;
      }
      if (currentSsid == null) continue;
      final sig = RegExp(r'(\d{1,3})\s*%').firstMatch(line);
      if (sig != null) {
        final value = int.tryParse(sig.group(1) ?? '') ?? 0;
        if (value > maxSignal) maxSignal = value;
      }
      final bandMatch = RegExp(r'(2\.4|5)\s*GHz').firstMatch(line);
      if (bandMatch != null) {
        band = '${bandMatch.group(1)} GHz';
      }
    }
    flush();

    entries.sort((a, b) {
      if (a.is24G != b.is24G) return a.is24G ? -1 : 1;
      return b.signal.compareTo(a.signal);
    });
    return entries;
  }
}
