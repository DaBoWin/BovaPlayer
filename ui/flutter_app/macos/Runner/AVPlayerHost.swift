import AVFoundation
import Cocoa
import CoreMedia
import CoreVideo
import Darwin
import FlutterMacOS

/// State shared by the display-link thread and Flutter's raster thread.
/// It does not own the host, a display link, a player, or a dispatch queue.
private final class AVPlayerFrameStore {
  struct Metrics {
    var captured: Int64 = 0
    var rendered: Int64 = 0
    var consumed: Int64 = 0
    var copyCalls: Int64 = 0
    var firstCapturedMs: Double = -1
    var firstConsumedMs: Double = -1
    var width = 0
    var height = 0
    var hasFrame = false
    var ioSurfaceBacked = false
  }

  private let condition = NSCondition()
  private var output: AVPlayerItemVideoOutput?
  private var currentFrame: CVPixelBuffer?
  private var acceptingFrames = false
  private var acceptingCopies = false
  private var capturesInFlight = 0
  private var generation: UInt64 = 0
  private var frameSequence: Int64 = 0
  private var lastConsumedSequence: Int64 = 0
  private var startedAt: TimeInterval = 0
  private var metrics = Metrics()
  private var reportedInvalidBuffer = false
  private var onFrame: ((UInt64) -> Void)?
  private var onFirstConsumption: ((UInt64, Double) -> Void)?
  private var onInvalidBuffer: ((UInt64) -> Void)?

  func setCallbacks(
    onFrame: @escaping (UInt64) -> Void,
    onFirstConsumption: @escaping (UInt64, Double) -> Void,
    onInvalidBuffer: @escaping (UInt64) -> Void
  ) {
    condition.lock()
    self.onFrame = onFrame
    self.onFirstConsumption = onFirstConsumption
    self.onInvalidBuffer = onInvalidBuffer
    condition.unlock()
  }

  /// The previous display link must already have been stopped and drained.
  func begin(output: AVPlayerItemVideoOutput, generation: UInt64, startedAt: TimeInterval) {
    condition.lock()
    assert(capturesInFlight == 0)
    self.output = output
    self.generation = generation
    self.startedAt = startedAt
    currentFrame = nil
    frameSequence = 0
    lastConsumedSequence = 0
    metrics = Metrics()
    reportedInvalidBuffer = false
    acceptingFrames = true
    acceptingCopies = true
    condition.unlock()
  }

  func stopAcceptingFrames() {
    condition.lock()
    acceptingFrames = false
    condition.unlock()
  }

  func waitUntilIdle() {
    condition.lock()
    while capturesInFlight != 0 {
      condition.wait()
    }
    condition.unlock()
  }

  /// Called only after stopping the display link and waiting for captures.
  func detach() {
    condition.lock()
    assert(capturesInFlight == 0)
    acceptingFrames = false
    acceptingCopies = false
    output = nil
    currentFrame = nil
    metrics.hasFrame = false
    condition.unlock()
  }

  func capture(atHostTime hostTime: CFTimeInterval) {
    condition.lock()
    guard acceptingFrames, let output = output else {
      condition.unlock()
      return
    }
    capturesInFlight += 1
    let capturedGeneration = generation
    condition.unlock()
    defer {
      condition.lock()
      capturesInFlight -= 1
      condition.broadcast()
      condition.unlock()
    }

    // AVPlayerItemVideoOutput maps the display's host clock into the item's
    // timeline. Reading player.currentItem/currentTime from this thread is not
    // necessary, including after a seek or a rate change.
    let itemTime = output.itemTime(forHostTime: hostTime)
    guard itemTime.isNumeric, output.hasNewPixelBuffer(forItemTime: itemTime),
          let buffer = output.copyPixelBuffer(forItemTime: itemTime, itemTimeForDisplay: nil) else {
      return
    }
    let isBGRA = CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA
    let hasIOSurface = CVPixelBufferGetIOSurface(buffer) != nil

    condition.lock()
    guard acceptingFrames, generation == capturedGeneration else {
      condition.unlock()
      return
    }
    guard isBGRA, hasIOSurface else {
      let callback = reportedInvalidBuffer ? nil : onInvalidBuffer
      reportedInvalidBuffer = true
      condition.unlock()
      callback?(capturedGeneration)
      return
    }
    currentFrame = buffer
    frameSequence &+= 1
    metrics.captured &+= 1
    metrics.width = CVPixelBufferGetWidth(buffer)
    metrics.height = CVPixelBufferGetHeight(buffer)
    metrics.hasFrame = true
    metrics.ioSurfaceBacked = hasIOSurface
    if metrics.firstCapturedMs < 0 {
      metrics.firstCapturedMs = max(0, (ProcessInfo.processInfo.systemUptime - startedAt) * 1000)
    }
    let callback = onFrame
    condition.unlock()
    // Exactly one notification is scheduled for every newly captured buffer.
    callback?(capturedGeneration)
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    condition.lock()
    metrics.copyCalls &+= 1
    guard acceptingCopies, let buffer = currentFrame else {
      condition.unlock()
      return nil
    }
    // Flutter may request the same frame again (paused redraw, resize, etc.).
    // Keep it until its replacement/teardown, and give each caller a +1 retain.
    let retained = Unmanaged.passRetained(buffer)
    metrics.consumed &+= 1
    if lastConsumedSequence != frameSequence {
      lastConsumedSequence = frameSequence
      metrics.rendered &+= 1
    }
    var startupCallback: ((UInt64, Double) -> Void)?
    if metrics.firstConsumedMs < 0 {
      metrics.firstConsumedMs = max(0, (ProcessInfo.processInfo.systemUptime - startedAt) * 1000)
      startupCallback = onFirstConsumption
    }
    let consumedGeneration = generation
    let startupMs = metrics.firstConsumedMs
    condition.unlock()
    startupCallback?(consumedGeneration, startupMs)
    return retained
  }

  func snapshot() -> Metrics {
    condition.lock()
    defer { condition.unlock() }
    return metrics
  }
}

/// Counts active native hosts across engines without retaining any host/engine.
/// Each instance is a once-only lease, balanced by teardown or final release.
private final class AVPlayerHostLifetime {
  private static let lock = NSLock()
  private static var activeCount = 0
  private var active = true

  static var count: Int {
    lock.lock()
    defer { lock.unlock() }
    return activeCount
  }

  init() {
    Self.lock.lock()
    Self.activeCount += 1
    Self.lock.unlock()
  }

  func end() {
    Self.lock.lock()
    defer { Self.lock.unlock() }
    guard active else { return }
    active = false
    Self.activeCount -= 1
    assert(Self.activeCount >= 0)
  }

  deinit { end() }
}

/// AVPlayerItemVideoOutput -> IOSurface-backed BGRA buffers -> FlutterTexture.
/// This requests a compatible output format; it does not promise hardware
/// decoding, HDR preservation, zero copies, or a completed display scan-out.
/// Player/item/channel state is main-thread-only. Pixel state is separately locked.
final class AVPlayerHost: NSObject, FlutterTexture {
  private enum Lifecycle {
    case idle, preparing, ready, ended, failed, disposed
  }

  static var totalActiveHostCount: Int { AVPlayerHostLifetime.count }

  private let lifetime = AVPlayerHostLifetime()
  private let player = AVPlayer()
  private let frames = AVPlayerFrameStore()
  private var item: AVPlayerItem?
  private var videoOutput: AVPlayerItemVideoOutput?
  private var displayLink: CVDisplayLink?
  // Setup/teardown diagnostics only; these never stand in for video-frame
  // captures, Flutter texture consumption, or a successfully running clock.
  private var frameClockDiagnostics: [String: Any] = ["backend": "CVDisplayLink", "phase": "idle"]
  private var itemObservations: [NSKeyValueObservation] = []
  private var playerObservations: [NSKeyValueObservation] = []
  private var notificationTokens: [NSObjectProtocol] = []
  private var metricsTimer: DispatchSourceTimer?
  private var prepareTimeout: DispatchWorkItem?
  private var seekTimeout: DispatchWorkItem?
  private var prepareResult: FlutterResult?
  private var seekResult: FlutterResult?
  private var generation: UInt64 = 0
  private var seekGeneration: UInt64 = 0
  private var lifecycle: Lifecycle = .idle
  private var wantsPlayback = false
  private var hasRequestedPlayback = false
  private var requestedRate: Float = 1
  private var requestedBufferSeconds: Double = 0
  private var networkAsset = false
  private var observedBitrate: Double = -1
  private var indicatedBitrate: Double = -1
  private var lastErrorMessage: String?
  private var audioDiagnostics: String = "pending"
  private var audioCheckInFlight = false
  private var lastSampleAt: TimeInterval = 0
  private var lastCPUSeconds: Double?
  private var lastSampleFrames = AVPlayerFrameStore.Metrics()

  /// Both callbacks run on the main thread, including notifications originating
  /// from Flutter's raster thread or CoreVideo's display-link thread.
  var onEvent: (([String: Any]) -> Void)?
  var onTextureFrameAvailable: (() -> Void)?

  override init() {
    super.init()
    player.automaticallyWaitsToMinimizeStalling = true
    player.isMuted = false
    player.volume = 1.0
    frames.setCallbacks(
      onFrame: { [weak self] generation in
        DispatchQueue.main.async { [weak self] in
          guard let self = self, self.generation == generation,
                self.lifecycle != .disposed, self.lifecycle != .failed else { return }
          self.onTextureFrameAvailable?()
        }
      },
      onFirstConsumption: { [weak self] generation, ms in
        DispatchQueue.main.async { [weak self] in
          guard let self = self, self.generation == generation,
                self.lifecycle != .disposed, self.lifecycle != .failed else { return }
          self.onEvent?(["type": "startup", "ms": ms])
        }
      },
      onInvalidBuffer: { [weak self] generation in
        DispatchQueue.main.async { [weak self] in
          guard let self = self, self.generation == generation,
                self.lifecycle != .disposed, self.lifecycle != .failed else { return }
          self.fail(code: "UNSUPPORTED_PIXEL_BUFFER", message: "AVPlayer 未输出可供 Flutter 使用的 IOSurface BGRA 视频帧。")
        }
      }
    )
    observePlayer(\.timeControlStatus)
    observePlayer(\.rate)
    playerObservations.append(player.observe(\.status, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.lifecycle != .disposed else { return }
        if self.player.status == .failed {
          self.fail(code: "PLAYER_FAILED", message: Self.safeError("播放器失败", self.player.error))
        }
      }
    })
  }

  deinit {
    // Usually teardown already ran on the platform thread before unregistering
    // the texture. This fallback also makes final release on a raster thread safe:
    // no queued closure owns the host, and a display callback owns only frames.
    metricsTimer?.cancel()
    prepareTimeout?.cancel()
    seekTimeout?.cancel()
    stopAndDrainDisplayLink()
    frames.detach()
    for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
    for observation in itemObservations + playerObservations { observation.invalidate() }
    lifetime.end()
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    return frames.copyPixelBuffer()
  }

  func prepare(
    urlString: String,
    headers: [String: String],
    preferredBufferSeconds: Double,
    result: @escaping FlutterResult
  ) {
    precondition(Thread.isMainThread)
    guard lifecycle != .disposed else {
      result(Self.error("DISPOSED", "播放器已销毁。"))
      return
    }
    guard let url = Self.mediaURL(urlString), preferredBufferSeconds.isFinite,
          preferredBufferSeconds >= 0 else {
      result(Self.error("BAD_ARGS", "媒体地址或缓冲时长无效。"))
      return
    }

    generation &+= 1
    let currentGeneration = generation
    finishPrepare(Self.error("PREPARE_CANCELLED", "准备操作被新的媒体替换。"))
    finishSeek(Self.error("SEEK_CANCELLED", "跳转操作被新的媒体替换。"))
    stopMetricsTimer()
    releaseCurrentItem()
    lifecycle = .preparing
    wantsPlayback = false
    hasRequestedPlayback = false
    lastErrorMessage = nil
    audioDiagnostics = "pending"
    audioCheckInFlight = false
    requestedBufferSeconds = min(preferredBufferSeconds, 120)
    networkAsset = !url.isFileURL
    observedBitrate = -1
    indicatedBitrate = -1
    prepareResult = result

    let startedAt = ProcessInfo.processInfo.systemUptime
    let options = Self.assetOptions(for: url, headers: headers)
    let asset = AVURLAsset(url: url, options: options)
    let newItem = AVPlayerItem(asset: asset)
    newItem.preferredForwardBufferDuration = requestedBufferSeconds
    newItem.canUseNetworkResourcesForLiveStreamingWhilePaused = false
    let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ])
    output.suppressesPlayerRendering = true
    newItem.add(output)
    item = newItem
    videoOutput = output
    frames.begin(output: output, generation: currentGeneration, startedAt: startedAt)
    installObservers(for: newItem, generation: currentGeneration)
    player.replaceCurrentItem(with: newItem)

    if let clockFailure = startDisplayLink() {
      fail(code: "DISPLAY_LINK_FAILED", message: "无法启动视频帧时钟（\(clockFailure)）。")
      return
    }
    startMetricsTimer()
    let timeout = DispatchWorkItem { [weak self] in
      guard let self = self, self.generation == currentGeneration,
            self.prepareResult != nil else { return }
      self.fail(code: "PREPARE_TIMEOUT", message: "媒体在 30 秒内未进入可播放状态。")
    }
    prepareTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: timeout)
    emitState()
  }

  func play() -> FlutterError? {
    precondition(Thread.isMainThread)
    guard isReady else { return Self.error("NOT_READY", "媒体尚未准备完成。") }
    wantsPlayback = true
    hasRequestedPlayback = true
    if lifecycle == .ended { lifecycle = .ready }
    player.play()
    player.rate = requestedRate
    emitState()
    return nil
  }

  func pause() {
    precondition(Thread.isMainThread)
    wantsPlayback = false
    player.pause()
    emitState()
  }

  func setVolume(_ volume: Double) {
    precondition(Thread.isMainThread)
    let clamped = Float(min(1, max(0, volume)))
    player.isMuted = clamped <= 0.0001
    player.volume = clamped
  }

  /// Changing the preferred rate while paused does not implicitly start playback.
  func setRate(_ rate: Double) {
    precondition(Thread.isMainThread)
    if rate == 0 {
      pause()
    } else {
      requestedRate = Float(rate)
      if wantsPlayback { player.rate = requestedRate }
      emitState()
    }
  }

  func seek(toSeconds seconds: Double, result: @escaping FlutterResult) {
    precondition(Thread.isMainThread)
    guard isReady, let item = item else {
      result(Self.error("NOT_READY", "媒体尚未准备完成。"))
      return
    }
    guard seconds.isFinite, seconds >= 0 else {
      result(Self.error("BAD_ARGS", "跳转时间必须为非负有限秒数。"))
      return
    }
    let duration = item.duration.seconds
    let target = duration.isFinite && duration > 0 ? min(seconds, duration) : seconds
    let targetTime = CMTime(seconds: target, preferredTimescale: 600)
    guard targetTime.isNumeric else {
      result(Self.error("BAD_ARGS", "跳转时间超出原生时间轴范围。"))
      return
    }
    finishSeek(Self.error("SEEK_CANCELLED", "跳转操作被新的跳转替换。"))
    item.cancelPendingSeeks()
    seekGeneration &+= 1
    let currentSeek = seekGeneration
    let currentGeneration = generation
    seekResult = result
    if lifecycle == .ended { lifecycle = .ready }

    player.seek(
      to: targetTime,
      toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { [weak self] finished in
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.generation == currentGeneration,
              self.seekGeneration == currentSeek, self.seekResult != nil else { return }
        self.finishSeek(finished ? nil : Self.error("SEEK_INTERRUPTED", "原生跳转未完成。"))
        self.emitState()
      }
    }
    let timeout = DispatchWorkItem { [weak self] in
      guard let self = self, self.generation == currentGeneration,
            self.seekGeneration == currentSeek, self.seekResult != nil else { return }
      self.finishSeek(Self.error("SEEK_TIMEOUT", "原生跳转在 15 秒内未完成。"))
      self.item?.cancelPendingSeeks()
    }
    seekTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: timeout)
  }

  func selectAudioTrack(index: Int) -> Any? {
    precondition(Thread.isMainThread)
    guard isReady, let item = item else {
      return Self.error("NOT_READY", "媒体未准备就绪，无法切换音轨。")
    }
    guard let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible),
          index >= 0, index < group.options.count else {
      return Self.error("BAD_ARGS", "音轨索引无效。")
    }
    item.select(group.options[index], in: group)
    emitState()
    return nil
  }

  func snapshot() -> [String: Any] {
    precondition(Thread.isMainThread)
    let frameMetrics = frames.snapshot()
    let position = Self.finiteNonnegative(player.currentTime().seconds)
    let rawDuration = item?.duration.seconds ?? 0
    let duration = Self.finiteNonnegative(rawDuration)
    let size = item?.presentationSize ?? .zero
    let width = frameMetrics.width > 0 ? frameMetrics.width : Self.dimension(size.width)
    let height = frameMetrics.height > 0 ? frameMetrics.height : Self.dimension(size.height)
    let bufferedEnd = contiguousBufferedEnd(at: position)
    let playing = player.timeControlStatus == .playing && player.rate != 0
    var audioTracksPayload: [[String: Any]] = []
    var selectedAudioIdx = 0
    if let currentItem = item, currentItem.status == .readyToPlay,
       let group = currentItem.asset.mediaSelectionGroup(forMediaCharacteristic: .audible) {
      let selectedOption = currentItem.currentMediaSelection.selectedMediaOption(in: group)
      for (idx, option) in group.options.enumerated() {
        if let selected = selectedOption, option == selected {
          selectedAudioIdx = idx
        }
        audioTracksPayload.append([
          "index": idx,
          "title": option.displayName,
          "language": option.extendedLanguageTag ?? "",
        ])
      }
    }
    var snapshot: [String: Any] = [
      "width": width,
      "height": height,
      "state": stateName,
      "status": statusName,
      "timeControlStatus": timeControlName,
      "position": position,
      "duration": duration,
      "isLive": item != nil && !rawDuration.isFinite,
      "rate": Double(player.rate),
      "requestedRate": Double(requestedRate),
      "volume": Double(player.volume),
      "isPlaying": playing,
      "audioTracks": audioTracksPayload,
      "selectedAudioTrackIndex": selectedAudioIdx,
      "audioDiagnostics": audioDiagnostics,
      // Seconds buffered ahead of the current position, not an absolute endpoint.
      "bufferedSeconds": max(0, bufferedEnd - position),
      "bufferedPosition": bufferedEnd,
      "preferredBufferSeconds": item?.preferredForwardBufferDuration ?? requestedBufferSeconds,
      "requestedBufferSeconds": requestedBufferSeconds,
      "observedBitrate": observedBitrate,
      "indicatedBitrate": indicatedBitrate,
      "capturedFramesTotal": frameMetrics.captured,
      // Distinct video buffers actually requested by Flutter, not display scan-outs.
      "renderedFramesTotal": frameMetrics.rendered,
      // Successful copies including repeated requests for the current frame.
      "consumedFramesTotal": frameMetrics.consumed,
      "copyPixelBufferCallsTotal": frameMetrics.copyCalls,
      "firstCapturedFrameMs": frameMetrics.firstCapturedMs,
      "firstConsumedFrameMs": frameMetrics.firstConsumedMs,
      "startupMs": frameMetrics.firstConsumedMs,
      "hasFrame": frameMetrics.hasFrame,
      "ioSurfaceBacked": frameMetrics.ioSurfaceBacked,
      "dropped": -1,
      "gpuPercent": -1.0,
      "frameClock": frameClockSnapshot(),
    ]
    if let message = lastErrorMessage { snapshot["error"] = message }
    return snapshot
  }

  func teardown() {
    precondition(Thread.isMainThread)
    guard lifecycle != .disposed else { return }
    lifecycle = .disposed
    generation &+= 1
    wantsPlayback = false
    onEvent = nil
    onTextureFrameAvailable = nil
    stopMetricsTimer()
    finishPrepare(Self.error("DISPOSED", "播放器在准备完成前已销毁。"))
    finishSeek(Self.error("DISPOSED", "播放器在跳转完成前已销毁。"))
    releaseCurrentItem()
    for observation in playerObservations { observation.invalidate() }
    playerObservations.removeAll()
    lifetime.end()
  }

  // MARK: Display-link ownership

  /// Capture display/session facts before clock creation and on explicit debug
  /// requests only, not on every video frame or periodic performance sample.
  /// An online but sleeping display is not an active display: CoreVideo can then
  /// reject CreateWithActiveCGDisplays with kCVReturnInvalidArgument (-6661).
  static func frameClockEnvironment() -> [String: Any] {
    precondition(Thread.isMainThread)
    var activeCount: UInt32 = 0
    let activeStatus = CGGetActiveDisplayList(0, nil, &activeCount)
    var onlineCount: UInt32 = 0
    let onlineStatus = CGGetOnlineDisplayList(0, nil, &onlineCount)
    let mainDisplay = CGMainDisplayID()
    var environment: [String: Any] = [
      "activeDisplayQueryCGError": Int(activeStatus.rawValue),
      "activeDisplayCount": Int(activeCount),
      "onlineDisplayQueryCGError": Int(onlineStatus.rawValue),
      "onlineDisplayCount": Int(onlineCount),
      "mainDisplayId": Int(mainDisplay),
      "nsScreenCount": NSScreen.screens.count,
      "appIsActive": NSApp?.isActive ?? false,
      "appIsRunning": NSApp?.isRunning ?? false,
      "isMainThread": Thread.isMainThread,
    ]
    if mainDisplay != kCGNullDirectDisplay {
      environment["mainDisplayIsAsleep"] = CGDisplayIsAsleep(mainDisplay) != 0
    }
    if onlineStatus == .success, onlineCount > 0 {
      let capacity = min(onlineCount, 64)
      var displays = [CGDirectDisplayID](repeating: 0, count: Int(capacity))
      var listed: UInt32 = 0
      let listStatus = displays.withUnsafeMutableBufferPointer {
        CGGetOnlineDisplayList(capacity, $0.baseAddress, &listed)
      }
      environment["onlineDisplayListCGError"] = Int(listStatus.rawValue)
      environment["onlineDisplayListTruncated"] = onlineCount > capacity
      if listStatus == .success {
        environment["onlineDisplays"] = displays.prefix(Int(min(listed, capacity))).map { display in
          [
            "id": Int(display),
            "active": CGDisplayIsActive(display) != 0,
            "online": CGDisplayIsOnline(display) != 0,
            "asleep": CGDisplayIsAsleep(display) != 0,
            "main": CGDisplayIsMain(display) != 0,
            "builtin": CGDisplayIsBuiltin(display) != 0,
          ] as [String: Any]
        }
      }
    }
    return environment
  }

  private func frameClockSnapshot() -> [String: Any] {
    var snapshot = frameClockDiagnostics
    snapshot["isRunning"] = displayLink.map { CVDisplayLinkIsRunning($0) } ?? false
    return snapshot
  }

  /// Returns a real CoreVideo failure description, or nil only after Start
  /// actually succeeds. No display-less timer or synthetic success fallback.
  private func startDisplayLink() -> String? {
    frameClockDiagnostics = [
      "backend": "CVDisplayLink",
      "phase": "creating",
      "environmentAtStart": Self.frameClockEnvironment(),
    ]
    var newLink: CVDisplayLink?
    let createStatus = CVDisplayLinkCreateWithActiveCGDisplays(&newLink)
    frameClockDiagnostics["createCVReturn"] = Int(createStatus)
    frameClockDiagnostics["createdLink"] = newLink != nil
    guard createStatus == kCVReturnSuccess, let link = newLink else {
      return recordDisplayLinkFailure(stage: "createActiveDisplays", status: createStatus)
    }
    let frameStore = frames
    // The retained block owns only the independent frame store, never this host
    // or the link itself. No unsafe unretained host pointer or queue retain cycle.
    let callbackStatus = CVDisplayLinkSetOutputHandler(link) { _, _, outputTime, _, _ in
      autoreleasepool {
        let hostTime = Double(outputTime.pointee.hostTime) / CVGetHostClockFrequency()
        frameStore.capture(atHostTime: hostTime)
      }
      return kCVReturnSuccess
    }
    frameClockDiagnostics["setOutputHandlerCVReturn"] = Int(callbackStatus)
    guard callbackStatus == kCVReturnSuccess else {
      return recordDisplayLinkFailure(stage: "setOutputHandler", status: callbackStatus)
    }
    displayLink = link
    let startStatus = CVDisplayLinkStart(link)
    frameClockDiagnostics["startCVReturn"] = Int(startStatus)
    guard startStatus == kCVReturnSuccess else {
      return recordDisplayLinkFailure(stage: "start", status: startStatus)
    }
    frameClockDiagnostics["phase"] = "running"
    return nil
  }

  private func recordDisplayLinkFailure(stage: String, status: CVReturn) -> String {
    frameClockDiagnostics["phase"] = "failed"
    frameClockDiagnostics["failureStage"] = stage
    frameClockDiagnostics["failureCVReturn"] = Int(status)
    let environment = frameClockDiagnostics["environmentAtStart"] as? [String: Any] ?? [:]
    let activeCount = environment["activeDisplayCount"] as? Int ?? -1
    let onlineCount = environment["onlineDisplayCount"] as? Int ?? -1
    let asleep = (environment["mainDisplayIsAsleep"] as? Bool).map { $0 ? "true" : "false" } ?? "unknown"
    // Only stage names, numeric codes and display state: never media paths,
    // URLs, headers, display names, or account/authorization information.
    let failure = "\(stage), CVReturn=\(status), activeDisplays=\(activeCount), onlineDisplays=\(onlineCount), mainAsleep=\(asleep)"
    if let data = try? JSONSerialization.data(withJSONObject: frameClockDiagnostics, options: [.sortedKeys]),
       let json = String(data: data, encoding: .utf8) {
      NSLog("[Bova AVPlayer] frame clock failure: %@", json)
    }
    return failure
  }

  private func stopAndDrainDisplayLink() {
    frames.stopAcceptingFrames()
    if let link = displayLink, CVDisplayLinkIsRunning(link) {
      frameClockDiagnostics["stopCVReturn"] = Int(CVDisplayLinkStop(link))
    }
    // A capture never dispatches synchronously to the main thread, so the
    // platform thread can safely wait for any in-flight output.copyPixelBuffer.
    frames.waitUntilIdle()
    displayLink = nil
    if frameClockDiagnostics["phase"] as? String == "running" {
      frameClockDiagnostics["phase"] = "stopped"
    }
  }

  private func releaseCurrentItem() {
    // Do not release/reassign the AVPlayerItemVideoOutput or current buffer
    // until the display link has stopped and all captures have left the gate.
    stopAndDrainDisplayLink()
    for observation in itemObservations { observation.invalidate() }
    itemObservations.removeAll()
    for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
    notificationTokens.removeAll()
    player.pause()
    item?.cancelPendingSeeks()
    item?.asset.cancelLoading()
    if let output = videoOutput { item?.remove(output) }
    frames.detach()
    videoOutput = nil
    player.replaceCurrentItem(with: nil)
    item = nil
  }

  // MARK: Item-scoped readiness, errors and playback state

  private func installObservers(for item: AVPlayerItem, generation: UInt64) {
    itemObservations.append(item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
      DispatchQueue.main.async { [weak self, weak observedItem] in
        guard let self = self, let observedItem = observedItem,
              self.generation == generation, self.item === observedItem,
              self.lifecycle != .disposed else { return }
        switch observedItem.status {
        case .readyToPlay:
          if self.lifecycle == .preparing {
            if self.audioCheckInFlight { return }
            self.audioCheckInFlight = true
            self.verifyAndActivateAudibleTrackAsync(for: observedItem, generation: generation) { [weak self] audioFailure in
              guard let self = self, self.generation == generation,
                    self.item === observedItem, self.lifecycle == .preparing else { return }
              self.audioCheckInFlight = false
              if let audioFailure = audioFailure {
                self.fail(code: "UNSUPPORTED_AUDIO_TRACK", message: audioFailure)
                return
              }
              self.lifecycle = .ready
              var ready = self.snapshot()
              ready["ok"] = true
              self.finishPrepare(ready)
              self.emitState()
            }
            return
          }
          self.emitState()
        case .failed:
          self.fail(code: "PREPARE_FAILED", message: Self.safeError("媒体加载失败", observedItem.error))
        case .unknown:
          self.emitState()
        @unknown default:
          self.fail(code: "UNKNOWN_ITEM_STATUS", message: "AVPlayer 返回了未知媒体状态。")
        }
      }
    })
    observeItem(item, \.presentationSize, generation: generation)
    observeItem(item, \.duration, generation: generation)
    observeItem(item, \.isPlaybackBufferEmpty, generation: generation)
    observeItem(item, \.isPlaybackLikelyToKeepUp, generation: generation)

    let names: [Notification.Name] = [
      AVPlayerItem.failedToPlayToEndTimeNotification,
      AVPlayerItem.didPlayToEndTimeNotification,
      AVPlayerItem.playbackStalledNotification,
      AVPlayerItem.newAccessLogEntryNotification,
      AVPlayerItem.newErrorLogEntryNotification,
    ]
    for name in names {
      let token = NotificationCenter.default.addObserver(forName: name, object: item, queue: nil) {
        [weak self, weak item] notification in
        // A posting decoder thread must never wait synchronously for the
        // platform thread while that thread is stopping/draining frame capture.
        DispatchQueue.main.async { [weak self, weak item] in
          guard let self = self, let item = item, self.generation == generation,
                self.item === item, self.lifecycle != .disposed else { return }
          switch notification.name {
          case AVPlayerItem.failedToPlayToEndTimeNotification:
            let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
            self.fail(code: "PLAYBACK_FAILED", message: Self.safeError("播放失败", error ?? item.error))
          case AVPlayerItem.didPlayToEndTimeNotification:
            self.lifecycle = .ended
            self.wantsPlayback = false
            self.onEvent?(["type": "eos"])
            self.emitState()
          case AVPlayerItem.playbackStalledNotification:
            self.onEvent?(["type": "stalled"])
            self.emitState()
          case AVPlayerItem.newAccessLogEntryNotification:
            self.adaptBufferFromAccessLog(item)
          case AVPlayerItem.newErrorLogEntryNotification:
            // An error-log entry can describe a recoverable network retry. Only
            // a failed item is terminal; never forward its URI/headers/userInfo.
            if item.status == .failed {
              self.fail(code: "PLAYBACK_FAILED", message: Self.safeError("播放失败", item.error))
            }
          default:
            break
          }
        }
      }
      notificationTokens.append(token)
    }
  }

  private func observeItem<Value>(_ item: AVPlayerItem, _ keyPath: KeyPath<AVPlayerItem, Value>, generation: UInt64) {
    itemObservations.append(item.observe(keyPath, options: [.new]) { [weak self] observedItem, _ in
      DispatchQueue.main.async { [weak self, weak observedItem] in
        guard let self = self, let observedItem = observedItem,
              self.generation == generation, self.item === observedItem,
              self.lifecycle != .disposed else { return }
        self.emitState()
      }
    })
  }

  private func observePlayer<Value>(_ keyPath: KeyPath<AVPlayer, Value>) {
    playerObservations.append(player.observe(keyPath, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async { [weak self] in
        guard let self = self, self.lifecycle != .disposed else { return }
        self.emitState()
      }
    })
  }

  private var isReady: Bool {
    return lifecycle != .disposed && lifecycle != .failed && item?.status == .readyToPlay
  }

  private var stateName: String {
    switch lifecycle {
    case .idle: return "idle"
    case .preparing: return "preparing"
    case .failed: return "failed"
    case .ended: return "ended"
    case .disposed: return "disposed"
    case .ready:
      if player.timeControlStatus == .playing { return "playing" }
      if player.timeControlStatus == .waitingToPlayAtSpecifiedRate || wantsPlayback { return "buffering" }
      return hasRequestedPlayback ? "paused" : "ready"
    }
  }

  private var statusName: String {
    if lifecycle == .failed { return "failed" }
    switch item?.status {
    case .readyToPlay?: return "readyToPlay"
    case .failed?: return "failed"
    default: return "unknown"
    }
  }

  private var timeControlName: String {
    switch player.timeControlStatus {
    case .playing: return "playing"
    case .waitingToPlayAtSpecifiedRate: return "waitingToPlayAtSpecifiedRate"
    default: return "paused"
    }
  }

  private func emitState() {
    guard lifecycle != .disposed else { return }
    var event = snapshot()
    event["type"] = "state"
    onEvent?(event)
  }

  private func fail(code: String, message: String) {
    guard lifecycle != .failed, lifecycle != .disposed else { return }
    lifecycle = .failed
    lastErrorMessage = message
    wantsPlayback = false
    let error = Self.error(code, message)
    finishPrepare(error)
    finishSeek(error)
    stopMetricsTimer()
    releaseCurrentItem()
    onEvent?(["type": "error", "code": code, "message": message])
    emitState()
  }

  private func finishPrepare(_ value: Any?) {
    prepareTimeout?.cancel()
    prepareTimeout = nil
    let completion = prepareResult
    prepareResult = nil
    completion?(value)
  }

  private func finishSeek(_ value: Any?) {
    seekTimeout?.cancel()
    seekTimeout = nil
    let completion = seekResult
    seekResult = nil
    completion?(value)
  }

  private func adaptBufferFromAccessLog(_ item: AVPlayerItem) {
    guard let event = item.accessLog()?.events.last else { return }
    observedBitrate = event.observedBitrate.isFinite && event.observedBitrate > 0 ? event.observedBitrate : -1
    indicatedBitrate = event.indicatedBitrate.isFinite && event.indicatedBitrate > 0 ? event.indicatedBitrate : -1
    // Zero explicitly delegates buffering to AVFoundation. Adapt only with real
    // access-log bandwidth measurements and an explicit nonzero buffer hint.
    guard networkAsset, requestedBufferSeconds > 0, observedBitrate > 0, indicatedBitrate > 0 else { return }
    let ratio = observedBitrate / indicatedBitrate
    let target: Double
    if ratio < 1.2 {
      target = max(requestedBufferSeconds, 30)
    } else if ratio < 2 {
      target = max(requestedBufferSeconds, 15)
    } else if ratio > 3 {
      target = max(3, min(requestedBufferSeconds, 10))
    } else {
      target = requestedBufferSeconds
    }
    let smoothed = min(120, max(1, item.preferredForwardBufferDuration * 0.75 + target * 0.25))
    if abs(smoothed - item.preferredForwardBufferDuration) >= 1 {
      item.preferredForwardBufferDuration = smoothed
      emitState()
    }
  }

  private func contiguousBufferedEnd(at position: Double) -> Double {
    let ranges = (item?.loadedTimeRanges ?? []).map { $0.timeRangeValue }.filter {
      $0.start.seconds.isFinite && $0.duration.seconds.isFinite && $0.duration.seconds >= 0
    }.sorted { $0.start.seconds < $1.start.seconds }
    var end = position
    for range in ranges {
      let start = range.start.seconds
      let rangeEnd = CMTimeRangeGetEnd(range).seconds
      guard rangeEnd.isFinite else { continue }
      if start > end + 0.05 { break }
      if rangeEnd >= position { end = max(end, rangeEnd) }
    }
    return end
  }

  // MARK: Measured metrics

  private func startMetricsTimer() {
    stopMetricsTimer()
    lastSampleAt = ProcessInfo.processInfo.systemUptime
    lastCPUSeconds = Self.processCPUSeconds()
    lastSampleFrames = frames.snapshot()
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
    timer.setEventHandler { [weak self] in self?.emitSample() }
    metricsTimer = timer
    timer.resume()
  }

  private func stopMetricsTimer() {
    metricsTimer?.cancel()
    metricsTimer = nil
  }

  private func emitSample() {
    guard lifecycle != .disposed, lifecycle != .failed else { return }
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - lastSampleAt
    guard elapsed > 0 else { return }
    let measured = frames.snapshot()
    let cpuNow = Self.processCPUSeconds()
    var cpuPercent: Double = -1
    if let current = cpuNow, let previous = lastCPUSeconds, current >= previous {
      cpuPercent = (current - previous) / elapsed * 100
    }
    onEvent?([
      "type": "sample",
      "frames": max(0, measured.rendered - lastSampleFrames.rendered),
      "capturedFrames": max(0, measured.captured - lastSampleFrames.captured),
      "consumedFrames": max(0, measured.consumed - lastSampleFrames.consumed),
      "copyPixelBufferCalls": max(0, measured.copyCalls - lastSampleFrames.copyCalls),
      "dropped": -1,
      "cpuPercent": cpuPercent,
      "cpuScope": "process",
      "gpuPercent": -1.0,
      "elapsedMs": elapsed * 1000,
      "isPlaying": player.timeControlStatus == .playing && player.rate != 0,
    ])
    lastSampleAt = now
    lastCPUSeconds = cpuNow
    lastSampleFrames = measured
  }

  /// RUSAGE_SELF includes CPU time of living/running process threads. The delta
  /// uses the same measured wall window as frame sampling; 100% means one core.
  private static func processCPUSeconds() -> Double? {
    var usage = rusage()
    guard getrusage(RUSAGE_SELF, &usage) == 0 else { return nil }
    return Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
      + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
  }

  private static func fourCCString(_ code: FourCharCode) -> String {
    let bytes: [UInt8] = [
      UInt8((code >> 24) & 0xFF),
      UInt8((code >> 16) & 0xFF),
      UInt8((code >> 8) & 0xFF),
      UInt8(code & 0xFF),
    ]
    return String(bytes: bytes, encoding: .macOSRoman)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? String(format: "0x%08x", code)
  }

  /// Codecs reliably decoded to audible PCM on all macOS audio outputs without HDMI passthrough.
  /// E-AC-3 (ec-3 / DDP5.1 / Atmos), AC-3 (ac-3), DTS, TrueHD, Opus, FLAC in MP4 frequently play
  /// silent on macOS AVPlayer and should fall back to MDK software decoding.
  private static func isReliableNativeAudioSubtype(_ subtype: FourCharCode) -> Bool {
    switch subtype {
    case kAudioFormatMPEG4AAC,
         kAudioFormatMPEG4AAC_HE,
         kAudioFormatMPEG4AAC_HE_V2,
         kAudioFormatMPEG4AAC_LD,
         kAudioFormatMPEG4AAC_ELD,
         kAudioFormatMPEG4AAC_ELD_SBR,
         kAudioFormatMPEG4AAC_ELD_V2,
         kAudioFormatMPEG4AAC_Spatial,
         kAudioFormatLinearPCM,
         kAudioFormatAppleLossless,
         kAudioFormatMPEGLayer3,
         kAudioFormatMPEGLayer2,
         kAudioFormatMPEGLayer1:
      return true
    default:
      return false
    }
  }

  /// Asynchronously loads track and formatDescriptions metadata before entering `.ready`
  /// because network AVURLAssets often have empty synchronous tracks/formatDescriptions at `.readyToPlay`.
  private func verifyAndActivateAudibleTrackAsync(
    for item: AVPlayerItem,
    generation: UInt64,
    completion: @escaping (String?) -> Void
  ) {
    var completed = false
    func finish(_ error: String?) {
      DispatchQueue.main.async {
        guard !completed else { return }
        completed = true
        completion(error)
      }
    }

    let timeout = DispatchWorkItem { [weak self] in
      guard let self = self, self.generation == generation else { return }
      finish(self.evaluateLoadedAudioTracks(for: item))
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: timeout)

    let asset = item.asset
    asset.loadValuesAsynchronously(forKeys: ["tracks", "playable"]) { [weak self] in
      DispatchQueue.main.async {
        guard let self = self, self.generation == generation, self.item === item, !completed else {
          timeout.cancel()
          return
        }
        let audioTracks = asset.tracks(withMediaType: .audio)
        if audioTracks.isEmpty {
          timeout.cancel()
          finish(self.evaluateLoadedAudioTracks(for: item))
          return
        }
        let group = DispatchGroup()
        for track in audioTracks {
          group.enter()
          track.loadValuesAsynchronously(forKeys: ["formatDescriptions", "playable"]) {
            group.leave()
          }
        }
        group.notify(queue: .main) { [weak self] in
          timeout.cancel()
          guard let self = self, self.generation == generation, self.item === item, !completed else { return }
          finish(self.evaluateLoadedAudioTracks(for: item))
        }
      }
    }
  }

  /// Evaluates loaded audio tracks and ensures a macOS-audible track is enabled.
  /// Returns an error message when AVPlayer cannot output sound so PlaybackCoordinator falls back to MDK.
  private func evaluateLoadedAudioTracks(for item: AVPlayerItem) -> String? {
    let urlPathLower = (item.asset as? AVURLAsset)?.url.path.lowercased() ?? ""
    let isHls = urlPathLower.contains(".m3u8")
    let durationSec = item.duration.seconds.isFinite ? item.duration.seconds : 0

    let assetAudioTracks = item.asset.tracks(withMediaType: .audio)
    let itemAudioTracks = item.tracks.filter { $0.assetTrack?.mediaType == .audio }
    var mergedAudioTracks: [AVAssetTrack] = assetAudioTracks
    for itemTrack in itemAudioTracks {
      if let t = itemTrack.assetTrack, !mergedAudioTracks.contains(where: { $0.trackID == t.trackID }) {
        mergedAudioTracks.append(t)
      }
    }

    if mergedAudioTracks.isEmpty {
      let audibleOptionsCount = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible)?.options.count ?? 0
      audioDiagnostics = "tracks=0 audibleOptions=\(audibleOptionsCount) hls=\(isHls)"
      NSLog("[Bova AVPlayer] audio check: %@", audioDiagnostics)
      // For non-HLS long-form media (>30s), 0 parsed audio tracks means AVFoundation failed to
      // demux/recognize the MP4 audio codec (e.g. Opus/DTS/TrueHD/AC-4/non-standard E-AC-3).
      if !isHls && durationSec > 30 && audibleOptionsCount == 0 {
        return "原生硬解未识别到可解码音轨，已自动切换兼容模式（MDK）恢复声音。"
      }
      return nil
    }

    var reliableTrackIDs = Set<CMPersistentTrackID>()
    var sawUnknownFormatPlayableTrack = false
    var detectedCodecs: [String] = []
    var trackSummaries: [String] = []

    for track in mergedAudioTracks {
      let descriptions = track.formatDescriptions as? [CMFormatDescription] ?? []
      if descriptions.isEmpty {
        trackSummaries.append("id=\(track.trackID):empty(playable=\(track.isPlayable))")
        if isHls && track.isPlayable {
          sawUnknownFormatPlayableTrack = true
        }
        continue
      }
      var trackReliable = false
      var codecsForTrack: [String] = []
      for desc in descriptions {
        let subtype = CMFormatDescriptionGetMediaSubType(desc)
        let label = Self.fourCCString(subtype)
        codecsForTrack.append(label)
        if !label.isEmpty && !detectedCodecs.contains(label) {
          detectedCodecs.append(label)
        }
        if track.isPlayable && Self.isReliableNativeAudioSubtype(subtype) {
          trackReliable = true
        }
      }
      trackSummaries.append("id=\(track.trackID):\(codecsForTrack.joined(separator: ","))(playable=\(track.isPlayable))")
      if trackReliable {
        reliableTrackIDs.insert(track.trackID)
      }
    }

    audioDiagnostics = "tracks=\(mergedAudioTracks.count) [\(trackSummaries.joined(separator: "; "))]"
    NSLog("[Bova AVPlayer] audio check: %@", audioDiagnostics)

    if reliableTrackIDs.isEmpty && !sawUnknownFormatPlayableTrack {
      let codecSummary = detectedCodecs.isEmpty ? "未知音频编码" : detectedCodecs.joined(separator: "/")
      return "原生硬解不支持该音轨解码（\(codecSummary)），已自动切换兼容模式恢复声音。"
    }

    // Ensure a reliable audio track is actually enabled and selected so playback is never silent.
    if !reliableTrackIDs.isEmpty {
      let hasEnabledReliable = itemAudioTracks.contains {
        $0.isEnabled && ($0.assetTrack.map { reliableTrackIDs.contains($0.trackID) } ?? false)
      }
      if !hasEnabledReliable {
        for itemTrack in itemAudioTracks {
          if let assetTrack = itemTrack.assetTrack {
            itemTrack.isEnabled = reliableTrackIDs.contains(assetTrack.trackID)
          }
        }
      }
    } else if !itemAudioTracks.isEmpty && !itemAudioTracks.contains(where: { $0.isEnabled }) {
      itemAudioTracks.first?.isEnabled = true
    }

    if let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible),
       item.currentMediaSelection.selectedMediaOption(in: group) == nil {
      item.selectMediaOptionAutomatically(in: group)
    }

    return nil
  }

  private static func mediaURL(_ value: String) -> URL? {
    if value.hasPrefix("/") { return URL(fileURLWithPath: value) }
    guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return nil }
    if scheme == "file" { return url.path.isEmpty ? nil : url }
    guard (scheme == "http" || scheme == "https"), let host = url.host, !host.isEmpty else { return nil }
    return url
  }

  /// AVURLAsset ignores Cookie inside AVURLAssetHTTPHeaderFieldsKey on macOS;
  /// convert Cookie headers into AVURLAssetHTTPCookiesKey so authenticated HLS/MP4 streams work.
  private static func assetOptions(for url: URL, headers: [String: String]) -> [String: Any] {
    guard !headers.isEmpty else { return [:] }
    var filteredHeaders: [String: String] = [:]
    var cookieHeaderValue: String?
    for (key, value) in headers {
      if key.caseInsensitiveCompare("Cookie") == .orderedSame {
        cookieHeaderValue = value
      } else {
        filteredHeaders[key] = value
      }
    }

    var options: [String: Any] = [:]
    if !filteredHeaders.isEmpty {
      options["AVURLAssetHTTPHeaderFieldsKey"] = filteredHeaders
    }

    if let rawCookie = cookieHeaderValue, !rawCookie.isEmpty, let host = url.host, !host.isEmpty {
      let hostParts = host.split(separator: ".")
      let cookieDomain = hostParts.count >= 2
        ? "." + hostParts.suffix(2).joined(separator: ".")
        : host
      var cookies: [HTTPCookie] = []
      for part in rawCookie.split(separator: ";") {
        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let eqIndex = trimmed.firstIndex(of: "=") else { continue }
        let name = String(trimmed[..<eqIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let value = String(trimmed[trimmed.index(after: eqIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { continue }
        if let cookie = HTTPCookie(properties: [
          .domain: cookieDomain,
          .path: "/",
          .name: name,
          .value: value,
        ]) {
          cookies.append(cookie)
        }
      }
      if !cookies.isEmpty {
        options[AVURLAssetHTTPCookiesKey] = cookies
      }
    }

    return options
  }

  private static func dimension(_ value: CGFloat) -> Int {
    return value.isFinite && value > 0 && value < CGFloat(Int.max) ? Int(value.rounded()) : 0
  }

  private static func finiteNonnegative(_ value: Double) -> Double {
    return value.isFinite ? max(0, value) : 0
  }

  private static func error(_ code: String, _ message: String) -> FlutterError {
    return FlutterError(code: code, message: message, details: nil)
  }

  /// NSError.localizedDescription/userInfo/access-log URIs can expose signed
  /// media URLs or request headers. Return only a fixed domain label and code.
  private static func safeError(_ context: String, _ error: Error?) -> String {
    guard let error = error as NSError? else { return context + "。" }
    let domain: String
    switch error.domain {
    case AVFoundationErrorDomain: domain = "AVFoundation"
    case NSURLErrorDomain: domain = "Network"
    case NSOSStatusErrorDomain: domain = "OSStatus"
    case NSCocoaErrorDomain: domain = "File"
    default: domain = "Native"
    }
    return "\(context)（\(domain) \(error.code)）。"
  }
}

/// One instance per Flutter engine. The engine registration owner retains it;
/// the registry is weak to avoid engine -> channels -> texture registry -> engine.
final class AVPlayerChannel: NSObject {
  private let channel: FlutterMethodChannel
  private weak var textureRegistry: FlutterTextureRegistry?
  private var hosts: [Int64: AVPlayerHost] = [:]
  private var textureIds: [Int64: Int64] = [:]
  private var nextId: Int64 = 1
  private var disposed = false

  init(messenger: FlutterBinaryMessenger, textureRegistry: FlutterTextureRegistry) {
    self.channel = FlutterMethodChannel(name: "bova/avplayer", binaryMessenger: messenger)
    self.textureRegistry = textureRegistry
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      if Thread.isMainThread {
        guard let self = self else {
          result(FlutterError(code: "ENGINE_DISPOSED", message: "Flutter engine 已销毁。", details: nil))
          return
        }
        self.handle(call, result: result)
      } else {
        DispatchQueue.main.async { [weak self] in
          guard let self = self else {
            result(FlutterError(code: "ENGINE_DISPOSED", message: "Flutter engine 已销毁。", details: nil))
            return
          }
          self.handle(call, result: result)
        }
      }
    }
  }

  /// The native engine/window owner calls this before the engine is torn down.
  func disposeAll() {
    precondition(Thread.isMainThread)
    guard !disposed else { return }
    disposed = true
    channel.setMethodCallHandler(nil)
    for host in hosts.values { host.teardown() }
    for textureId in textureIds.values { textureRegistry?.unregisterTexture(textureId) }
    hosts.removeAll()
    textureIds.removeAll()
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    precondition(Thread.isMainThread)
    guard !disposed else {
      result(FlutterError(code: "ENGINE_DISPOSED", message: "Flutter engine 已销毁。", details: nil))
      return
    }
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "isAvailable":
      result(["available": true])
      return
    case "debugState":
      result([
        "hostCount": hosts.count,
        "totalHostCount": AVPlayerHost.totalActiveHostCount,
        "frameClockEnvironment": AVPlayerHost.frameClockEnvironment(),
      ])
      return
    case "create":
      guard let registry = textureRegistry, nextId < Int64.max else {
        result(FlutterError(code: "NO_TEXTURE_REGISTRY", message: "原生纹理注册器不可用。", details: nil))
        return
      }
      let host = AVPlayerHost()
      let textureId = registry.register(host)
      guard textureId > 0 else {
        host.teardown()
        result(FlutterError(code: "TEXTURE_REGISTRATION_FAILED", message: "纹理注册失败。", details: nil))
        return
      }
      let playerId = nextId
      nextId += 1
      hosts[playerId] = host
      textureIds[playerId] = textureId
      host.onTextureFrameAvailable = { [weak self, weak host] in
        guard let self = self, let host = host, !self.disposed,
              self.hosts[playerId] === host, self.textureIds[playerId] == textureId else { return }
        self.textureRegistry?.textureFrameAvailable(textureId)
      }
      host.onEvent = { [weak self, weak host] event in
        guard let self = self, let host = host, !self.disposed, self.hosts[playerId] === host else { return }
        var payload = event
        payload["playerId"] = playerId
        self.channel.invokeMethod("onEvent", arguments: payload)
      }
      result(["playerId": playerId, "textureId": textureId])
      return
    default:
      break
    }

    let supported = ["prepare", "play", "pause", "setVolume", "setRate", "seek", "selectAudioTrack", "snapshot", "dispose"]
    guard supported.contains(call.method) else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let playerId = Self.playerID(args["playerId"]) else {
      result(badArguments("缺少有效的 playerId。"))
      return
    }
    if call.method == "dispose" {
      // Repeated disposal is a success; stop/drain before unregistering.
      if let host = hosts.removeValue(forKey: playerId) { host.teardown() }
      if let textureId = textureIds.removeValue(forKey: playerId) {
        textureRegistry?.unregisterTexture(textureId)
      }
      result(nil)
      return
    }
    guard let host = hosts[playerId] else {
      result(FlutterError(code: "PLAYER_NOT_FOUND", message: "播放器不存在或已销毁。", details: nil))
      return
    }
    switch call.method {
    case "prepare":
      guard let url = args["url"] as? String,
            args["headers"] == nil || args["headers"] is NSNull || args["headers"] is [String: String],
            args["preferredBufferSeconds"] == nil || Self.number(args["preferredBufferSeconds"]) != nil else {
        result(badArguments("媒体地址、请求头或缓冲参数无效。"))
        return
      }
      host.prepare(
        urlString: url,
        headers: args["headers"] as? [String: String] ?? [:],
        preferredBufferSeconds: Self.number(args["preferredBufferSeconds"]) ?? 0,
        result: result
      )
    case "play":
      result(host.play())
    case "pause":
      host.pause()
      result(nil)
    case "setVolume":
      guard let volume = Self.number(args["volume"]) else {
        result(badArguments("音量必须为有限数值。"))
        return
      }
      host.setVolume(volume)
      result(nil)
    case "setRate":
      guard let rate = Self.number(args["rate"]), rate >= 0, rate <= Double(Float.greatestFiniteMagnitude) else {
        result(badArguments("播放速率必须为非负有限数值。"))
        return
      }
      host.setRate(rate)
      result(nil)
    case "seek":
      guard let seconds = Self.number(args["seconds"]) else {
        result(badArguments("跳转时间必须为有限秒数。"))
        return
      }
      host.seek(toSeconds: seconds, result: result)
    case "selectAudioTrack":
      guard let index = (args["index"] as? NSNumber)?.intValue, index >= 0 else {
        result(badArguments("音轨索引必须为非负整数。"))
        return
      }
      result(host.selectAudioTrack(index: index))
    case "snapshot":
      result(host.snapshot())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func badArguments(_ message: String) -> FlutterError {
    return FlutterError(code: "BAD_ARGS", message: message, details: nil)
  }

  private static func number(_ value: Any?) -> Double? {
    guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
          number.doubleValue.isFinite else { return nil }
    return number.doubleValue
  }

  private static func playerID(_ value: Any?) -> Int64? {
    guard let value = value as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
    let id = value.int64Value
    return id > 0 && value == NSNumber(value: id) ? id : nil
  }
}
