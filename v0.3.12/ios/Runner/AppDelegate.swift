import Flutter
import UIKit

/// One Flutter engine hosts the existing offline app. All local channels use
/// the same protected sandbox; platform bridges own their specialist handlers.
@main
@objc class AppDelegate: FlutterAppDelegate {
  private var mediaBridge: CampusMediaBridge?
  private var storageBridge: CampusStorageBridge?
  private var localChannel: FlutterMethodChannel?
  private var unavailableChannels: [FlutterMethodChannel] = []

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Main.storyboard instantiates the pinned FlutterViewController and
    // FlutterTextureRegistry. Register before returning to the run loop:
    // startup Dart reads must see the same persistent host on the first frame.
    if let controller = window?.rootViewController as? FlutterViewController {
      installBridges(controller)
    }
    let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    // On a host that finishes wiring Main.storyboard during the superclass
    // callback, make exactly one second synchronous attempt before launch
    // returns. Do not create a second Flutter engine or an unbound router.
    if localChannel == nil && unavailableChannels.isEmpty {
      guard let controller = window?.rootViewController as? FlutterViewController else {
        NSLog("RDFZ: the required Flutter root controller is unavailable")
        return false
      }
      installBridges(controller)
    }
    return launched
  }

  private func installBridges(_ controller: FlutterViewController) {
    guard localChannel == nil && unavailableChannels.isEmpty else { return }
    controller.view.backgroundColor = .black
    let messenger = controller.binaryMessenger
    do {
      let base = try FileManager.default.url(for: .applicationSupportDirectory,
        in: .userDomainMask, appropriateFor: nil, create: true)
      let root = try CampusLocalRoot.prepare(in: base)
      let storage = CampusStorageBridge(messenger: messenger, root: root)
      let media = CampusMediaBridge(messenger: messenger, textures: controller,
        presenter: controller, root: root)
      storageBridge = storage
      mediaBridge = media
      let channel = FlutterMethodChannel(name: "campus.local", binaryMessenger: messenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(FlutterError(code: "storage_unavailable", message: "本机存储不可用", details: nil))
          return
        }
        if self.storageBridge?.handleLocal(call, result: result) == true { return }
        if self.mediaBridge?.handleLocal(call, result: result) == true { return }
        result(FlutterMethodNotImplemented)
      }
      localChannel = channel
    } catch {
      // Never pretend persistence succeeded or fall back to an unprotected
      // directory if creation/protection fails. Every actual call gets an error.
      for name in ["campus.local", "campus.direct_messages", "campus.usage.health",
                   "campus.video.local", "campus.media.playback"] {
        let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
        channel.setMethodCallHandler { _, result in
          result(FlutterError(code: "storage_unavailable", message: "本机存储不可用", details: nil))
        }
        unavailableChannels.append(channel)
      }
    }
  }

  // CampusMediaBridge owns the single UIKit termination observer and the
  // player owns background/audio observers. FlutterAppDelegate keeps its
  // original lifecycle implementation; no duplicate delegate override.
}
