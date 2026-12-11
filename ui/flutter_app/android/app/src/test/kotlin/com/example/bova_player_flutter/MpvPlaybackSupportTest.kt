package com.example.bova_player_flutter

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class MpvPlaybackSupportTest {
    @Test
    fun inputSpeedUsesActualBytesWithoutReadingPlaybackOrBufferPosition() {
        val properties = mutableListOf<String>()
        val result = sampleMpvInputSpeed { property ->
            properties.add(property)
            40.0 * 1024 * 1024
        }
        assertEquals("40.00 MB/s", result)
        assertEquals(listOf("demuxer-cache-state/raw-input-rate"), properties)
    }

    @Test
    fun inputSpeedFallsBackToActualCacheSpeedOnUnsupportedProperty() {
        val result = sampleMpvInputSpeed { property ->
            if (property == "cache-speed") 5.0 * 1024 * 1024 else error("unsupported")
        }
        assertEquals("5.00 MB/s", result)
    }

    @Test
    fun missingOrInvalidRatesDoNotInventThroughput() {
        for (rate in listOf(null, -1.0, Double.NaN, Double.POSITIVE_INFINITY)) {
            assertEquals("--", sampleMpvInputSpeed { rate })
        }
        assertEquals("0 B/s", sampleMpvInputSpeed { 0.0 })
    }

    @Test
    fun headerArrayPreservesCommasBackslashesAndEpisodeAuthentication() {
        val headers = mpvHttpHeaderFields(linkedMapOf(
            "USER-AGENT" to "fixture, agent",
            "Referer" to "https://fixture/episode-two",
            "Authorization" to "Bearer episode-two",
            "X-Fixture" to "comma, slash\\ 中文"
        ))
        assertEquals(listOf("Authorization: Bearer episode-two", "X-Fixture: comma, slash\\ 中文"),
            headers.asArray()!!.map { it.asString() })
        assertTrue(mpvHttpHeaderFields(emptyMap()).asArray()!!.isEmpty())
    }

    @Test
    fun embyPlaybackInfoUrlAndSubtitlesMatchDesktopMdkBehavior() {
        assertEquals(
            "https://emby.example/emby/Items/ep2/PlaybackInfo?UserId=u1&api_key=tok",
            buildEmbyPlaybackInfoUrl("https://emby.example/", "ep2", "tok", "u1")
        )
        assertEquals(
            "https://emby.example/emby/Items/ep2/PlaybackInfo?api_key=tok",
            buildEmbyPlaybackInfoUrl("https://emby.example/emby/", "ep2", "tok", null)
        )

        val json = """
            {
              "MediaSources": [
                {
                  "Id": "ms_2",
                  "MediaStreams": [
                    {"Type": "Video", "Index": 0, "Codec": "hevc"},
                    {"Type": "Subtitle", "Index": 2, "Codec": "pgssub", "DisplayTitle": "PGS"},
                    {"Type": "Subtitle", "Index": 3, "Codec": "ass", "DisplayTitle": "简中特效", "Language": "chi"},
                    {"Type": "Subtitle", "Index": 4, "Codec": "subrip", "Title": "English", "Language": "eng"}
                  ]
                }
              ]
            }
        """.trimIndent()
        val subs = parseEmbyPlaybackSubtitles(json, "https://emby.example", "ep2", "tok")
        assertEquals(2, subs.size)
        assertEquals("简中特效", subs[0]["title"])
        assertEquals("chi", subs[0]["language"])
        assertEquals("https://emby.example/emby/Videos/ep2/ms_2/Subtitles/3/0/Stream.ass?api_key=tok", subs[0]["url"])
        assertEquals("English", subs[1]["title"])
        assertEquals("https://emby.example/emby/Videos/ep2/ms_2/Subtitles/4/0/Stream.srt?api_key=tok", subs[1]["url"])
    }

    @Test
    fun mediaInfoSummaryFormatsKnownAndMissingPropertiesSafely() {
        val full = formatMpvMediaInfoSummary(
            width = 3840,
            height = 2160,
            fps = 23.976,
            videoCodec = "hevc",
            hwdecCurrent = "mediacodec-copy",
            hardwareDecodeEnabled = true,
            audioCodec = "eac3",
            audioChannels = 6,
            networkSpeed = "12.50 MB/s",
            subtitleDelaySec = 0.5,
            audioFilter = "lavfi=[loudnorm=I=-16:TP=-1.5:LRA=11]"
        )
        assertTrue(full.contains("分辨率: 3840x2160 @ 23.98 fps"))
        assertTrue(full.contains("视频编码: HEVC (硬解 (mediacodec-copy))"))
        assertTrue(full.contains("音频编码: EAC3 (6ch)"))
        assertTrue(full.contains("网络速率: 12.50 MB/s"))
        assertTrue(full.contains("字幕偏移: 0.5s"))
        assertTrue(full.contains("音频增强: 已启用"))

        val minimal = formatMpvMediaInfoSummary(
            width = null,
            height = null,
            fps = Double.NaN,
            videoCodec = null,
            hwdecCurrent = null,
            hardwareDecodeEnabled = false,
            audioCodec = null,
            audioChannels = null,
            networkSpeed = "",
            subtitleDelaySec = 0.0,
            audioFilter = ""
        )
        assertTrue(minimal.contains("分辨率: 未知"))
        assertTrue(minimal.contains("视频编码: 未知 (软解)"))
        assertTrue(minimal.contains("网络速率: --"))
        assertTrue(!minimal.contains("NaN"))
        assertTrue(!minimal.contains("音频增强"))

        val proxied = formatMpvMediaInfoSummary(
            width = 1920,
            height = 1080,
            fps = 24.0,
            videoCodec = "h264",
            hwdecCurrent = "mediacodec-copy",
            hardwareDecodeEnabled = true,
            audioCodec = "aac",
            audioChannels = 2,
            networkSpeed = "9.20 MB/s",
            subtitleDelaySec = 0.0,
            audioFilter = "",
            isMultiThreadProxied = true
        )
        assertTrue(proxied.contains("网络速率: 9.20 MB/s (多线程加速)"))
    }

    @Test
    fun detectsMultiThreadProxyUrlsAndGuardsAutoAdvanceOnInvalidOrShortStreams() {
        assertTrue(isMultiThreadProxyUrl("http://127.0.0.1:54321/quark/abc/S02E01.mp4"))
        assertTrue(isMultiThreadProxyUrl("http://localhost:54321/lazy/ep2/S02E02.mkv"))
        assertTrue(!isMultiThreadProxyUrl("https://cdn.uc.cn/video.m3u8"))
        assertTrue(!isMultiThreadProxyUrl("http://127.0.0.1:54321/other/video.mp4"))

        // 未真正起播或极短/异常流绝不可连续跳集
        assertTrue(!shouldAutoAdvanceMpvEpisode(false, 0.0, 0.0, 0, 8))
        assertTrue(!shouldAutoAdvanceMpvEpisode(true, 0.2, 2.0, 0, 8))
        assertTrue(!shouldAutoAdvanceMpvEpisode(true, 0.0, 2700.0, 0, 8))
        assertTrue(!shouldAutoAdvanceMpvEpisode(true, 1200.0, 2700.0, 0, 8))
        // 正常播至片尾才自动切下一集
        assertTrue(shouldAutoAdvanceMpvEpisode(true, 2698.5, 2700.0, 0, 8))
        assertTrue(!shouldAutoAdvanceMpvEpisode(true, 2698.5, 2700.0, 7, 8))
    }

    @Test
    fun rollingNetworkSpeedTrackerSmoothsBurstsAndAvoidsZeroFlashes() {
        val tracker = RollingNetworkSpeedTracker(minSampleIntervalMs = 950L, windowMs = 3000L)
        tracker.reset(nowMs = 0L, initialUidRxBytes = 0L)

        // 首次 1s 突发拉取 6 MB -> 6.00 MB/s
        assertEquals(
            "6.00 MB/s",
            tracker.sampleFormatted(
                nowMs = 1000L,
                uidRxBytes = 6L * 1024 * 1024,
                mpvBytesPerSec = 0.0,
                isMultiThreadProxied = true,
                fileLoaded = true
            )
        )

        // 500ms 内的定时器心跳（<950ms）保持上次网速，绝不穿透回退为 0 B/s
        assertEquals(
            "6.00 MB/s",
            tracker.sampleFormatted(
                nowMs = 1500L,
                uidRxBytes = 6L * 1024 * 1024,
                mpvBytesPerSec = 0.0,
                isMultiThreadProxied = true,
                fileLoaded = true
            )
        )

        // 第 2 秒内核 eBPF 暂未刷新增量（delta=0），滑动窗口平滑显示 3.00 MB/s 而非闪成 0 B/s
        assertEquals(
            "3.00 MB/s",
            tracker.sampleFormatted(
                nowMs = 2000L,
                uidRxBytes = 6L * 1024 * 1024,
                mpvBytesPerSec = 0.0,
                isMultiThreadProxied = true,
                fileLoaded = true
            )
        )

        // 第 3 秒继续突发拉取 6 MB（累计 12 MB / 3s = 4.00 MB/s）
        assertEquals(
            "4.00 MB/s",
            tracker.sampleFormatted(
                nowMs = 3000L,
                uidRxBytes = 12L * 1024 * 1024,
                mpvBytesPerSec = 0.0,
                isMultiThreadProxied = true,
                fileLoaded = true
            )
        )

        // 连续超过 3 秒完全无流量（如暂停或预缓冲彻底停止）后自然回落到 0 B/s
        tracker.sampleFormatted(4000L, 12L * 1024 * 1024, 0.0, true, true)
        tracker.sampleFormatted(5000L, 12L * 1024 * 1024, 0.0, true, true)
        tracker.sampleFormatted(6000L, 12L * 1024 * 1024, 0.0, true, true)
        assertEquals(
            "0 B/s",
            tracker.sampleFormatted(
                nowMs = 7000L,
                uidRxBytes = 12L * 1024 * 1024,
                mpvBytesPerSec = 0.0,
                isMultiThreadProxied = true,
                fileLoaded = true
            )
        )
    }
}
