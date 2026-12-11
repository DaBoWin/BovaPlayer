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

internal fun isNetworkMediaUrl(url: String?): Boolean {
    if (url.isNullOrBlank()) return false
    val lower = url.trim().lowercase(Locale.ROOT)
    return lower.startsWith("http://") ||
        lower.startsWith("https://") ||
        lower.startsWith("rtsp://") ||
        lower.startsWith("rtmp://") ||
        lower.startsWith("smb://") ||
        lower.startsWith("ftp://")
}

internal fun readMpvInputSpeedBytesPerSec(readProperty: (String) -> Double?): Double? {
    return sequenceOf("demuxer-cache-state/raw-input-rate", "cache-speed")
        .mapNotNull { property -> runCatching { readProperty(property) }.getOrNull() }
        .firstOrNull { it.isFinite() && it >= 0.0 }
}

internal fun sampleMpvInputSpeed(readProperty: (String) -> Double?): String {
    val bytesPerSecond = readMpvInputSpeedBytesPerSec(readProperty) ?: return "--"
    return formatByteRate(bytesPerSecond)
}

/**
 * 基于滑动时间窗的真实网速采样器。
 *
 * Android 上 `TrafficStats.getUidRxBytes` 受内核 eBPF 刷新节奏影响，且多线程分片预取与
 * MPV `raw-input-rate` 均为突发拉流；按 500ms 瞬时差分展示会导致在高速与 0 B/s 间剧烈闪烁。
 * 本采样器按 >=950ms 节流采样，在 3 秒滑动窗口内按真实字节增量计算平滑速率；
 * 仅当整个窗口内均无有效流量时自然回落至 0 B/s，绝不伪造网速。
 */
internal class RollingNetworkSpeedTracker(
    private val minSampleIntervalMs: Long = 950L,
    private val windowMs: Long = 3000L
) {
    private data class ByteSample(val timeMs: Long, val totalBytes: Long)
    private data class RateSample(val timeMs: Long, val bytesPerSec: Double)

    private val uidSamples = ArrayDeque<ByteSample>()
    private val mpvSamples = ArrayDeque<RateSample>()
    private var lastUpdateMs: Long = -1L
    private var lastRateBytesPerSec: Double? = null
    private var lastFormattedSpeed: String? = null

    fun reset(nowMs: Long, initialUidRxBytes: Long? = null) {
        uidSamples.clear()
        mpvSamples.clear()
        lastUpdateMs = -1L
        lastRateBytesPerSec = null
        lastFormattedSpeed = null
        if (initialUidRxBytes != null && initialUidRxBytes >= 0L) {
            uidSamples.addLast(ByteSample(nowMs, initialUidRxBytes))
        }
    }

    fun sampleBytesPerSec(
        nowMs: Long,
        uidRxBytes: Long?,
        mpvBytesPerSec: Double?,
        isMultiThreadProxied: Boolean
    ): Double? {
        if (lastUpdateMs >= 0L && nowMs - lastUpdateMs < minSampleIntervalMs) {
            return lastRateBytesPerSec
        }
        lastUpdateMs = nowMs

        var uidRate: Double? = null
        if (uidRxBytes != null && uidRxBytes >= 0L) {
            if (uidSamples.isNotEmpty() && uidRxBytes < uidSamples.last().totalBytes) {
                uidSamples.clear()
            }
            uidSamples.addLast(ByteSample(nowMs, uidRxBytes))
            while (uidSamples.size > 2 && nowMs - uidSamples[1].timeMs >= windowMs) {
                uidSamples.removeFirst()
            }
            if (uidSamples.size >= 2) {
                val first = uidSamples.first()
                val spanMs = nowMs - first.timeMs
                if (spanMs >= 400L) {
                    val deltaBytes = (uidRxBytes - first.totalBytes).coerceAtLeast(0L)
                    uidRate = deltaBytes * 1000.0 / spanMs.toDouble()
                }
            }
        }

        var mpvRate: Double? = null
        if (mpvBytesPerSec != null && mpvBytesPerSec.isFinite() && mpvBytesPerSec >= 0.0) {
            mpvSamples.addLast(RateSample(nowMs, mpvBytesPerSec))
            while (mpvSamples.size > 1 && nowMs - mpvSamples.first().timeMs > windowMs) {
                mpvSamples.removeFirst()
            }
            mpvRate = mpvSamples.map { it.bytesPerSec }.average()
        }

        val resolved = when {
            isMultiThreadProxied -> uidRate ?: mpvRate
            uidRate != null && mpvRate != null -> maxOf(uidRate, mpvRate)
            uidRate != null -> uidRate
            else -> mpvRate
        }
        if (resolved != null) {
            lastRateBytesPerSec = resolved
        }
        return resolved
    }

    fun sampleFormatted(
        nowMs: Long,
        uidRxBytes: Long?,
        mpvBytesPerSec: Double?,
        isMultiThreadProxied: Boolean,
        fileLoaded: Boolean
    ): String {
        val rate = sampleBytesPerSec(nowMs, uidRxBytes, mpvBytesPerSec, isMultiThreadProxied)
        if (rate != null) {
            val formatted = formatByteRate(rate)
            lastFormattedSpeed = formatted
            return formatted
        }
        return lastFormattedSpeed ?: if (!fileLoaded) "加载中..." else "--"
    }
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
