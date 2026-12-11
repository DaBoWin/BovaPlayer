package com.example.bova_player_flutter

import android.net.TrafficStats
import android.os.Process
import android.os.SystemClock
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val SMB_CHANNEL = "com.bovaplayer/smb"
    private val WEBOX_JS_CHANNEL = "com.bovaplayer/webox_js"
    private val NETWORK_SPEED_CHANNEL = "com.bovaplayer/network_speed"
    private lateinit var smbHandler: SMBHandler
    private lateinit var weboxJsRuntime: WeBoxJsRuntime
    private val networkSpeedTracker = RollingNetworkSpeedTracker()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 注册 MPV 播放器插件
        flutterEngine.plugins.add(MpvPlayerPlugin())

        // 注册 SMB Channel
        smbHandler = SMBHandler()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SMB_CHANNEL).setMethodCallHandler { call, result ->
            smbHandler.handleMethodCall(call.method, call.arguments as? Map<String, Any>, result)
        }

        // 注册 WeBox JS 运行时通道
        weboxJsRuntime = WeBoxJsRuntime(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WEBOX_JS_CHANNEL).setMethodCallHandler { call, result ->
            weboxJsRuntime.handleCall(call, result)
        }

        // 注册 Android 实时网速通道（供 MDK 播放页使用，与 macOS/Windows 对齐）
        val initialRx = TrafficStats.getUidRxBytes(Process.myUid())
            .takeIf { it != TrafficStats.UNSUPPORTED.toLong() && it >= 0L }
        networkSpeedTracker.reset(SystemClock.elapsedRealtime(), initialRx)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_SPEED_CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "getNetworkSpeed") {
                val uidRx = TrafficStats.getUidRxBytes(Process.myUid())
                    .takeIf { it != TrafficStats.UNSUPPORTED.toLong() && it >= 0L }
                val rate = networkSpeedTracker.sampleBytesPerSec(
                    nowMs = SystemClock.elapsedRealtime(),
                    uidRxBytes = uidRx,
                    mpvBytesPerSec = null,
                    isMultiThreadProxied = false
                ) ?: 0.0
                result.success(rate)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        if (::weboxJsRuntime.isInitialized) {
            weboxJsRuntime.dispose()
        }
        super.onDestroy()
    }
}
