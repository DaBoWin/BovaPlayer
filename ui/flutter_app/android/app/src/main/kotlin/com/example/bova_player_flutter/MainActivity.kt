package com.example.bova_player_flutter

import android.content.pm.ActivityInfo
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val SMB_CHANNEL = "com.bovaplayer/smb"
    private val WEBOX_JS_CHANNEL = "com.bovaplayer/webox_js"
    private lateinit var smbHandler: SMBHandler
    private lateinit var weboxJsRuntime: WeBoxJsRuntime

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
    }

    override fun onDestroy() {
        if (::weboxJsRuntime.isInitialized) {
            weboxJsRuntime.dispose()
        }
        super.onDestroy()
    }
}
