import AVFoundation
import Cocoa
import CoreVideo
import FlutterMacOS
import XCTest
@testable import BovaPlayer

@MainActor
final class RunnerTests: XCTestCase {
  func testActiveHostCountBalancesIdempotentTeardownAndDeinit() {
    let baseline = AVPlayerHost.totalActiveHostCount
    var host: AVPlayerHost? = AVPlayerHost()
    XCTAssertEqual(AVPlayerHost.totalActiveHostCount, baseline + 1)
    host?.teardown()
    XCTAssertEqual(AVPlayerHost.totalActiveHostCount, baseline)
    host?.teardown()
    XCTAssertEqual(AVPlayerHost.totalActiveHostCount, baseline)
    host = nil
    XCTAssertEqual(AVPlayerHost.totalActiveHostCount, baseline)
    do {
      let releasedWithoutExplicitTeardown = AVPlayerHost()
      withExtendedLifetime(releasedWithoutExplicitTeardown) {
        XCTAssertEqual(AVPlayerHost.totalActiveHostCount, baseline + 1)
      }
    }
    XCTAssertEqual(AVPlayerHost.totalActiveHostCount, baseline)
  }

  func testPrepareRejectsMalformedURL() {
    let host = AVPlayerHost()
    defer { host.teardown() }
    var callbacks = 0
    host.prepare(urlString: "not a media URL", headers: [:], preferredBufferSeconds: 0) { reply in
      callbacks += 1
      XCTAssertEqual((reply as? FlutterError)?.code, "BAD_ARGS")
    }
    XCTAssertEqual(callbacks, 1)
    XCTAssertEqual(host.snapshot()["state"] as? String, "idle")
    XCTAssertNil(host.copyPixelBuffer())
  }

  func testMissingLocalMediaFailsWithoutExposingItsURL() async {
    let host = AVPlayerHost()
    defer { host.teardown() }
    let finished = expectation(description: "A real missing asset fails asynchronously")
    let marker = "private-media-\(UUID().uuidString)"
    let missingURL = FileManager.default.temporaryDirectory.appendingPathComponent(marker + ".mov")
    XCTAssertFalse(FileManager.default.fileExists(atPath: missingURL.path))
    var callbacks = 0
    host.prepare(urlString: missingURL.absoluteString, headers: [:], preferredBufferSeconds: 0) { reply in
      callbacks += 1
      guard let error = reply as? FlutterError else {
        XCTFail("A missing local asset must not return ready success")
        finished.fulfill()
        return
      }
      XCTAssertTrue(["PREPARE_FAILED", "PLAYER_FAILED"].contains(error.code))
      XCTAssertFalse(error.message?.contains(marker) ?? false)
      XCTAssertFalse(error.message?.contains("file:") ?? false)
      finished.fulfill()
    }
    XCTAssertEqual(callbacks, 0, "The real missing asset must fail asynchronously")
    // Suspend the test instead of re-entering the main run loop via wait(for:).
    // The normal Flutter host keeps rendering; do not hide an engine crash.
    await fulfillment(of: [finished], timeout: 10)
    XCTAssertEqual(callbacks, 1)
    XCTAssertEqual(host.snapshot()["state"] as? String, "failed")
    XCTAssertNil(host.copyPixelBuffer())
  }

  func testDisposeDuringPrepareCompletesOnceAndIsIdempotent() {
    let host = AVPlayerHost()
    var callbacks = 0
    let missingURL = FileManager.default.temporaryDirectory
      .appendingPathComponent("BovaPlayerMissing-\(UUID().uuidString).mov")
    host.prepare(urlString: missingURL.absoluteString, headers: [:], preferredBufferSeconds: 0) { reply in
      callbacks += 1
      XCTAssertEqual((reply as? FlutterError)?.code, "DISPOSED")
    }
    host.teardown()
    host.teardown()
    XCTAssertEqual(callbacks, 1)
    XCTAssertEqual(host.snapshot()["state"] as? String, "disposed")
    XCTAssertEqual(host.snapshot()["hasFrame"] as? Bool, false)
    XCTAssertNil(host.copyPixelBuffer())
  }

  /// This is a native texture-contract test using a real encoded local asset.
  /// It manually calls FlutterTexture.copyPixelBuffer; only an engine-driven
  /// integration test can prove that a Flutter Texture widget consumes frames.
  func testRealAssetReadinessPausedCopiesAndSeekCompletion() async throws {
    let movie = try await makeMovie()
    let host = AVPlayerHost()
    defer { host.teardown() }
    let ready = expectation(description: "AVPlayerItem reaches readyToPlay")
    var preparationError: FlutterError?
    host.prepare(urlString: movie.absoluteString, headers: [:], preferredBufferSeconds: 0) { reply in
      preparationError = reply as? FlutterError
      let outcome = reply as? [String: Any]
      XCTAssertEqual(outcome?["ok"] as? Bool, true)
      XCTAssertEqual(outcome?["status"] as? String, "readyToPlay")
      XCTAssertGreaterThan(outcome?["duration"] as? Double ?? 0, 2)
      ready.fulfill()
    }
    await fulfillment(of: [ready], timeout: 10)
    guard preparationError == nil else {
      XCTFail("The generated local asset must prepare successfully: \(preparationError?.message ?? "unknown native failure")")
      return
    }
    let clock = try XCTUnwrap(host.snapshot()["frameClock"] as? [String: Any])
    XCTAssertEqual(clock["backend"] as? String, "CVDisplayLink")
    XCTAssertEqual(clock["phase"] as? String, "running")
    XCTAssertEqual(clock["createdLink"] as? Bool, true)
    XCTAssertEqual(clock["createCVReturn"] as? Int, Int(kCVReturnSuccess))
    XCTAssertEqual(clock["setOutputHandlerCVReturn"] as? Int, Int(kCVReturnSuccess))
    XCTAssertEqual(clock["startCVReturn"] as? Int, Int(kCVReturnSuccess))
    XCTAssertEqual(clock["isRunning"] as? Bool, true)
    XCTAssertNil(clock["failureStage"])
    let environment = try XCTUnwrap(clock["environmentAtStart"] as? [String: Any])
    XCTAssertNotNil(environment["activeDisplayQueryCGError"] as? Int)
    XCTAssertNotNil(environment["activeDisplayCount"] as? Int)
    XCTAssertNotNil(environment["onlineDisplayCount"] as? Int)

    host.setRate(1.5)
    XCTAssertEqual(host.snapshot()["rate"] as? Double, 0)
    XCTAssertEqual(host.snapshot()["requestedRate"] as? Double, 1.5)
    XCTAssertEqual(host.snapshot()["isPlaying"] as? Bool, false)

    let copies = expectation(description: "A paused frame remains available for repeated copies")
    let startup = expectation(description: "Startup follows first successful copy, not capture")
    var scheduledCopy = false
    host.onEvent = { event in
      if event["type"] as? String == "startup" {
        XCTAssertGreaterThanOrEqual(event["ms"] as? Double ?? -1, 0)
        startup.fulfill()
      }
    }
    host.onTextureFrameAvailable = { [weak host] in
      guard let host = host, !scheduledCopy else { return }
      scheduledCopy = true
      host.pause()
      // Give already queued decoder work time to settle at the paused timestamp.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak host] in
        guard let host = host else {
          XCTFail("Native host was unexpectedly released")
          copies.fulfill()
          return
        }
        let before = host.snapshot()
        XCTAssertGreaterThan(before["capturedFramesTotal"] as? Int64 ?? 0, 0)
        XCTAssertEqual(before["renderedFramesTotal"] as? Int64, 0)
        XCTAssertEqual(before["firstConsumedFrameMs"] as? Double, -1)
        guard let first = host.copyPixelBuffer()?.takeRetainedValue(),
              let second = host.copyPixelBuffer()?.takeRetainedValue() else {
          XCTFail("Both copies of a paused texture must return a retained buffer")
          copies.fulfill()
          return
        }
        XCTAssertEqual(Unmanaged.passUnretained(first).toOpaque(), Unmanaged.passUnretained(second).toOpaque())
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(first), kCVPixelFormatType_32BGRA)
        XCTAssertNotNil(CVPixelBufferGetIOSurface(first))
        let after = host.snapshot()
        XCTAssertEqual(after["width"] as? Int, 64)
        XCTAssertEqual(after["height"] as? Int, 64)
        XCTAssertEqual(after["renderedFramesTotal"] as? Int64, 1)
        XCTAssertEqual(after["consumedFramesTotal"] as? Int64, 2)
        XCTAssertEqual(after["copyPixelBufferCallsTotal"] as? Int64, 2)
        XCTAssertGreaterThanOrEqual(after["firstConsumedFrameMs"] as? Double ?? -1, 0)
        XCTAssertEqual(after["dropped"] as? Int, -1)
        XCTAssertEqual(after["gpuPercent"] as? Double, -1)
        copies.fulfill()
      }
    }
    XCTAssertNil(host.play())
    await fulfillment(of: [copies, startup], timeout: 10)

    let seek = expectation(description: "The real AVPlayer seek completion is awaited")
    host.seek(toSeconds: 1.25) { reply in
      XCTAssertNil(reply)
      XCTAssertEqual(host.snapshot()["position"] as? Double ?? -1, 1.25, accuracy: 0.06)
      seek.fulfill()
    }
    await fulfillment(of: [seek], timeout: 10)
    host.teardown()
    host.teardown()
    XCTAssertNil(host.copyPixelBuffer())
    XCTAssertEqual(host.snapshot()["hasFrame"] as? Bool, false)
    let stoppedClock = try XCTUnwrap(host.snapshot()["frameClock"] as? [String: Any])
    XCTAssertEqual(stoppedClock["phase"] as? String, "stopped")
    XCTAssertEqual(stoppedClock["isRunning"] as? Bool, false)
    if let stopStatus = stoppedClock["stopCVReturn"] as? Int {
      XCTAssertEqual(stopStatus, Int(kCVReturnSuccess))
    }
  }

  /// Generates a small H.264 MOV with AVAssetWriter, avoiding network media,
  /// user fixtures, artificial host failure switches, and third-party encoders.
  private func makeMovie() async throws -> URL {
    let temporaryRoot = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath()
    let directory = temporaryRoot.appendingPathComponent("BovaPlayerNativeTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    addTeardownBlock {
      let resolved = directory.standardizedFileURL.resolvingSymlinksInPath()
      guard resolved.deletingLastPathComponent() == temporaryRoot,
            resolved.lastPathComponent.hasPrefix("BovaPlayerNativeTests-") else {
        XCTFail("Refusing to remove a path outside the test's own temporary directory")
        return
      }
      try FileManager.default.removeItem(at: resolved)
    }
    let url = directory.appendingPathComponent("frames.mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: 64,
      AVVideoHeightKey: 64,
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: 64,
      kCVPixelBufferHeightKey as String: 64,
      kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
    ])
    XCTAssertTrue(writer.canAdd(input))
    writer.add(input)
    XCTAssertTrue(writer.startWriting())
    writer.startSession(atSourceTime: .zero)
    let finished = expectation(description: "Encode the native test fixture")
    let queue = DispatchQueue(label: "bova.native-tests.asset-writer")
    var frameIndex: Int64 = 0
    var ended = false
    input.requestMediaDataWhenReady(on: queue) { [weak writer, weak input, weak adaptor] in
      guard !ended else { return }
      guard let writer = writer, let input = input, let adaptor = adaptor else {
        ended = true
        XCTFail("Native fixture writer was released before completion")
        finished.fulfill()
        return
      }
      while input.isReadyForMoreMediaData && frameIndex < 90 {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_32BGRA, [
          kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ] as CFDictionary, &pixelBuffer)
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else {
          ended = true
          writer.cancelWriting()
          XCTFail("Cannot allocate the native fixture pixel buffer")
          finished.fulfill()
          return
        }
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
          memset(base, Int32(50 + frameIndex % 150), CVPixelBufferGetBytesPerRow(buffer) * 64)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: frameIndex, timescale: 30)) else {
          ended = true
          writer.cancelWriting()
          XCTFail("Cannot append a native fixture video frame")
          finished.fulfill()
          return
        }
        frameIndex += 1
      }
      if frameIndex == 90 {
        ended = true
        input.markAsFinished()
        writer.finishWriting { finished.fulfill() }
      }
    }
    await fulfillment(of: [finished], timeout: 15)
    // The writer callback captures weakly; retain all three across suspension.
    withExtendedLifetime((writer, input, adaptor)) {
      XCTAssertEqual(writer.status, .completed)
    }
    return url
  }
}
