package com.shaodushu.smart_bottle

import android.Manifest
import android.content.Context
import android.bluetooth.BluetoothManager
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.wifi.ScanResult
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.Executors

/**
 * 原生扫描附近 WiFi（供配网页「选择附近的 WiFi」下拉使用）。
 *
 * Android 13+ 同时申请 ACCESS_FINE_LOCATION 与 NEARBY_WIFI_DEVICES（neverForLocation）：
 * 官方文档明确 `WifiManager.startScan()`/`getScanResults()` 即使在 Android 13+ 仍需要
 * ACCESS_FINE_LOCATION，且系统定位开关必须打开；扫描受系统节流（前台约 4 次/2 分钟），
 * 因此触发 startScan 后会短时间轮询 getScanResults 取缓存结果。
 */
class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingScan: MethodChannel.Result? = null
    private var pendingBle: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanNetworks" -> requestScan(result)
                    "requestBlePermissions" -> requestBlePermissions(result)
                    else -> result.notImplemented()
                }
            }
    }

    private fun hasPermission(permission: String): Boolean =
        ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED

    private fun hasLocationPermission(): Boolean =
        hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)

    private fun requiredPermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.NEARBY_WIFI_DEVICES,
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun requestScan(result: MethodChannel.Result) {
        pendingScan?.error("busy", "上一次扫描还没结束", null)
        if (hasLocationPermission()) {
            doScan(result)
            return
        }
        pendingScan = result
        ActivityCompat.requestPermissions(this, requiredPermissions(), REQUEST_WIFI_SCAN)
    }

    // ---- BLE 扫描/连接权限（Android 12+ 需要运行时授予附近设备/蓝牙权限） ----

    private fun blePermissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }

    private fun hasBlePermissions(): Boolean = blePermissions().all { hasPermission(it) }

    private fun requestBlePermissions(result: MethodChannel.Result) {
        if (hasBlePermissions()) {
            finishBlePermission(result)
            return
        }
        pendingBle = result
        ActivityCompat.requestPermissions(this, blePermissions(), REQUEST_BLE_PERMISSIONS)
    }

    private fun finishBlePermission(result: MethodChannel.Result) {
        if (!hasBlePermissions()) {
            result.error(
                "permission_denied",
                "没有蓝牙权限，请在系统设置里允许本 App 使用「附近的设备/蓝牙」后重试",
                null,
            )
            return
        }
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = manager?.adapter
        if (adapter == null) {
            result.error("bluetooth_unsupported", "当前设备不支持蓝牙", null)
            return
        }
        if (!adapter.isEnabled) {
            result.error("bluetooth_off", "蓝牙未开启，请打开蓝牙后重试", null)
            return
        }
        result.success("granted")
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_BLE_PERMISSIONS) {
            val bleResult = pendingBle ?: return
            pendingBle = null
            finishBlePermission(bleResult)
            return
        }
        if (requestCode != REQUEST_WIFI_SCAN) return
        val result = pendingScan ?: return
        pendingScan = null
        // 扫描只需要定位权限（Android 13+ 的「附近设备」是附加声明，被拒也能扫）。
        if (hasLocationPermission()) {
            doScan(result)
        } else {
            result.error(
                "permission_denied",
                "没有「位置信息（精确位置）」权限，无法扫描附近 WiFi；请在系统设置里允许位置权限后点刷新，或手动输入名称",
                null,
            )
        }
    }

    private fun doScan(result: MethodChannel.Result) {
        executor.execute {
            try {
                val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                // getScanResults() 在 Android 10+ 都要求系统定位开关打开（13+ 也需要）。
                val locationManager =
                    getSystemService(Context.LOCATION_SERVICE) as LocationManager
                val locationOn = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    locationManager.isLocationEnabled
                } else {
                    locationManager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                        locationManager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
                }
                if (!locationOn) {
                    mainHandler.post {
                        result.error(
                            "location_off",
                            "请先打开系统的定位开关（设置 → 位置信息），再点刷新扫描附近 WiFi；也可以直接手动输入名称",
                            null,
                        )
                    }
                    return@execute
                }

                // startScan 可能被系统节流返回 false；无论如何先尝试触发一次再轮询结果。
                try {
                    @Suppress("DEPRECATION")
                    wifi.startScan()
                } catch (_: Throwable) {
                    // ignore; 继续读缓存结果
                }
                var scanned: List<ScanResult> = currentResults(wifi)
                var attempts = 0
                while (scanned.isEmpty() && attempts < 14) {
                    Thread.sleep(250)
                    scanned = currentResults(wifi)
                    attempts++
                }

                // 同名 SSID（多个 AP）只保留信号最强的那个。
                val strongest = LinkedHashMap<String, ScanResult>()
                for (item in scanned) {
                    val prev = strongest[item.SSID]
                    if (prev == null || item.level > prev.level) strongest[item.SSID] = item
                }
                val array = JSONArray()
                for (item in strongest.values.sortedWith(
                    compareByDescending<ScanResult> { it.frequency < 5000 }
                        .thenByDescending { it.level },
                )) {
                    val is24 = item.frequency < 5000
                    val percent = WifiManager.calculateSignalLevel(item.level, 100).coerceIn(0, 100)
                    array.put(
                        JSONObject().apply {
                            put("ssid", item.SSID)
                            put("signal", percent)
                            put("band", if (is24) "2.4 GHz" else "5 GHz")
                        },
                    )
                }
                mainHandler.post { result.success(array.toString()) }
            } catch (error: SecurityException) {
                mainHandler.post {
                    result.error(
                        "permission_denied",
                        "系统拒绝扫描附近 WiFi（缺少位置权限或定位未开）：${error.message ?: ""}；可手动输入名称",
                        null,
                    )
                }
            } catch (error: Throwable) {
                mainHandler.post {
                    result.error("scan_failed", error.message ?: "扫描附近 WiFi 失败", null)
                }
            }
        }
    }

    private fun currentResults(wifi: WifiManager): List<ScanResult> {
        return try {
            val results = wifi.scanResults
            if (results == null) emptyList() else results.filter { !it.SSID.isNullOrEmpty() }
        } catch (error: SecurityException) {
            throw error
        } catch (_: Throwable) {
            emptyList()
        }
    }

    companion object {
        private const val CHANNEL = "smart_bottle/wifi"
        private const val REQUEST_WIFI_SCAN = 10021
        private const val REQUEST_BLE_PERMISSIONS = 10022
    }
}
