import Cocoa
import FlutterMacOS
import ObjectiveC
import SystemConfiguration

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}

/// Retains all custom channels once per engine, including desktop_multi_window
/// engines. The owner is attached to the engine, not a temporary local variable.
/// It holds neither the controller nor the texture registry strongly.
final class BovaNativeEngineChannels: NSObject {
  private static var associationKey: UInt8 = 0
  private weak var controller: FlutterViewController?
  private weak var window: NSWindow?
  private let avPlayerChannel: AVPlayerChannel
  private let trafficLightsChannel: FlutterMethodChannel
  private let networkSpeedChannel: FlutterMethodChannel
  private let weboxJsChannel: FlutterMethodChannel
  private let weboxJsRuntime = WeBoxJsRuntime()
  private var notificationTokens: [NSObjectProtocol] = []
  private var disposed = false
  private var lastBytesIn: UInt64?
  private var lastCheckTime = ProcessInfo.processInfo.systemUptime

  static func register(with controller: FlutterViewController) {
    precondition(Thread.isMainThread)
    guard objc_getAssociatedObject(controller.engine, &associationKey) == nil else { return }
    let registrar = controller.registrar(forPlugin: "BovaNativeEngineChannels")
    let owner = BovaNativeEngineChannels(controller: controller, registrar: registrar)
    objc_setAssociatedObject(controller.engine, &associationKey, owner, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
  }

  private init(controller: FlutterViewController, registrar: FlutterPluginRegistrar) {
    self.controller = controller
    self.window = controller.view.window
    // A FlutterViewController is not a FlutterTextureRegistry. Obtain the real
    // registry for this specific engine from its FlutterPluginRegistrar.
    avPlayerChannel = AVPlayerChannel(messenger: registrar.messenger, textureRegistry: registrar.textures)
    trafficLightsChannel = FlutterMethodChannel(
      name: "com.bovaplayer/traffic_lights", binaryMessenger: registrar.messenger
    )
    networkSpeedChannel = FlutterMethodChannel(
      name: "com.bovaplayer/network_speed", binaryMessenger: registrar.messenger
    )
    weboxJsChannel = FlutterMethodChannel(
      name: "com.bovaplayer/webox_js", binaryMessenger: registrar.messenger
    )
    super.init()
    self.lastBytesIn = Self.readTotalBytesIn()
    self.lastCheckTime = ProcessInfo.processInfo.systemUptime
    DispatchQueue.main.async { [weak self] in
      self?.window = self?.controller?.view.window
    }

    trafficLightsChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, !self.disposed, let window = self.controller?.view.window ?? self.window else {
        result(FlutterError(code: "NO_WINDOW", message: "Flutter window not found", details: nil))
        return
      }
      switch call.method {
      case "hide", "show":
        let hidden = call.method == "hide"
        window.standardWindowButton(.closeButton)?.isHidden = hidden
        window.standardWindowButton(.miniaturizeButton)?.isHidden = hidden
        window.standardWindowButton(.zoomButton)?.isHidden = hidden
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    networkSpeedChannel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "getNetworkSpeed":
        result(self?.getNetworkSpeed() ?? 0.0)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    weboxJsChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self, !self.disposed else {
        result(FlutterError(code: "DISPOSED", message: "Channel disposed", details: nil))
        return
      }
      self.weboxJsRuntime.handleCall(call, result: result)
    }

    // desktop_multi_window attaches the view to its window after its creation
    // callback. Resolve the window at notification time rather than registering
    // against controller.view.window while it is still nil.
    notificationTokens.append(NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification, object: nil, queue: .main
    ) { [weak self] notification in
      guard let self = self, let window = notification.object as? NSWindow,
            (self.controller?.view.window ?? self.window) === window else { return }
      self.disposeChannels()
    })
    notificationTokens.append(NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { [weak self] _ in self?.disposeChannels() })
  }

  deinit {
    for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
    // Closing a window normally cleans up before engine destruction. Also
    // handle an engine/controller released without the window-close path.
    let av = avPlayerChannel
    let lights = trafficLightsChannel
    let network = networkSpeedChannel
    let webox = weboxJsChannel
    let cleanup = {
      av.disposeAll()
      lights.setMethodCallHandler(nil)
      network.setMethodCallHandler(nil)
      webox.setMethodCallHandler(nil)
    }
    if Thread.isMainThread { cleanup() } else { DispatchQueue.main.async(execute: cleanup) }
  }

  private func disposeChannels() {
    precondition(Thread.isMainThread)
    guard !disposed else { return }
    disposed = true
    avPlayerChannel.disposeAll()
    trafficLightsChannel.setMethodCallHandler(nil)
    networkSpeedChannel.setMethodCallHandler(nil)
    weboxJsChannel.setMethodCallHandler(nil)
    for token in notificationTokens { NotificationCenter.default.removeObserver(token) }
    notificationTokens.removeAll()
  }

  private static func readTotalBytesIn() -> UInt64? {
    var interfaces: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&interfaces) == 0 else { return nil }
    defer { freeifaddrs(interfaces) }

    var totalBytesIn: UInt64 = 0
    var cursor = interfaces
    while let current = cursor {
      let interface = current.pointee
      cursor = interface.ifa_next
      let name = String(cString: interface.ifa_name)
      guard name.hasPrefix("en") || name.hasPrefix("pdp_ip"),
            (interface.ifa_flags & UInt32(IFF_UP)) != 0,
            let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
            let data = interface.ifa_data else { continue }
      let link = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_dl.self).pointee
      guard link.sdl_type == IFT_ETHER || link.sdl_type == IFT_CELLULAR else { continue }
      let stats = data.assumingMemoryBound(to: if_data.self).pointee
      totalBytesIn &+= UInt64(stats.ifi_ibytes)
    }
    return totalBytesIn
  }

  /// Machine-wide received bytes on active Ethernet/Wi-Fi/cellular interfaces,
  /// preserving the existing network-speed channel contract (bytes per second).
  private func getNetworkSpeed() -> Double {
    let now = ProcessInfo.processInfo.systemUptime
    let elapsed = now - lastCheckTime
    guard elapsed > 0.05, let totalBytesIn = Self.readTotalBytesIn() else { return 0 }
    let speed: Double
    if let previous = lastBytesIn, totalBytesIn >= previous {
      speed = Double(totalBytesIn - previous) / elapsed
    } else {
      speed = 0
    }
    lastBytesIn = totalBytesIn
    lastCheckTime = now
    return speed
  }
}
