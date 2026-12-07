import AppKit
import CommonCrypto
import CoreImage
import CryptoKit
import FlutterMacOS
import Foundation
import JavaScriptCore
import Security

final class WeBoxJsRuntime {
  private let queue = DispatchQueue(label: "com.bovaplayer.webox_js", qos: .userInitiated)
  private var contexts: [String: (hash: Int, ctx: JSContext)] = [:]
  private var callSeq: Int = 0
  private var pendingCalls: [Int: ([String: Any]) -> Void] = [:]

  func handleCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "invokeWeBox":
      handleInvokeWeBox(call, result: result)
    case "decodeImage":
      handleDecodeImage(call, result: result)
    case "generateQrPng":
      handleGenerateQrPng(call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleGenerateQrPng(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let text = args["text"] as? String,
          let data = text.data(using: .utf8),
          let filter = CIFilter(name: "CIQRCodeGenerator") else {
      result(nil)
      return
    }
    filter.setValue(data, forKey: "inputMessage")
    filter.setValue("M", forKey: "inputCorrectionLevel")
    guard let output = filter.outputImage else {
      result(nil)
      return
    }
    let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
    let rep = NSBitmapImageRep(ciImage: scaled)
    guard let png = rep.representation(using: .png, properties: [:]) else {
      result(nil)
      return
    }
    result(FlutterStandardTypedData(bytes: png))
  }

  private func handleInvokeWeBox(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let sourceId = args["sourceId"] as? String,
          let script = args["script"] as? String,
          let action = args["action"] as? String else {
      result(FlutterError(code: "INVALID_ARGS", message: "Missing WeBox JS parameters", details: nil))
      return
    }
    let params = args["params"] as? [String: Any] ?? [:]
    let settings = args["settings"] as? [String: Any] ?? [:]

    queue.async { [weak self] in
      guard let self = self else { return }
      do {
        let context = try self.ensureContext(sourceId: sourceId, script: script)
        self.invokeAction(
          context: context,
          action: action,
          params: params,
          settings: settings,
          result: result
        )
      } catch {
        DispatchQueue.main.async {
          result(["ok": false, "code": "JS_INIT_ERROR", "message": error.localizedDescription])
        }
      }
    }
  }

  private func handleDecodeImage(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let urlStr = args["url"] as? String,
          let decodeMap = args["decode"] as? [String: Any],
          let keyHex = decodeMap["key"] as? String,
          let ivHex = decodeMap["iv"] as? String,
          let url = URL(string: urlStr) else {
      result(nil)
      return
    }

    var req = URLRequest(url: url)
    req.timeoutInterval = 15
    if let headers = args["headers"] as? [String: String] {
      for (k, v) in headers {
        req.setValue(v, forHTTPHeaderField: k)
      }
    }

    URLSession.shared.dataTask(with: req) { data, response, _ in
      guard let data = data,
            let http = response as? HTTPURLResponse,
            (200..<300).contains(http.statusCode),
            let keyData = Self.dataFromHex(keyHex),
            let ivData = Self.dataFromHex(ivHex) else {
        DispatchQueue.main.async { result(nil) }
        return
      }
      let paddingStr = (decodeMap["padding"] as? String ?? "pkcs7").lowercased()
      let decrypted = Self.runAesCbc(
        data: data,
        key: keyData,
        iv: ivData,
        encrypt: false,
        noPadding: paddingStr == "none" || paddingStr == "nopadding"
      )
      DispatchQueue.main.async {
        if let decrypted = decrypted {
          result(FlutterStandardTypedData(bytes: decrypted))
        } else {
          result(nil)
        }
      }
    }.resume()
  }

  private func ensureContext(sourceId: String, script: String) throws -> JSContext {
    let scriptHash = script.hashValue
    if let cached = contexts[sourceId], cached.hash == scriptHash {
      return cached.ctx
    }

    guard let ctx = JSContext() else {
      throw NSError(domain: "WeBoxJsRuntime", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to allocate JSContext"])
    }

    var jsError: String?
    ctx.exceptionHandler = { _, exception in
      jsError = exception?.toString()
    }

    // Native helpers
    let md5Block: @convention(block) (String) -> String = { input in
      let digest = Insecure.MD5.hash(data: Data(input.utf8))
      return digest.map { String(format: "%02x", $0) }.joined()
    }
    let sha256Block: @convention(block) (String) -> String = { input in
      let digest = SHA256.hash(data: Data(input.utf8))
      return digest.map { String(format: "%02x", $0) }.joined()
    }
    let base64EncodeBlock: @convention(block) (String) -> String = { input in
      Data(input.utf8).base64EncodedString()
    }
    let base64DecodeBlock: @convention(block) (String) -> String = { input in
      var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "-", with: "+")
        .replacingOccurrences(of: "_", with: "/")
      let rem = s.count % 4
      if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
      guard let data = Data(base64Encoded: s) else { return "" }
      return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }
    let randomBytesHexBlock: @convention(block) (Int) -> String = { count in
      let n = max(0, min(count, 4096))
      var bytes = [UInt8](repeating: 0, count: n)
      _ = SecRandomCopyBytes(kSecRandomDefault, n, &bytes)
      return bytes.map { String(format: "%02x", $0) }.joined()
    }
    let hmacBlock: @convention(block) (String, String, String, JSValue?) -> String = { algo, dataStr, keyStr, optsVal in
      let opts = optsVal?.toDictionary() ?? [:]
      let inputEnc = (opts["inputEncoding"] as? String ?? "utf8").lowercased()
      let keyEnc = (opts["keyEncoding"] as? String ?? "utf8").lowercased()
      let outEnc = (opts["outputEncoding"] as? String ?? "hex").lowercased()
      let msgData = Self.decodeInput(dataStr, encoding: inputEnc) ?? Data()
      let keyData = Self.decodeInput(keyStr, encoding: keyEnc) ?? Data()
      let symKey = SymmetricKey(data: keyData)
      let rawOut: Data
      if algo.uppercased() == "SHA512" {
        rawOut = Data(HMAC<SHA512>.authenticationCode(for: msgData, using: symKey))
      } else {
        rawOut = Data(HMAC<SHA256>.authenticationCode(for: msgData, using: symKey))
      }
      return Self.encodeOutput(rawOut, encoding: outEnc)
    }
    let aesCryptBlock: @convention(block) (Bool, String, String, String, JSValue?) -> String = { encrypt, valueStr, keyStr, ivStr, optsVal in
      let opts = optsVal?.toDictionary() ?? [:]
      let mode = (opts["mode"] as? String ?? "CBC").uppercased()
      let padding = (opts["padding"] as? String ?? "Pkcs7").lowercased()
      let inputEnc = (opts["inputEncoding"] as? String ?? "utf8").lowercased()
      let keyEnc = (opts["keyEncoding"] as? String ?? "utf8").lowercased()
      let ivEnc = (opts["ivEncoding"] as? String ?? keyEnc).lowercased()
      let outEnc = (opts["outputEncoding"] as? String ?? (encrypt ? "hex" : "utf8")).lowercased()

      guard let inputData = Self.decodeInput(valueStr, encoding: inputEnc),
            let keyData = Self.decodeInput(keyStr, encoding: keyEnc) else {
        return ""
      }
      let ivData = ivStr.isEmpty ? Data() : (Self.decodeInput(ivStr, encoding: ivEnc) ?? Data())
      let noPadding = padding == "nopadding" || padding == "none"

      let outputData: Data?
      switch mode {
      case "ECB":
        outputData = Self.runAesEcb(data: inputData, key: keyData, encrypt: encrypt, noPadding: noPadding)
      case "CTR":
        outputData = Self.runAesCtr(data: inputData, key: keyData, iv: ivData, encrypt: encrypt)
      default:
        outputData = Self.runAesCbc(data: inputData, key: keyData, iv: ivData, encrypt: encrypt, noPadding: noPadding)
      }
      guard let out = outputData else { return "" }
      return Self.encodeOutput(out, encoding: outEnc)
    }

    let urlResolveBlock: @convention(block) (String, String) -> String = { rawPath, rawBase in
      let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
        return trimmed
      }
      if trimmed.hasPrefix("//"), let base = URL(string: rawBase), let scheme = base.scheme {
        return "\(scheme):\(trimmed)"
      }
      if let base = URL(string: rawBase), let resolved = URL(string: trimmed, relativeTo: base) {
        return resolved.absoluteString
      }
      return trimmed
    }
    let urlOriginBlock: @convention(block) (String) -> String = { rawUrl in
      guard let url = URL(string: rawUrl), let scheme = url.scheme, let host = url.host else {
        return ""
      }
      if let port = url.port {
        return "\(scheme)://\(host):\(port)"
      }
      return "\(scheme)://\(host)"
    }
    let httpGetBlock: @convention(block) (String, JSValue?, JSValue) -> Void = { [weak self] urlStr, optionsVal, callback in
      guard let self = self else { return }
      let options = optionsVal?.toDictionary() ?? [:]
      self.performHttpRequest(method: "GET", urlStr: urlStr, options: options) { payload in
        self.queue.async {
          guard !callback.isUndefined && !callback.isNull else { return }
          if let errMsg = payload["error"] as? String {
            callback.call(withArguments: [errMsg, NSNull()])
          } else {
            callback.call(withArguments: [NSNull(), payload])
          }
        }
      }
    }
    let httpPostBlock: @convention(block) (String, JSValue?, JSValue) -> Void = { [weak self] urlStr, optionsVal, callback in
      guard let self = self else { return }
      let options = optionsVal?.toDictionary() ?? [:]
      self.performHttpRequest(method: "POST", urlStr: urlStr, options: options) { payload in
        self.queue.async {
          guard !callback.isUndefined && !callback.isNull else { return }
          if let errMsg = payload["error"] as? String {
            callback.call(withArguments: [errMsg, NSNull()])
          } else {
            callback.call(withArguments: [NSNull(), payload])
          }
        }
      }
    }

    let finishCallBlock: @convention(block) (Int, String) -> Void = { [weak self] callId, jsonText in
      guard let self = self else { return }
      guard let finish = self.pendingCalls.removeValue(forKey: callId) else { return }
      if let data = jsonText.data(using: .utf8),
         let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
        finish(obj)
      } else {
        finish(["ok": false, "code": "INVALID_RESPONSE", "message": "Invalid JSON returned from JS runtime"])
      }
    }

    ctx.setObject(md5Block, forKeyedSubscript: "__wbx_md5" as NSString)
    ctx.setObject(sha256Block, forKeyedSubscript: "__wbx_sha256" as NSString)
    ctx.setObject(base64EncodeBlock, forKeyedSubscript: "__wbx_b64_encode" as NSString)
    ctx.setObject(base64DecodeBlock, forKeyedSubscript: "__wbx_b64_decode" as NSString)
    ctx.setObject(randomBytesHexBlock, forKeyedSubscript: "__wbx_random_hex" as NSString)
    ctx.setObject(hmacBlock, forKeyedSubscript: "__wbx_hmac" as NSString)
    ctx.setObject(aesCryptBlock, forKeyedSubscript: "__wbx_aes" as NSString)
    ctx.setObject(urlResolveBlock, forKeyedSubscript: "__wbx_url_resolve" as NSString)
    ctx.setObject(urlOriginBlock, forKeyedSubscript: "__wbx_url_origin" as NSString)
    ctx.setObject(httpGetBlock, forKeyedSubscript: "__wbx_http_get" as NSString)
    ctx.setObject(httpPostBlock, forKeyedSubscript: "__wbx_http_post" as NSString)
    ctx.setObject(finishCallBlock, forKeyedSubscript: "__wbx_finish_call" as NSString)

    ctx.evaluateScript(Self.bootstrapJs)
    if let err = jsError {
      throw NSError(domain: "WeBoxJsRuntime", code: 2, userInfo: [NSLocalizedDescriptionKey: "Bootstrap JS error: \(err)"])
    }

    ctx.evaluateScript(script)
    if let err = jsError {
      throw NSError(domain: "WeBoxJsRuntime", code: 3, userInfo: [NSLocalizedDescriptionKey: "Script load error: \(err)"])
    }

    contexts[sourceId] = (scriptHash, ctx)
    return ctx
  }

  private func invokeAction(
    context: JSContext,
    action: String,
    params: [String: Any],
    settings: [String: Any],
    result: @escaping FlutterResult
  ) {
    let paramsData = (try? JSONSerialization.data(withJSONObject: params)) ?? Data("{}".utf8)
    let settingsData = (try? JSONSerialization.data(withJSONObject: settings)) ?? Data("{}".utf8)
    let paramsJson = String(data: paramsData, encoding: .utf8) ?? "{}"
    let settingsJson = String(data: settingsData, encoding: .utf8) ?? "{}"

    let completionLock = NSLock()
    var completed = false
    let finish: ([String: Any]) -> Void = { payload in
      completionLock.lock()
      if completed {
        completionLock.unlock()
        return
      }
      completed = true
      completionLock.unlock()
      DispatchQueue.main.async {
        result(payload)
      }
    }

    callSeq += 1
    let callId = callSeq
    pendingCalls[callId] = finish

    guard let runner = context.objectForKeyedSubscript("__wbx_run_action") else {
      pendingCalls.removeValue(forKey: callId)
      finish(["ok": false, "code": "RUNTIME_ERROR", "message": "__wbx_run_action missing"])
      return
    }
    runner.call(withArguments: [callId, action, paramsJson, settingsJson])

    queue.asyncAfter(deadline: .now() + 35) { [weak self] in
      self?.pendingCalls.removeValue(forKey: callId)
      finish(["ok": false, "code": "TIMEOUT", "message": "JS 插件执行超时"])
    }
  }

  private func performHttpRequest(
    method: String,
    urlStr: String,
    options: [AnyHashable: Any],
    completion: @escaping ([String: Any]) -> Void
  ) {
    guard var components = URLComponents(string: urlStr) else {
      completion(["error": "Invalid URL: \(urlStr)"])
      return
    }
    if let query = options["query"] as? [AnyHashable: Any], !query.isEmpty {
      var items = components.queryItems ?? []
      for (k, v) in query {
        items.append(URLQueryItem(name: "\(k)", value: "\(v)"))
      }
      components.queryItems = items
    }
    guard let finalUrl = components.url else {
      completion(["error": "Failed to build URL"])
      return
    }

    var req = URLRequest(url: finalUrl)
    req.httpMethod = method
    req.cachePolicy = .reloadIgnoringLocalCacheData
    let timeoutMs = (options["timeoutMs"] as? NSNumber)?.doubleValue ?? 15000
    req.timeoutInterval = max(5, min(35, timeoutMs / 1000.0))

    var hasContentType = false
    var hasCookieHeader = false
    if let headers = options["headers"] as? [AnyHashable: Any] {
      for (k, v) in headers {
        let keyStr = "\(k)"
        let lower = keyStr.lowercased()
        if lower == "content-type" {
          hasContentType = true
        } else if lower == "cookie" {
          hasCookieHeader = true
        }
        req.setValue("\(v)", forHTTPHeaderField: keyStr)
      }
    }
    if hasCookieHeader {
      req.httpShouldHandleCookies = false
    }
    if let jsonObj = options["json"] {
      if let bodyStr = jsonObj as? String {
        req.httpBody = Data(bodyStr.utf8)
      } else if JSONSerialization.isValidJSONObject(jsonObj),
                let jsonData = try? JSONSerialization.data(withJSONObject: jsonObj) {
        req.httpBody = jsonData
      }
      if !hasContentType {
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      }
    } else if let bodyStr = options["data"] as? String {
      req.httpBody = Data(bodyStr.utf8)
    }

    func finishSuccess(data: Data?, response: URLResponse?) {
      let httpResp = response as? HTTPURLResponse
      let status = httpResp?.statusCode ?? 0
      var respHeaders: [String: String] = [:]
      if let allHeaders = httpResp?.allHeaderFields {
        for (k, v) in allHeaders {
          respHeaders["\(k)".lowercased()] = "\(v)"
        }
      }
      let text: String
      if let data = data {
        text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
      } else {
        text = ""
      }
      completion([
        "status": status,
        "headers": respHeaders,
        "url": httpResp?.url?.absoluteString ?? finalUrl.absoluteString,
        "data": text,
      ])
    }

    func executeRequest(_ request: URLRequest, session: URLSession, canRetry: Bool, invalidateAfter: Bool) {
      let task = session.dataTask(with: request) { data, response, error in
        if invalidateAfter {
          session.finishTasksAndInvalidate()
        }
        if let error = error {
          let nsErr = error as NSError
          let isTransientConnectionDrop =
            nsErr.domain == NSURLErrorDomain &&
            (nsErr.code == NSURLErrorNetworkConnectionLost ||
              nsErr.code == NSURLErrorCannotParseResponse ||
              nsErr.code == NSURLErrorSecureConnectionFailed ||
              nsErr.code == NSURLErrorCannotConnectToHost)
          if canRetry && method.uppercased() == "GET" && isTransientConnectionDrop {
            var retryReq = request
            retryReq.setValue("close", forHTTPHeaderField: "Connection")
            retryReq.httpShouldUsePipelining = false
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = retryReq.timeoutInterval
            cfg.timeoutIntervalForResource = retryReq.timeoutInterval
            cfg.httpShouldSetCookies = !hasCookieHeader
            let freshSession = URLSession(configuration: cfg)
            executeRequest(retryReq, session: freshSession, canRetry: false, invalidateAfter: true)
            return
          }
          completion(["error": error.localizedDescription])
          return
        }
        finishSuccess(data: data, response: response)
      }
      task.resume()
    }

    executeRequest(req, session: URLSession.shared, canRetry: true, invalidateAfter: false)
  }

  // MARK: - Crypto Helpers

  private static func decodeInput(_ raw: String, encoding: String) -> Data? {
    switch encoding {
    case "hex":
      return dataFromHex(raw)
    case "base64":
      var s = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
      let rem = s.count % 4
      if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
      return Data(base64Encoded: s)
    default:
      return Data(raw.utf8)
    }
  }

  private static func encodeOutput(_ data: Data, encoding: String) -> String {
    switch encoding {
    case "hex":
      return data.map { String(format: "%02x", $0) }.joined()
    case "base64":
      return data.base64EncodedString()
    default:
      return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }
  }

  private static func dataFromHex(_ hex: String) -> Data? {
    let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if clean.count % 2 != 0 { return nil }
    var data = Data(capacity: clean.count / 2)
    var index = clean.startIndex
    while index < clean.endIndex {
      let nextIndex = clean.index(index, offsetBy: 2)
      guard let byte = UInt8(clean[index..<nextIndex], radix: 16) else { return nil }
      data.append(byte)
      index = nextIndex
    }
    return data
  }

  private static func runAesEcb(data: Data, key: Data, encrypt: Bool, noPadding: Bool) -> Data? {
    let op = CCOperation(encrypt ? kCCEncrypt : kCCDecrypt)
    let opts = CCOptions(kCCOptionECBMode | (noPadding ? 0 : kCCOptionPKCS7Padding))
    var outLen = 0
    var out = Data(count: data.count + kCCBlockSizeAES128)
    let outCap = out.count
    let status = out.withUnsafeMutableBytes { outBytes in
      data.withUnsafeBytes { inBytes in
        key.withUnsafeBytes { keyBytes in
          CCCrypt(
            op,
            CCAlgorithm(kCCAlgorithmAES),
            opts,
            keyBytes.baseAddress, key.count,
            nil,
            inBytes.baseAddress, data.count,
            outBytes.baseAddress, outCap,
            &outLen
          )
        }
      }
    }
    guard status == kCCSuccess else { return nil }
    out.count = outLen
    return out
  }

  private static func runAesCbc(data: Data, key: Data, iv: Data, encrypt: Bool, noPadding: Bool) -> Data? {
    let op = CCOperation(encrypt ? kCCEncrypt : kCCDecrypt)
    let opts = CCOptions(noPadding ? 0 : kCCOptionPKCS7Padding)
    var outLen = 0
    var out = Data(count: data.count + kCCBlockSizeAES128)
    let outCap = out.count
    let status = out.withUnsafeMutableBytes { outBytes in
      data.withUnsafeBytes { inBytes in
        key.withUnsafeBytes { keyBytes in
          iv.withUnsafeBytes { ivBytes in
            CCCrypt(
              op,
              CCAlgorithm(kCCAlgorithmAES),
              opts,
              keyBytes.baseAddress, key.count,
              iv.isEmpty ? nil : ivBytes.baseAddress,
              inBytes.baseAddress, data.count,
              outBytes.baseAddress, outCap,
              &outLen
            )
          }
        }
      }
    }
    guard status == kCCSuccess else { return nil }
    out.count = outLen
    return out
  }

  private static func runAesCtr(data: Data, key: Data, iv: Data, encrypt: Bool) -> Data? {
    var cryptor: CCCryptorRef?
    let op = CCOperation(encrypt ? kCCEncrypt : kCCDecrypt)
    let createStatus = key.withUnsafeBytes { keyBytes in
      iv.withUnsafeBytes { ivBytes in
        CCCryptorCreateWithMode(
          op,
          CCMode(kCCModeCTR),
          CCAlgorithm(kCCAlgorithmAES),
          CCPadding(ccNoPadding),
          ivBytes.baseAddress,
          keyBytes.baseAddress,
          key.count,
          nil,
          0,
          0,
          CCModeOptions(kCCModeOptionCTR_BE),
          &cryptor
        )
      }
    }
    guard createStatus == kCCSuccess, let ref = cryptor else { return nil }
    defer { CCCryptorRelease(ref) }

    var out = Data(count: data.count + kCCBlockSizeAES128)
    let outCap = out.count
    var outMoved = 0
    let updateStatus = out.withUnsafeMutableBytes { outBytes in
      data.withUnsafeBytes { inBytes in
        CCCryptorUpdate(
          ref,
          inBytes.baseAddress,
          data.count,
          outBytes.baseAddress,
          outCap,
          &outMoved
        )
      }
    }
    guard updateStatus == kCCSuccess else { return nil }
    var finalMoved = 0
    let finalStatus = out.withUnsafeMutableBytes { outBytes in
      CCCryptorFinal(
        ref,
        outBytes.baseAddress?.advanced(by: outMoved),
        outCap - outMoved,
        &finalMoved
      )
    }
    guard finalStatus == kCCSuccess else { return nil }
    out.count = outMoved + finalMoved
    return out
  }

  private static let bootstrapJs = #"""
(function(global) {
  var __weboxPlugin = null;

  global.WeBox = {
    define: function(plugin) {
      __weboxPlugin = plugin;
      return plugin;
    }
  };

  if (typeof global.atob !== "function") {
    global.atob = function(str) {
      var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
      var s = String(str || "").replace(/[\r\n\s]/g, "");
      var out = "";
      for (var i = 0; i < s.length; i += 4) {
        var e1 = chars.indexOf(s.charAt(i));
        var e2 = chars.indexOf(s.charAt(i + 1));
        var e3 = chars.indexOf(s.charAt(i + 2));
        var e4 = chars.indexOf(s.charAt(i + 3));
        var c1 = (e1 << 2) | (e2 >> 4);
        var c2 = ((e2 & 15) << 4) | (e3 >> 2);
        var c3 = ((e3 & 3) << 6) | e4;
        out += String.fromCharCode(c1);
        if (e3 !== 64 && e3 !== -1) out += String.fromCharCode(c2);
        if (e4 !== 64 && e4 !== -1) out += String.fromCharCode(c3);
      }
      return out;
    };
  }

  if (typeof global.btoa !== "function") {
    global.btoa = function(str) {
      var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=";
      var s = String(str || "");
      var out = "";
      for (var i = 0; i < s.length; i += 3) {
        var c1 = s.charCodeAt(i) & 0xff;
        var has2 = i + 1 < s.length;
        var has3 = i + 2 < s.length;
        var c2 = has2 ? (s.charCodeAt(i + 1) & 0xff) : 0;
        var c3 = has3 ? (s.charCodeAt(i + 2) & 0xff) : 0;
        var e1 = c1 >> 2;
        var e2 = ((c1 & 3) << 4) | (c2 >> 4);
        var e3 = has2 ? (((c2 & 15) << 2) | (c3 >> 6)) : 64;
        var e4 = has3 ? (c3 & 63) : 64;
        out += chars.charAt(e1) + chars.charAt(e2) + chars.charAt(e3) + chars.charAt(e4);
      }
      return out;
    };
  }

  if (typeof global.TextEncoder !== "function") {
    global.TextEncoder = function() {};
    global.TextEncoder.prototype.encode = function(str) {
      var utf8 = unescape(encodeURIComponent(String(str || "")));
      var arr = new Uint8Array(utf8.length);
      for (var i = 0; i < utf8.length; i++) arr[i] = utf8.charCodeAt(i);
      return arr;
    };
  }

  if (typeof global.TextDecoder !== "function") {
    global.TextDecoder = function() {};
    global.TextDecoder.prototype.decode = function(bytes) {
      if (!bytes) return "";
      var u8 = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
      var raw = "";
      for (var i = 0; i < u8.length; i++) raw += "%" + ("0" + u8[i].toString(16)).slice(-2);
      try { return decodeURIComponent(raw); } catch (_) {
        var out = "";
        for (var j = 0; j < u8.length; j++) out += String.fromCharCode(u8[j]);
        return out;
      }
    };
  }

  if (typeof global.crypto !== "object" || !global.crypto) {
    global.crypto = {};
  }
  if (typeof global.crypto.getRandomValues !== "function") {
    global.crypto.getRandomValues = function(typedArray) {
      var byteLen = typedArray.byteLength || typedArray.length || 0;
      var hex = __wbx_random_hex(byteLen);
      var u8 = new Uint8Array(typedArray.buffer, typedArray.byteOffset || 0, byteLen);
      for (var i = 0; i < byteLen; i++) {
        u8[i] = parseInt(hex.substr(i * 2, 2), 16);
      }
      return typedArray;
    };
  }

  function decodeEntities(str) {
    if (!str) return "";
    return str
      .replace(/&nbsp;/gi, " ")
      .replace(/&amp;/gi, "&")
      .replace(/&lt;/gi, "<")
      .replace(/&gt;/gi, ">")
      .replace(/&quot;/gi, '"')
      .replace(/&#39;|&apos;/gi, "'")
      .replace(/&#(\d+);/g, function(_, n) { return String.fromCharCode(Number(n)); })
      .replace(/&#x([0-9a-f]+);/gi, function(_, h) { return String.fromCharCode(parseInt(h, 16)); });
  }

  var VOID_TAGS = {
    area:1, base:1, br:1, col:1, embed:1, hr:1, img:1, input:1,
    link:1, meta:1, param:1, source:1, track:1, wbr:1
  };

  function parseAttributes(attrStr) {
    var attrs = {};
    if (!attrStr) return attrs;
    var re = /([a-zA-Z0-9_:\-]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g;
    var m;
    while ((m = re.exec(attrStr)) !== null) {
      var key = m[1].toLowerCase();
      var val = m[2] !== undefined ? m[2] : (m[3] !== undefined ? m[3] : (m[4] !== undefined ? m[4] : ""));
      attrs[key] = decodeEntities(val);
    }
    return attrs;
  }

  function parseHtml(html) {
    var root = { type: "root", tag: "", attrs: {}, children: [], parent: null };
    var stack = [root];
    var i = 0;
    var len = html.length;

    while (i < len) {
      var lt = html.indexOf("<", i);
      if (lt === -1) {
        var tail = html.slice(i);
        if (tail) {
          stack[stack.length - 1].children.push({ type: "text", data: decodeEntities(tail), parent: stack[stack.length - 1] });
        }
        break;
      }
      if (lt > i) {
        var textChunk = html.slice(i, lt);
        stack[stack.length - 1].children.push({ type: "text", data: decodeEntities(textChunk), parent: stack[stack.length - 1] });
      }
      if (html.substr(lt, 4) === "<!--") {
        var cEnd = html.indexOf("-->", lt + 4);
        i = cEnd === -1 ? len : cEnd + 3;
        continue;
      }
      if (html[lt + 1] === "!" || html[lt + 1] === "?") {
        var dEnd = html.indexOf(">", lt + 2);
        i = dEnd === -1 ? len : dEnd + 1;
        continue;
      }
      if (html[lt + 1] === "/") {
        var closeEnd = html.indexOf(">", lt + 2);
        if (closeEnd === -1) break;
        var closeTag = html.slice(lt + 2, closeEnd).trim().toLowerCase();
        for (var k = stack.length - 1; k >= 1; k--) {
          if (stack[k].tag === closeTag) {
            stack.length = k;
            break;
          }
        }
        i = closeEnd + 1;
        continue;
      }

      var j = lt + 1;
      var q = null;
      while (j < len) {
        var ch = html[j];
        if (q) {
          if (ch === q) q = null;
        } else {
          if (ch === '"' || ch === "'") q = ch;
          else if (ch === ">") break;
        }
        j++;
      }
      if (j >= len) break;
      var rawTag = html.slice(lt + 1, j).trim();
      var selfClosing = rawTag.endsWith("/");
      if (selfClosing) rawTag = rawTag.slice(0, -1).trim();
      var sp = rawTag.search(/\s/);
      var tagName = (sp === -1 ? rawTag : rawTag.slice(0, sp)).toLowerCase();
      var attrStr = sp === -1 ? "" : rawTag.slice(sp + 1);
      var node = {
        type: "tag",
        tag: tagName,
        attrs: parseAttributes(attrStr),
        children: [],
        parent: stack[stack.length - 1]
      };
      stack[stack.length - 1].children.push(node);
      i = j + 1;

      if (tagName === "script" || tagName === "style") {
        var endRe = new RegExp("</" + tagName + "\\s*>", "i");
        var rest = html.slice(i);
        var em = endRe.exec(rest);
        if (em) {
          if (em.index > 0) {
            node.children.push({ type: "text", data: rest.slice(0, em.index), parent: node });
          }
          i += em.index + em[0].length;
        } else {
          node.children.push({ type: "text", data: rest, parent: node });
          i = len;
        }
        continue;
      }

      if (!selfClosing && !VOID_TAGS[tagName]) {
        stack.push(node);
      }
    }
    return root;
  }

  function getText(node) {
    if (!node) return "";
    if (node.type === "text") return node.data || "";
    var out = "";
    var children = node.children || [];
    for (var i = 0; i < children.length; i++) {
      out += getText(children[i]);
    }
    return out;
  }

  function splitOutside(str, sepChar) {
    var parts = [];
    var depth = 0;
    var paren = 0;
    var quote = null;
    var start = 0;
    for (var i = 0; i < str.length; i++) {
      var ch = str[i];
      if (quote) {
        if (ch === quote) quote = null;
        continue;
      }
      if (ch === '"' || ch === "'") quote = ch;
      else if (ch === "[") depth++;
      else if (ch === "]" && depth > 0) depth--;
      else if (ch === "(") paren++;
      else if (ch === ")" && paren > 0) paren--;
      else if (ch === sepChar && depth === 0 && paren === 0) {
        parts.push(str.slice(start, i));
        start = i + 1;
      }
    }
    parts.push(str.slice(start));
    return parts;
  }

  function parseSimpleSelector(sel) {
    var s = sel.trim();
    var spec = { tag: null, id: null, classes: [], attrs: [], contains: [] };
    if (!s || s === "*") return spec;

    var i = 0;
    var tagMatch = s.match(/^[a-zA-Z0-9_-]+/);
    if (tagMatch) {
      spec.tag = tagMatch[0].toLowerCase();
      i = tagMatch[0].length;
    }

    while (i < s.length) {
      var ch = s[i];
      if (ch === "#") {
        var idM = s.slice(i + 1).match(/^[a-zA-Z0-9_-]+/);
        if (idM) { spec.id = idM[0]; i += 1 + idM[0].length; continue; }
      } else if (ch === ".") {
        var clM = s.slice(i + 1).match(/^[a-zA-Z0-9_-]+/);
        if (clM) { spec.classes.push(clM[0]); i += 1 + clM[0].length; continue; }
      } else if (ch === "[") {
        var endB = s.indexOf("]", i + 1);
        if (endB === -1) break;
        var inner = s.slice(i + 1, endB).trim();
        var am = inner.match(/^([a-zA-Z0-9_:-]+)\s*(?:([*^$|~]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\]]*)))?$/);
        if (am) {
          spec.attrs.push({
            name: am[1].toLowerCase(),
            op: am[2] || "",
            val: am[3] !== undefined ? am[3] : (am[4] !== undefined ? am[4] : (am[5] || ""))
          });
        }
        i = endB + 1;
        continue;
      } else if (s.slice(i).startsWith(":contains(")) {
        var closeP = s.indexOf(")", i + 10);
        if (closeP !== -1) {
          var needle = s.slice(i + 10, closeP).trim().replace(/^['"]|['"]$/g, "");
          spec.contains.push(needle);
          i = closeP + 1;
          continue;
        }
      }
      i++;
    }
    return spec;
  }

  function matchesSimple(node, spec) {
    if (!node || node.type !== "tag") return false;
    if (spec.tag && node.tag !== spec.tag) return false;
    var attrs = node.attrs || {};
    if (spec.id && attrs.id !== spec.id) return false;
    if (spec.classes.length > 0) {
      var clsList = (attrs["class"] || "").trim().split(/\s+/);
      for (var c = 0; c < spec.classes.length; c++) {
        if (clsList.indexOf(spec.classes[c]) === -1) return false;
      }
    }
    for (var a = 0; a < spec.attrs.length; a++) {
      var cond = spec.attrs[a];
      var hasAttr = Object.prototype.hasOwnProperty.call(attrs, cond.name);
      if (!cond.op) {
        if (!hasAttr) return false;
      } else {
        if (!hasAttr) return false;
        var actual = String(attrs[cond.name] || "");
        if (cond.op === "=" && actual !== cond.val) return false;
        if (cond.op === "*=" && actual.indexOf(cond.val) === -1) return false;
        if (cond.op === "^=" && actual.indexOf(cond.val) !== 0) return false;
        if (cond.op === "$=" && actual.slice(actual.length - cond.val.length) !== cond.val) return false;
      }
    }
    if (spec.contains.length > 0) {
      var txt = getText(node);
      for (var t = 0; t < spec.contains.length; t++) {
        if (txt.indexOf(spec.contains[t]) === -1) return false;
      }
    }
    return true;
  }

  function tokenizeComplexSelector(sel) {
    var tokens = [];
    var i = 0;
    var s = sel.trim();
    while (i < s.length) {
      if (s[i] === ">") {
        tokens.push(">");
        i++;
        while (i < s.length && /\s/.test(s[i])) i++;
        continue;
      }
      if (/\s/.test(s[i])) {
        while (i < s.length && /\s/.test(s[i])) i++;
        if (s[i] === ">") { tokens.push(">"); i++; while (i < s.length && /\s/.test(s[i])) i++; }
        else if (i < s.length) tokens.push(" ");
        continue;
      }
      var start = i;
      var br = 0;
      var pr = 0;
      var q = null;
      while (i < s.length) {
        var ch = s[i];
        if (q) { if (ch === q) q = null; }
        else {
          if (ch === '"' || ch === "'") q = ch;
          else if (ch === "[") br++;
          else if (ch === "]" && br > 0) br--;
          else if (ch === "(") pr++;
          else if (ch === ")" && pr > 0) pr--;
          else if ((/\s/.test(ch) || ch === ">") && br === 0 && pr === 0) break;
        }
        i++;
      }
      var part = s.slice(start, i);
      if (part) tokens.push(parseSimpleSelector(part));
    }
    return tokens;
  }

  function collectDescendants(node, out) {
    var children = node.children || [];
    for (var i = 0; i < children.length; i++) {
      var c = children[i];
      if (c.type === "tag") {
        out.push(c);
        collectDescendants(c, out);
      }
    }
  }

  function queryBranch(roots, branch) {
    var tokens = tokenizeComplexSelector(branch);
    if (tokens.length === 0) return [];
    var current = [];
    var firstSpec = tokens[0];
    if (typeof firstSpec === "string") return [];
    for (var r = 0; r < roots.length; r++) {
      var desc = [];
      collectDescendants(roots[r], desc);
      for (var d = 0; d < desc.length; d++) {
        if (matchesSimple(desc[d], firstSpec) && current.indexOf(desc[d]) === -1) {
          current.push(desc[d]);
        }
      }
    }
    var idx = 1;
    while (idx < tokens.length && current.length > 0) {
      var comb = tokens[idx];
      var nextSpec = tokens[idx + 1];
      if (!nextSpec || typeof nextSpec === "string") break;
      var next = [];
      for (var n = 0; n < current.length; n++) {
        if (comb === ">") {
          var ch = current[n].children || [];
          for (var ci = 0; ci < ch.length; ci++) {
            if (ch[ci].type === "tag" && matchesSimple(ch[ci], nextSpec) && next.indexOf(ch[ci]) === -1) {
              next.push(ch[ci]);
            }
          }
        } else {
          var sub = [];
          collectDescendants(current[n], sub);
          for (var si = 0; si < sub.length; si++) {
            if (matchesSimple(sub[si], nextSpec) && next.indexOf(sub[si]) === -1) {
              next.push(sub[si]);
            }
          }
        }
      }
      current = next;
      idx += 2;
    }
    return current;
  }

  function matchesSelector(node, selector) {
    if (!node || node.type !== "tag") return false;
    var branches = splitOutside(String(selector || ""), ",");
    for (var b = 0; b < branches.length; b++) {
      var tokens = tokenizeComplexSelector(branches[b]);
      if (tokens.length === 1 && typeof tokens[0] !== "string") {
        if (matchesSimple(node, tokens[0])) return true;
      } else if (tokens.length > 1) {
        var last = tokens[tokens.length - 1];
        if (typeof last !== "string" && matchesSimple(node, last)) {
          var cur = node;
          var ok = true;
          for (var ti = tokens.length - 2; ti >= 1; ti -= 2) {
            var comb = tokens[ti];
            var prevSpec = tokens[ti - 1];
            if (comb === ">") {
              cur = cur.parent;
              if (!cur || !matchesSimple(cur, prevSpec)) { ok = false; break; }
            } else {
              var foundP = null;
              var p = cur.parent;
              while (p) {
                if (matchesSimple(p, prevSpec)) { foundP = p; break; }
                p = p.parent;
              }
              if (!foundP) { ok = false; break; }
              cur = foundP;
            }
          }
          if (ok) return true;
        }
      }
    }
    return false;
  }

  function createCheerio(html) {
    var root = parseHtml(String(html || ""));

    function wrap(nodes) {
      var arr = nodes || [];
      var obj = {
        length: arr.length,
        get: function(i) { return i === undefined ? arr.slice() : arr[i]; },
        toArray: function() { return arr.slice(); },
        first: function() { return wrap(arr.length ? [arr[0]] : []); },
        last: function() { return wrap(arr.length ? [arr[arr.length - 1]] : []); },
        eq: function(i) {
          var idx = i < 0 ? arr.length + i : i;
          return wrap((idx >= 0 && idx < arr.length) ? [arr[idx]] : []);
        },
        find: function(sel) {
          var branches = splitOutside(String(sel || ""), ",");
          var out = [];
          for (var b = 0; b < branches.length; b++) {
            var res = queryBranch(arr, branches[b]);
            for (var r = 0; r < res.length; r++) {
              if (out.indexOf(res[r]) === -1) out.push(res[r]);
            }
          }
          return wrap(out);
        },
        filter: function(selOrFn) {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var keep = typeof selOrFn === "function"
              ? !!selOrFn.call(arr[i], i, arr[i])
              : matchesSelector(arr[i], selOrFn);
            if (keep) out.push(arr[i]);
          }
          return wrap(out);
        },
        is: function(sel) {
          for (var i = 0; i < arr.length; i++) {
            if (matchesSelector(arr[i], sel)) return true;
          }
          return false;
        },
        closest: function(sel) {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var cur = arr[i];
            while (cur && cur.type === "tag") {
              if (matchesSelector(cur, sel)) {
                if (out.indexOf(cur) === -1) out.push(cur);
                break;
              }
              cur = cur.parent;
            }
          }
          return wrap(out);
        },
        parent: function() {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var p = arr[i].parent;
            if (p && p.type === "tag" && out.indexOf(p) === -1) out.push(p);
          }
          return wrap(out);
        },
        children: function(sel) {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var ch = arr[i].children || [];
            for (var c = 0; c < ch.length; c++) {
              if (ch[c].type === "tag") {
                if (!sel || matchesSelector(ch[c], sel)) {
                  if (out.indexOf(ch[c]) === -1) out.push(ch[c]);
                }
              }
            }
          }
          return wrap(out);
        },
        contents: function() {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var ch = arr[i].children || [];
            for (var c = 0; c < ch.length; c++) out.push(ch[c]);
          }
          return wrap(out);
        },
        next: function() {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var p = arr[i].parent;
            if (!p) continue;
            var ch = p.children || [];
            var found = false;
            for (var c = 0; c < ch.length; c++) {
              if (found && ch[c].type === "tag") { out.push(ch[c]); break; }
              if (ch[c] === arr[i]) found = true;
            }
          }
          return wrap(out);
        },
        prev: function() {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var p = arr[i].parent;
            if (!p) continue;
            var ch = p.children || [];
            var prevTag = null;
            for (var c = 0; c < ch.length; c++) {
              if (ch[c] === arr[i]) { if (prevTag) out.push(prevTag); break; }
              if (ch[c].type === "tag") prevTag = ch[c];
            }
          }
          return wrap(out);
        },
        each: function(fn) {
          for (var i = 0; i < arr.length; i++) {
            if (fn.call(arr[i], i, arr[i]) === false) break;
          }
          return obj;
        },
        map: function(fn) {
          var out = [];
          for (var i = 0; i < arr.length; i++) {
            var v = fn.call(arr[i], i, arr[i]);
            if (v !== null && v !== undefined) out.push(v);
          }
          return wrap(out);
        },
        attr: function(name) {
          if (!arr.length || !name) return undefined;
          var key = String(name).toLowerCase();
          var attrs = arr[0].attrs || {};
          return Object.prototype.hasOwnProperty.call(attrs, key) ? attrs[key] : undefined;
        },
        text: function() {
          var out = "";
          for (var i = 0; i < arr.length; i++) out += getText(arr[i]);
          return out;
        },
        html: function() {
          return arr.length ? getText(arr[0]) : "";
        }
      };
      for (var idx = 0; idx < arr.length; idx++) obj[idx] = arr[idx];
      return obj;
    }

    var $ = function(selector, context) {
      if (!selector) return wrap([]);
      if (typeof selector === "object") {
        if (selector.type === "tag" || selector.type === "text" || selector.type === "root") {
          return wrap([selector]);
        }
        return selector;
      }
      var roots = context ? wrap(typeof context === "object" && context.length !== undefined ? context.toArray() : [context]).toArray() : [root];
      return wrap(roots).find(String(selector));
    };
    $.root = function() { return wrap([root]); };
    $.html = function() { return ""; };
    return $;
  }

  function buildCtx(customSettings) {
    var mergedSettings = {};
    if (__weboxPlugin && __weboxPlugin.settings && Array.isArray(__weboxPlugin.settings.fields)) {
      var fields = __weboxPlugin.settings.fields;
      for (var i = 0; i < fields.length; i++) {
        var f = fields[i];
        if (f && f.key && f["default"] !== undefined) {
          mergedSettings[f.key] = f["default"];
        }
      }
    }
    if (customSettings && typeof customSettings === "object") {
      for (var k in customSettings) {
        if (Object.prototype.hasOwnProperty.call(customSettings, k)) {
          mergedSettings[k] = customSettings[k];
        }
      }
    }

    return {
      settings: mergedSettings,
      signal: {
        aborted: false,
        throwIfAborted: function() {}
      },
      cache: {
        generation: 1,
        seconds: function(s) { return s; }
      },
      crypto: {
        md5: function(s) { return __wbx_md5(String(s || "")); },
        sha256: function(s) { return __wbx_sha256(String(s || "")); },
        base64Encode: function(s) { return __wbx_b64_encode(String(s || "")); },
        base64Decode: function(s) { return __wbx_b64_decode(String(s || "")); },
        hmac: function(algo, data, key, opts) { return __wbx_hmac(String(algo || "SHA256"), String(data || ""), String(key || ""), opts || {}); },
        aesEncrypt: function(data, key, iv, opts) { return __wbx_aes(true, String(data || ""), String(key || ""), String(iv || ""), opts || {}); },
        aesDecrypt: function(data, key, iv, opts) { return __wbx_aes(false, String(data || ""), String(key || ""), String(iv || ""), opts || {}); }
      },
      url: {
        resolve: function(p, b) { return __wbx_url_resolve(String(p || ""), String(b || "")); },
        origin: function(u) { return __wbx_url_origin(String(u || "")); }
      },
      html: {
        load: function(h) { return createCheerio(h); }
      },
      http: {
        get: function(url, options) {
          return new Promise(function(resolve, reject) {
            __wbx_http_get(String(url), options || {}, function(err, res) {
              if (err) {
                var e = new Error(String(err));
                e.code = "NETWORK";
                reject(e);
              } else {
                resolve(res);
              }
            });
          });
        },
        post: function(url, options) {
          return new Promise(function(resolve, reject) {
            __wbx_http_post(String(url), options || {}, function(err, res) {
              if (err) {
                var e = new Error(String(err));
                e.code = "NETWORK";
                reject(e);
              } else {
                resolve(res);
              }
            });
          });
        }
      },
      fail: function(code, message, meta) {
        var err = new Error("WBX_ERROR:" + JSON.stringify({ code: code, message: message, meta: meta || null }));
        err.code = code;
        throw err;
      }
    };
  }

  global.__wbx_run_action = function(callId, action, paramsJson, settingsJson) {
    function finish(payload) {
      __wbx_finish_call(callId, JSON.stringify(payload));
    }
    try {
      if (!__weboxPlugin) {
        finish({ ok: false, code: "NOT_DEFINED", message: "脚本未调用 WeBox.define(...)" });
        return;
      }
      var params = JSON.parse(paramsJson || "{}");
      var settings = JSON.parse(settingsJson || "{}");
      var ctx = buildCtx(settings);

      if (action === "mediaRequest") {
        var mfn = __weboxPlugin.media && __weboxPlugin.media[params.processorName || "request"];
        if (typeof mfn !== "function") {
          finish({ ok: true, data: { url: params.url, headers: params.headers || {} } });
          return;
        }
        Promise.resolve(mfn.call(__weboxPlugin.media, ctx, params)).then(
          function(data) { finish({ ok: true, data: data || null }); },
          function(err) { finish({ ok: false, code: "MEDIA_ERROR", message: String(err) }); }
        );
        return;
      }

      var fn = __weboxPlugin[action];
      if (typeof fn !== "function") {
        finish({ ok: false, code: "UNSUPPORTED", message: "插件未实现方法: " + action });
        return;
      }
      Promise.resolve(fn.call(__weboxPlugin, ctx, params)).then(
        function(data) {
          finish({ ok: true, data: data === undefined ? null : data });
        },
        function(err) {
          var msg = err && err.message ? String(err.message) : String(err);
          var code = (err && err.code) ? String(err.code) : "PLUGIN_ERROR";
          if (msg.indexOf("WBX_ERROR:") === 0) {
            try {
              var parsed = JSON.parse(msg.slice("WBX_ERROR:".length));
              code = parsed.code || code;
              msg = parsed.message || msg;
            } catch (_) {}
          }
          finish({ ok: false, code: code, message: msg });
        }
      );
    } catch (e) {
      finish({ ok: false, code: "RUNTIME_ERROR", message: e && e.message ? String(e.message) : String(e) });
    }
  };
})(this);
"""#
}
