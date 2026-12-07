package com.example.bova_player_flutter

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URL
import java.net.URLEncoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.zip.GZIPInputStream
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

class WeBoxJsRuntime(private val context: Context) {
    private data class WebViewSession(
        val hash: Int,
        val webView: WebView,
        var ready: Boolean = false,
        val pendingJs: MutableList<String> = mutableListOf()
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val httpExecutor = Executors.newCachedThreadPool()
    private val pendingCalls = ConcurrentHashMap<Int, MethodChannel.Result>()
    private val callSeq = AtomicInteger(0)
    private val webViews = HashMap<String, WebViewSession>()
    private val random = SecureRandom()

    fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "invokeWeBox") {
            result.notImplemented()
            return
        }
        val sourceId = call.argument<String>("sourceId")
        val script = call.argument<String>("script")
        val action = call.argument<String>("action")
        val bootstrap = call.argument<String>("bootstrap")
        if (sourceId == null || script == null || action == null || bootstrap == null) {
            result.error("INVALID_ARGS", "Missing WeBox JS parameters", null)
            return
        }
        val paramsMap = call.argument<Map<String, Any?>>("params") ?: emptyMap()
        val settingsMap = call.argument<Map<String, Any?>>("settings") ?: emptyMap()
        val paramsJson = JSONObject(paramsMap).toString()
        val settingsJson = JSONObject(settingsMap).toString()

        mainHandler.post {
            try {
                val session = ensureWebView(sourceId, bootstrap, script)
                val callId = callSeq.incrementAndGet()
                pendingCalls[callId] = result

                mainHandler.postDelayed({
                    val pending = pendingCalls.remove(callId)
                    pending?.success(
                        mapOf(
                            "ok" to false,
                            "code" to "TIMEOUT",
                            "message" to "JS 插件执行超时"
                        )
                    )
                }, 35_000)

                val jsInvoke = "window.__wbx_run_action($callId, ${JSONObject.quote(action)}, ${JSONObject.quote(paramsJson)}, ${JSONObject.quote(settingsJson)});"
                if (session.ready) {
                    session.webView.evaluateJavascript(jsInvoke, null)
                } else {
                    session.pendingJs.add(jsInvoke)
                }
            } catch (e: Exception) {
                result.success(
                    mapOf(
                        "ok" to false,
                        "code" to "JS_INIT_ERROR",
                        "message" to (e.message ?: e.toString())
                    )
                )
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun ensureWebView(sourceId: String, bootstrap: String, script: String): WebViewSession {
        val hash = (bootstrap + "\n" + script).hashCode()
        val cached = webViews[sourceId]
        if (cached != null && cached.hash == hash) {
            return cached
        }
        cached?.webView?.destroy()

        val webView = WebView(context.applicationContext)
        webView.settings.javaScriptEnabled = true
        webView.settings.domStorageEnabled = false
        webView.settings.allowFileAccess = false
        webView.addJavascriptInterface(JsHostBridge(webView), "AndroidWeBoxHost")

        val session = WebViewSession(hash = hash, webView = webView)
        val preamble = """
            window.__wbx_md5 = function(s) { return AndroidWeBoxHost.md5(String(s || "")); };
            window.__wbx_sha256 = function(s) { return AndroidWeBoxHost.sha256(String(s || "")); };
            window.__wbx_b64_encode = function(s) { return AndroidWeBoxHost.base64Encode(String(s || "")); };
            window.__wbx_b64_decode = function(s) { return AndroidWeBoxHost.base64Decode(String(s || "")); };
            window.__wbx_random_hex = function(n) { return AndroidWeBoxHost.randomHex(Number(n || 0)); };
            window.__wbx_hmac = function(a, d, k, o) { return AndroidWeBoxHost.hmac(String(a), String(d), String(k), String(o || "{}")); };
            window.__wbx_aes = function(enc, v, k, iv, o) { return AndroidWeBoxHost.aes(!!enc, String(v), String(k), String(iv || ""), String(o || "{}")); };
            window.__wbx_url_resolve = function(p, b) { return AndroidWeBoxHost.urlResolve(String(p || ""), String(b || "")); };
            window.__wbx_url_origin = function(u) { return AndroidWeBoxHost.urlOrigin(String(u || "")); };
            window.__wbx_http_async = function(id, m, u, o) { AndroidWeBoxHost.httpAsync(Number(id), String(m), String(u), String(o || "{}")); };
            window.__wbx_finish_call = function(id, payload) { AndroidWeBoxHost.finishCall(Number(id), String(payload)); };
        """.trimIndent()

        webView.webViewClient = object : WebViewClient() {
            override fun onPageFinished(view: WebView?, url: String?) {
                if (session.ready) return
                session.ready = true
                webView.evaluateJavascript(preamble + "\n" + bootstrap + "\n" + script) {
                    val queued = session.pendingJs.toList()
                    session.pendingJs.clear()
                    for (js in queued) {
                        webView.evaluateJavascript(js, null)
                    }
                }
            }
        }

        webView.loadDataWithBaseURL(
            "https://localhost/",
            "<!doctype html><html><body></body></html>",
            "text/html",
            "utf-8",
            null
        )

        webViews[sourceId] = session
        return session
    }

    fun dispose() {
        mainHandler.post {
            for (session in webViews.values) {
                session.webView.destroy()
            }
            webViews.clear()
        }
        httpExecutor.shutdownNow()
    }

    inner class JsHostBridge(private val webView: WebView) {
        @JavascriptInterface
        fun md5(input: String): String {
            val md = MessageDigest.getInstance("MD5")
            return md.digest(input.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
        }

        @JavascriptInterface
        fun sha256(input: String): String {
            val md = MessageDigest.getInstance("SHA-256")
            return md.digest(input.toByteArray(Charsets.UTF_8)).joinToString("") { "%02x".format(it) }
        }

        @JavascriptInterface
        fun base64Encode(input: String): String =
            Base64.encodeToString(input.toByteArray(Charsets.UTF_8), Base64.NO_WRAP)

        @JavascriptInterface
        fun base64Decode(input: String): String {
            var s = input.trim().replace('-', '+').replace('_', '/')
            val rem = s.length % 4
            if (rem > 0) s += "=".repeat(4 - rem)
            return try {
                String(Base64.decode(s, Base64.DEFAULT), Charsets.UTF_8)
            } catch (_: Exception) {
                ""
            }
        }

        @JavascriptInterface
        fun randomHex(count: Int): String {
            val n = count.coerceIn(0, 4096)
            val bytes = ByteArray(n)
            random.nextBytes(bytes)
            return bytes.joinToString("") { "%02x".format(it) }
        }

        @JavascriptInterface
        fun hmac(algo: String, dataStr: String, keyStr: String, optsJson: String): String {
            return try {
                val opts = JSONObject(optsJson)
                val inEnc = opts.optString("inputEncoding", "utf8").lowercase()
                val keyEnc = opts.optString("keyEncoding", "utf8").lowercase()
                val outEnc = opts.optString("outputEncoding", "hex").lowercase()
                val msg = decodeInput(dataStr, inEnc)
                val key = decodeInput(keyStr, keyEnc)
                val macAlgo = if (algo.equals("SHA512", ignoreCase = true)) "HmacSHA512" else "HmacSHA256"
                val mac = Mac.getInstance(macAlgo)
                mac.init(SecretKeySpec(key, macAlgo))
                encodeOutput(mac.doFinal(msg), outEnc)
            } catch (_: Exception) {
                ""
            }
        }

        @JavascriptInterface
        fun aes(encrypt: Boolean, valStr: String, keyStr: String, ivStr: String, optsJson: String): String {
            return try {
                val opts = JSONObject(optsJson)
                val mode = opts.optString("mode", "CBC").uppercase()
                val padding = opts.optString("padding", "Pkcs7").lowercase()
                val inEnc = opts.optString("inputEncoding", "utf8").lowercase()
                val keyEnc = opts.optString("keyEncoding", "utf8").lowercase()
                val ivEnc = opts.optString("ivEncoding", keyEnc).lowercase()
                val outEnc = opts.optString("outputEncoding", if (encrypt) "hex" else "utf8").lowercase()

                val input = decodeInput(valStr, inEnc)
                val key = decodeInput(keyStr, keyEnc)
                val iv = if (ivStr.isEmpty()) ByteArray(0) else decodeInput(ivStr, ivEnc)
                val noPad = padding == "nopadding" || padding == "none"

                val transformation = when (mode) {
                    "ECB" -> if (noPad) "AES/ECB/NoPadding" else "AES/ECB/PKCS5Padding"
                    "CTR" -> "AES/CTR/NoPadding"
                    else -> if (noPad) "AES/CBC/NoPadding" else "AES/CBC/PKCS5Padding"
                }
                val cipher = Cipher.getInstance(transformation)
                val opMode = if (encrypt) Cipher.ENCRYPT_MODE else Cipher.DECRYPT_MODE
                val keySpec = SecretKeySpec(key, "AES")
                if (mode == "ECB") {
                    cipher.init(opMode, keySpec)
                } else {
                    cipher.init(opMode, keySpec, IvParameterSpec(iv))
                }
                encodeOutput(cipher.doFinal(input), outEnc)
            } catch (_: Exception) {
                ""
            }
        }

        @JavascriptInterface
        fun urlResolve(path: String, base: String): String {
            val trimmed = path.trim()
            if (trimmed.startsWith("http://") || trimmed.startsWith("https://")) return trimmed
            return try {
                val b = URI(base)
                if (trimmed.startsWith("//")) "${b.scheme}:$trimmed" else b.resolve(trimmed).toString()
            } catch (_: Exception) {
                trimmed
            }
        }

        @JavascriptInterface
        fun urlOrigin(urlStr: String): String {
            return try {
                val u = URI(urlStr)
                val port = if (u.port > 0) ":${u.port}" else ""
                "${u.scheme}://${u.host}$port"
            } catch (_: Exception) {
                ""
            }
        }

        @JavascriptInterface
        fun httpAsync(reqId: Int, method: String, urlStr: String, optionsJson: String) {
            httpExecutor.execute {
                val respObj = JSONObject()
                try {
                    val opts = JSONObject(optionsJson)
                    var initialUrl = urlStr
                    val queryObj = opts.optJSONObject("query")
                    if (queryObj != null && queryObj.length() > 0) {
                        val sb = StringBuilder(initialUrl)
                        var sep = if (initialUrl.contains('?')) '&' else '?'
                        val keys = queryObj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            val v = queryObj.opt(k)?.toString() ?: ""
                            sb.append(sep)
                                .append(URLEncoder.encode(k, "UTF-8"))
                                .append('=')
                                .append(URLEncoder.encode(v, "UTF-8"))
                            sep = '&'
                        }
                        initialUrl = sb.toString()
                    }

                    val timeoutMs = opts.optInt("timeoutMs", 15000).coerceIn(5000, 35000)
                    val requestHeaders = LinkedHashMap<String, String>()
                    var hasContentType = false
                    var hasAcceptEncoding = false
                    val headersObj = opts.optJSONObject("headers")
                    if (headersObj != null) {
                        val keys = headersObj.keys()
                        while (keys.hasNext()) {
                            val k = keys.next()
                            if (k.equals("content-type", ignoreCase = true)) hasContentType = true
                            if (k.equals("accept-encoding", ignoreCase = true)) hasAcceptEncoding = true
                            requestHeaders[k] = headersObj.opt(k)?.toString() ?: ""
                        }
                    }

                    val jsonVal = opts.opt("json")
                    val initialBodyBytes = when {
                        !method.equals("POST", ignoreCase = true) -> ByteArray(0)
                        jsonVal != null && jsonVal != JSONObject.NULL -> {
                            if (!hasContentType) requestHeaders["Content-Type"] = "application/json"
                            jsonVal.toString().toByteArray(Charsets.UTF_8)
                        }
                        opts.has("data") -> opts.optString("data", "").toByteArray(Charsets.UTF_8)
                        else -> ByteArray(0)
                    }

                    val maxAttempts = if (method.equals("GET", ignoreCase = true)) 2 else 1
                    var lastIoError: IOException? = null
                    var succeeded = false

                    for (attempt in 0 until maxAttempts) {
                        try {
                            var currentUrl = initialUrl
                            var currentMethod = method.uppercase()
                            var currentBody = initialBodyBytes
                            var redirectCount = 0

                            while (true) {
                                val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                                    requestMethod = currentMethod
                                    connectTimeout = timeoutMs
                                    readTimeout = timeoutMs
                                    instanceFollowRedirects = false
                                }
                                try {
                                    for ((k, v) in requestHeaders) {
                                        if (attempt > 0 && k.equals("connection", ignoreCase = true)) continue
                                        conn.setRequestProperty(k, v)
                                    }
                                    if (!hasAcceptEncoding) {
                                        conn.setRequestProperty("Accept-Encoding", "gzip")
                                    }
                                    if (attempt > 0) {
                                        conn.setRequestProperty("Connection", "close")
                                    }

                                    if (currentMethod == "POST") {
                                        conn.doOutput = true
                                        if (currentBody.isNotEmpty()) {
                                            conn.outputStream.use { it.write(currentBody) }
                                        }
                                    }

                                    val status = conn.responseCode
                                    val location = conn.getHeaderField("Location")
                                    if (status in listOf(301, 302, 303, 307, 308) &&
                                        !location.isNullOrBlank() &&
                                        redirectCount < 5
                                    ) {
                                        val nextUrl = URL(URL(currentUrl), location).toString()
                                        if (status == 301 || status == 302 || status == 303) {
                                            currentMethod = "GET"
                                            currentBody = ByteArray(0)
                                        }
                                        currentUrl = nextUrl
                                        redirectCount++
                                        continue
                                    }

                                    val rawStream = if (status in 200..399) {
                                        conn.inputStream
                                    } else {
                                        conn.errorStream ?: conn.inputStream
                                    }
                                    val contentEncoding = conn.contentEncoding?.lowercase() ?: ""
                                    val out = ByteArrayOutputStream()
                                    if (rawStream != null) {
                                        val effectiveStream = if (contentEncoding.contains("gzip")) {
                                            GZIPInputStream(rawStream)
                                        } else {
                                            rawStream
                                        }
                                        effectiveStream.use { input ->
                                            val buf = ByteArray(8192)
                                            while (true) {
                                                val n = input.read(buf)
                                                if (n <= 0) break
                                                out.write(buf, 0, n)
                                            }
                                        }
                                    }

                                    val respHeaders = JSONObject()
                                    for ((k, v) in conn.headerFields) {
                                        if (k != null && v.isNotEmpty()) {
                                            respHeaders.put(k.lowercase(), v.joinToString(", "))
                                        }
                                    }
                                    respObj.put("status", status)
                                    respObj.put("headers", respHeaders)
                                    respObj.put("url", conn.url.toString())
                                    respObj.put("data", String(out.toByteArray(), Charsets.UTF_8))
                                    succeeded = true
                                    break
                                } finally {
                                    conn.disconnect()
                                }
                            }
                            if (succeeded) break
                        } catch (ioe: IOException) {
                            lastIoError = ioe
                            if (attempt + 1 >= maxAttempts) {
                                throw ioe
                            }
                        }
                    }

                    if (!succeeded && lastIoError != null) {
                        throw lastIoError
                    }
                } catch (e: Exception) {
                    respObj.put("error", e.message ?: e.toString())
                }

                val payloadLiteral = JSONObject.quote(respObj.toString())
                mainHandler.post {
                    webView.evaluateJavascript("window.__wbx_http_resolve($reqId, null, $payloadLiteral);", null)
                }
            }
        }

        @JavascriptInterface
        fun finishCall(callId: Int, jsonPayload: String) {
            val pending = pendingCalls.remove(callId) ?: return
            mainHandler.post {
                try {
                    val map = jsonToMap(JSONObject(jsonPayload))
                    pending.success(map)
                } catch (e: Exception) {
                    pending.success(mapOf("ok" to false, "code" to "INVALID_RESPONSE", "message" to (e.message ?: "Parse error")))
                }
            }
        }

        private fun decodeInput(raw: String, enc: String): ByteArray {
            return when (enc) {
                "hex" -> {
                    val clean = raw.trim()
                    ByteArray(clean.length / 2) { i -> clean.substring(i * 2, i * 2 + 2).toInt(16).toByte() }
                }
                "base64" -> {
                    var s = raw.trim().replace('-', '+').replace('_', '/')
                    val rem = s.length % 4
                    if (rem > 0) s += "=".repeat(4 - rem)
                    Base64.decode(s, Base64.DEFAULT)
                }
                else -> raw.toByteArray(Charsets.UTF_8)
            }
        }

        private fun encodeOutput(bytes: ByteArray, enc: String): String {
            return when (enc) {
                "hex" -> bytes.joinToString("") { "%02x".format(it) }
                "base64" -> Base64.encodeToString(bytes, Base64.NO_WRAP)
                else -> String(bytes, Charsets.UTF_8)
            }
        }

        private fun jsonToMap(obj: JSONObject): Map<String, Any?> {
            val map = HashMap<String, Any?>()
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val v = obj.opt(k)
                map[k] = when (v) {
                    JSONObject.NULL -> null
                    is JSONObject -> jsonToMap(v)
                    is JSONArray -> jsonToList(v)
                    else -> v
                }
            }
            return map
        }

        private fun jsonToList(arr: JSONArray): List<Any?> {
            val list = ArrayList<Any?>(arr.length())
            for (i in 0 until arr.length()) {
                val v = arr.opt(i)
                list.add(
                    when (v) {
                        JSONObject.NULL -> null
                        is JSONObject -> jsonToMap(v)
                        is JSONArray -> jsonToList(v)
                        else -> v
                    }
                )
            }
            return list
        }
    }
}
