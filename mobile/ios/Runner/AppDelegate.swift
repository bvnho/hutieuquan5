import Flutter
import UIKit
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var ring: AVAudioPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HutieuDiscussRingtone") else { return }
    let asset = registrar.lookupKey(forAsset: "assets/discuss_ring.wav")
    FlutterMethodChannel(name: "hutieu/discuss_ringtone", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "start":
          self?.ring?.stop()
          do {
            guard let url = Bundle.main.url(forResource: asset, withExtension: nil) else {
              result(FlutterError(code: "ringtone", message: "Missing ringtone asset", details: nil))
              return
            }
            let player = try AVAudioPlayer(contentsOf: url)
            player.numberOfLoops = -1
            self?.ring = player
            player.play()
            result(nil)
          } catch {
            result(FlutterError(code: "ringtone", message: error.localizedDescription, details: nil))
          }
        case "stop":
          self?.ring?.stop()
          self?.ring = nil
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }
}
