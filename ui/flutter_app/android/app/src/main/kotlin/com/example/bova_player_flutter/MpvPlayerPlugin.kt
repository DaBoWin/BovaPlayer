package com.example.bova_player_flutter

import android.app.Activity
import android.content.Context
import android.content.Intent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.PluginRegistry
import org.json.JSONArray
import org.json.JSONObject

/**
 * MPV Player Plugin
 * 启动原生 MpvPlayerActivity 并通过 ActivityResultListener 将最终播放进度、时长与选集索引回传 Flutter。
 */
class MpvPlayerPlugin :
    FlutterPlugin,
    MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    companion object {
        private const val REQUEST_CODE_MPV_PLAYER = 20261
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null
    private var activityBinding: ActivityPluginBinding? = null
    private var lastPositionMs: Long = 0L
    private var lastDurationMs: Long = 0L
    private var lastPlaybackState: Map<String, Any?> = emptyMap()
    private var isPlayerRunning = false

    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "com.bovaplayer/mpv")
        channel.setMethodCallHandler(this)
        MpvPlayerActivity.playbackListener = { method, state ->
            lastPlaybackState = state
            lastPositionMs = (state["positionMs"] as? Number)?.toLong() ?: lastPositionMs
            lastDurationMs = (state["durationMs"] as? Number)?.toLong() ?: lastDurationMs
            channel.invokeMethod(method, state)
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> {
                val url = call.argument<String>("url")
                val title = call.argument<String>("title") ?: "视频"
                val httpHeaders = call.argument<Map<String, String>>("httpHeaders")
                val subtitles = call.argument<List<Map<String, String>>>("subtitles")
                val startPositionMs = call.argument<Number>("startPositionMs")?.toLong() ?: 0L
                val hardwareDecode = call.argument<Boolean>("hardwareDecode") ?: true
                val audioFilter = call.argument<String>("audioFilter") ?: ""
                val audioChannels = call.argument<String>("audioChannels") ?: "auto-safe"
                val isPro = call.argument<Boolean>("isPro") ?: false
                val itemId = call.argument<String>("itemId")
                val serverUrl = call.argument<String>("serverUrl")
                val accessToken = call.argument<String>("accessToken")
                val userId = call.argument<String>("userId")
                val playlist = call.argument<List<Map<String, Any?>>>("playlist")
                val playlistIndex = call.argument<Number>("playlistIndex")?.toInt() ?: -1

                if (url == null) {
                    result.error("NO_URL", "URL is required", null)
                    return
                }

                val currentActivity = activity
                if (currentActivity == null) {
                    result.error("NO_ACTIVITY", "Activity not available", null)
                    return
                }

                val intent = Intent(currentActivity, MpvPlayerActivity::class.java).apply {
                    putExtra(MpvPlayerActivity.EXTRA_URL, url)
                    putExtra(MpvPlayerActivity.EXTRA_TITLE, title)
                    putExtra(MpvPlayerActivity.EXTRA_START_POSITION_MS, startPositionMs)
                    putExtra(MpvPlayerActivity.EXTRA_HWDEC, hardwareDecode)
                    putExtra(MpvPlayerActivity.EXTRA_AUDIO_FILTER, audioFilter)
                    putExtra(MpvPlayerActivity.EXTRA_AUDIO_CHANNELS, audioChannels)
                    putExtra(MpvPlayerActivity.EXTRA_IS_PRO, isPro)
                    if (!itemId.isNullOrBlank()) putExtra(MpvPlayerActivity.EXTRA_ITEM_ID, itemId)
                    if (!serverUrl.isNullOrBlank()) putExtra(MpvPlayerActivity.EXTRA_SERVER_URL, serverUrl)
                    if (!accessToken.isNullOrBlank()) putExtra(MpvPlayerActivity.EXTRA_ACCESS_TOKEN, accessToken)
                    if (!userId.isNullOrBlank()) putExtra(MpvPlayerActivity.EXTRA_USER_ID, userId)
                    putExtra(MpvPlayerActivity.EXTRA_PLAYLIST_INDEX, playlistIndex)
                    if (httpHeaders != null) {
                        putExtra(MpvPlayerActivity.EXTRA_HEADERS, HashMap(httpHeaders))
                    }
                    if (subtitles != null) {
                        val subtitleList = ArrayList<HashMap<String, String>>()
                        subtitles.forEach { sub ->
                            val map = HashMap<String, String>()
                            sub.forEach { (key, value) ->
                                map[key] = value.toString()
                            }
                            subtitleList.add(map)
                        }
                        putExtra(MpvPlayerActivity.EXTRA_SUBTITLES, subtitleList)
                    }
                    if (!playlist.isNullOrEmpty()) {
                        val arr = JSONArray()
                        playlist.forEach { item ->
                            arr.put(JSONObject(item))
                        }
                        putExtra(MpvPlayerActivity.EXTRA_PLAYLIST_JSON, arr.toString())
                    }
                }

                @Suppress("DEPRECATION")
                currentActivity.startActivityForResult(intent, REQUEST_CODE_MPV_PLAYER)
                isPlayerRunning = true
                lastPositionMs = startPositionMs
                lastDurationMs = 0L
                lastPlaybackState = mapOf(
                    "positionMs" to startPositionMs,
                    "durationMs" to 0L,
                    "playlistIndex" to playlistIndex
                )
                result.success(null)
            }
            "dispose" -> {
                MpvPlayerActivity.activeInstance?.get()?.finishWithResult()
                result.success(null)
            }
            "getPlaybackState" -> {
                result.success(lastPlaybackState + ("isRunning" to isPlayerRunning))
            }
            "getPosition" -> {
                result.success(lastPositionMs)
            }
            "getDuration" -> {
                result.success(lastDurationMs)
            }
            else -> {
                result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE_MPV_PLAYER) return false
        val posMs = data?.getLongExtra(MpvPlayerActivity.RESULT_POSITION, lastPositionMs) ?: lastPositionMs
        val durMs = data?.getLongExtra(MpvPlayerActivity.RESULT_DURATION, lastDurationMs) ?: lastDurationMs
        val finalIdx = data?.getIntExtra(MpvPlayerActivity.RESULT_PLAYLIST_INDEX, -1)
            ?: (lastPlaybackState["playlistIndex"] as? Number)?.toInt() ?: -1
        val finalItemId = data?.getStringExtra(MpvPlayerActivity.RESULT_ITEM_ID)
        lastPositionMs = posMs
        lastDurationMs = durMs
        isPlayerRunning = false
        lastPlaybackState = lastPlaybackState + mapOf(
            "positionMs" to posMs, "durationMs" to durMs,
            "playlistIndex" to finalIdx, "itemId" to finalItemId, "isPaused" to true
        )
        channel.invokeMethod(
            "onMpvClosed",
            lastPlaybackState
        )
        return true
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        MpvPlayerActivity.playbackListener = null
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
        activity = null
    }
}
