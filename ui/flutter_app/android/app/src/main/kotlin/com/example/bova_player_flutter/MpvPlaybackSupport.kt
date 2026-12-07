package com.example.bova_player_flutter

import `is`.xyz.mpv.MPVNode
import org.json.JSONObject
import java.util.Locale

internal fun isMultiThreadProxyUrl(url: String?): Boolean {
    if (url.isNullOrBlank()) return false
    val uri = runCatching { java.net.URI(url.trim()) }.getOrNull() ?: return false
    val host = uri.host?.lowercase(Locale.ROOT) ?: return false
    if (host != "127.0.0.1" && host != "localhost") return false
    val path = uri.path ?: return false
    return path.startsWith("/quark/") || path.startsWith("/lazy/")
}

internal fun shouldAutoAdvanceMpvEpisode(
    fileLoaded: Boolean,
    positionSec: Double,
    durationSec: Double,
    currentIndex: Int,
    playlistSize: Int
): Boolean {
    if (!fileLoaded) return false
    if (playlistSize <= 1 || currentIndex < 0 || currentIndex + 1 >= playlistSize) return false
    if (!durationSec.isFinite() || !positionSec.isFinite()) return false
    // 防止流解析失败或极短异常文件触发连续跳集（与 macOS/Windows 对齐）
    if (durationSec <= 3.0 || positionSec < 1.0) return false
    return positionSec >= durationSec - 2.5
}

internal fun formatByteRate(bytesPerSecond: Double): String {
    if (!bytesPerSecond.isFinite() || bytesPerSecond < 0.0) return "--"
    return when {
        bytesPerSecond < 1024 -> "${bytesPerSecond.toInt()} B/s"
        bytesPerSecond < 1024 * 1024 -> String.format(Locale.ROOT, "%.1f KB/s", bytesPerSecond / 1024)
        else -> String.format(Locale.ROOT, "%.2f MB/s", bytesPerSecond / (1024 * 1024))
    }
}

internal fun sampleMpvInputSpeed(readProperty: (String) -> Double?): String {
    val bytesPerSecond = sequenceOf("demuxer-cache-state/raw-input-rate", "cache-speed")
        .mapNotNull { property -> runCatching { readProperty(property) }.getOrNull() }
        .firstOrNull { it.isFinite() && it >= 0.0 } ?: return "--"
    return formatByteRate(bytesPerSecond)
}

internal fun mpvHttpHeaderFields(headers: Map<String, String>): MPVNode.ArrayNode {
    val fields = headers.filterKeys {
        !it.equals("user-agent", true) && !it.equals("referer", true) && !it.equals("referrer", true)
    }.map { (key, value) -> MPVNode.StringNode("$key: $value") }
    return MPVNode.ArrayNode(fields.toTypedArray())
}

internal fun normalizeEmbyApiBase(serverUrl: String): String {
    val clean = serverUrl.trim().trimEnd('/')
    if (clean.isEmpty()) return ""
    return if (clean.lowercase(Locale.ROOT).endsWith("/emby")) clean else "$clean/emby"
}

internal fun buildEmbyPlaybackInfoUrl(
    serverUrl: String,
    itemId: String,
    accessToken: String,
    userId: String? = null
): String {
    val embyApi = normalizeEmbyApiBase(serverUrl)
    if (embyApi.isEmpty() || itemId.isBlank() || accessToken.isBlank()) return ""
    val userQuery = if (!userId.isNullOrBlank()) "UserId=$userId&" else ""
    return "$embyApi/Items/$itemId/PlaybackInfo?${userQuery}api_key=$accessToken"
}

internal fun parseEmbyPlaybackSubtitles(
    jsonBody: String,
    serverUrl: String,
    itemId: String,
    accessToken: String
): List<Map<String, String>> {
    val embyApi = normalizeEmbyApiBase(serverUrl)
    if (embyApi.isEmpty() || itemId.isBlank() || accessToken.isBlank() || jsonBody.isBlank()) {
        return emptyList()
    }
    val root = runCatching { JSONObject(jsonBody) }.getOrNull() ?: return emptyList()
    val sources = root.optJSONArray("MediaSources") ?: return emptyList()
    if (sources.length() == 0) return emptyList()
    val mediaSource = sources.optJSONObject(0) ?: return emptyList()
    val mediaSourceId = mediaSource.optString("Id").ifBlank { itemId }
    val streams = mediaSource.optJSONArray("MediaStreams") ?: return emptyList()

    val result = mutableListOf<Map<String, String>>()
    for (i in 0 until streams.length()) {
        val raw = streams.optJSONObject(i) ?: continue
        if (raw.optString("Type") != "Subtitle") continue
        if (!raw.has("Index") || raw.isNull("Index")) continue
        val subIdx = raw.optInt("Index", -1)
        if (subIdx < 0) continue
        val codec = raw.optString("Codec", "srt").lowercase(Locale.ROOT)
        if (codec == "pgssub" || codec == "dvdsub" || codec == "dvbsub") continue
        val ext = when (codec) {
            "ass", "ssa" -> codec
            "vtt", "webvtt" -> "vtt"
            else -> "srt"
        }
        val title = raw.optString("DisplayTitle").ifBlank {
            raw.optString("Title").ifBlank { "外挂字幕 $subIdx" }
        }
        val lang = raw.optString("Language").ifBlank { "und" }
        val subUrl = "$embyApi/Videos/$itemId/$mediaSourceId/Subtitles/$subIdx/0/Stream.$ext?api_key=$accessToken"
        result.add(
            mapOf(
                "title" to title,
                "language" to lang,
                "url" to subUrl
            )
        )
    }
    return result
}

internal fun formatMpvMediaInfoSummary(
    width: Int?,
    height: Int?,
    fps: Double?,
    videoCodec: String?,
    hwdecCurrent: String?,
    hardwareDecodeEnabled: Boolean,
    audioCodec: String?,
    audioChannels: Int?,
    networkSpeed: String,
    subtitleDelaySec: Double,
    audioFilter: String,
    isMultiThreadProxied: Boolean = false
): String {
    val lines = mutableListOf<String>()
    val resText = if ((width ?: 0) > 0 && (height ?: 0) > 0) "${width}x${height}" else "未知"
    val fpsText = if (fps != null && fps.isFinite() && fps > 0.0) {
        String.format(Locale.ROOT, " @ %.2f fps", fps)
    } else {
        ""
    }
    lines.add("分辨率: $resText$fpsText")

    val vCodec = videoCodec?.trim().orEmpty().uppercase(Locale.ROOT).ifEmpty { "未知" }
    val hwLabel = when {
        !hardwareDecodeEnabled -> "软解"
        !hwdecCurrent.isNullOrBlank() && hwdecCurrent != "no" -> "硬解 ($hwdecCurrent)"
        else -> "软解/自动"
    }
    lines.add("视频编码: $vCodec ($hwLabel)")

    val aCodec = audioCodec?.trim().orEmpty().uppercase(Locale.ROOT).ifEmpty { "未知" }
    val chText = if ((audioChannels ?: 0) > 0) " (${audioChannels}ch)" else ""
    lines.add("音频编码: $aCodec$chText")
    val speedSuffix = if (isMultiThreadProxied) " (多线程加速)" else ""
    lines.add("网络速率: ${networkSpeed.ifBlank { "--" }}$speedSuffix")

    if (kotlin.math.abs(subtitleDelaySec) >= 0.05) {
        lines.add(String.format(Locale.ROOT, "字幕偏移: %.1fs", subtitleDelaySec))
    }
    if (audioFilter.isNotBlank()) {
        lines.add("音频增强: 已启用")
    }
    return lines.joinToString("\n")
}
