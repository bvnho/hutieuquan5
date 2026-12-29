import AVFoundation
import CallKit
import Flutter
import PushKit
import UIKit
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var ring: AVAudioPlayer?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    PushCenter.shared.launch()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ application: UIApplication,
    didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
  ) {
    PushCenter.shared.gotAlertToken(deviceToken)
    super.application(application, didRegisterForRemoteNotificationsWithDeviceToken: deviceToken)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HutieuDiscussRingtone") else { return }
    PushCenter.shared.attach(registrar.messenger())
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

/// Thông báo tin nhắn (APNs) và cuộc gọi (PushKit + CallKit). Chạy được cả khi app đã tắt,
/// nên không chờ Flutter: việc người dùng bấm được giữ lại tới khi app mở xong.
final class PushCenter: NSObject, UNUserNotificationCenterDelegate, PKPushRegistryDelegate, CXProviderDelegate {
  static let shared = PushCenter()

  private struct Ringing {
    let id: UUID
    let channel: Int
    let title: String
    let token: String
    var answered = false
    var handed = false  // Flutter đã nhận việc nghe máy
  }

  private let store = UserDefaults.standard
  private var channel: FlutterMethodChannel?
  private var listening = false
  private var pending: [String: Any]?
  private var registry: PKPushRegistry?
  private var alertToken: String?
  private var voipToken: String?
  private var waiting: FlutterResult?
  private var current: Ringing?
  private var poll: Timer?

  private lazy var provider: CXProvider = {
    let config = CXProviderConfiguration()
    config.supportsVideo = false
    config.maximumCallGroups = 1
    config.maximumCallsPerCallGroup = 1
    config.supportedHandleTypes = [.generic]
    config.includesCallsInRecents = false
    let provider = CXProvider(configuration: config)
    provider.setDelegate(self, queue: nil)
    return provider
  }()

  func launch() {
    UNUserNotificationCenter.current().delegate = self
    if store.bool(forKey: "push_on") { startVoip() }
  }

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "hutieu/push", binaryMessenger: messenger)
    self.channel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        self.start(call.arguments as? [String: Any] ?? [:], result)
      case "listen":
        self.listening = true
        if let event = self.pending {
          self.pending = nil
          self.emit(event)
        } else if let ringing = self.current, !ringing.answered {
          self.emit(["action": "system_ring", "channel": ringing.channel])
        }
        result(nil)
      case "pause":
        self.listening = false
        result(nil)
      case "stop":
        self.stop()
        result(nil)
      case "clear":
        self.clear(call.arguments as? Int ?? 0)
        result(nil)
      case "callEnded":
        if let ringing = self.current, ringing.channel == call.arguments as? Int {
          self.end(ringing, .remoteEnded)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func emit(_ event: [String: Any]) {
    guard listening, let channel = channel else {
      pending = event  // chỉ việc bấm gần nhất còn ý nghĩa
      return
    }
    if event["action"] as? String == "answer" {
      current?.handed = true
      stopPolling()  // từ đây Flutter theo dõi cuộc gọi
    }
    channel.invokeMethod("event", arguments: event)
  }

  // MARK: bật, tắt

  private func start(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard args["ios"] as? Bool == true else {
      result(nil)
      return
    }
    store.set(args["server"] as? String, forKey: "push_server")
    store.set(args["db"] as? String, forKey: "push_db")
    store.set(true, forKey: "push_on")
    waiting?(nil)
    waiting = result
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
      DispatchQueue.main.async {
        self.startVoip()
        UIApplication.shared.registerForRemoteNotifications()
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.finishStart(force: true) }
        self.finishStart(force: false)
      }
    }
  }

  private func finishStart(force: Bool) {
    guard let done = waiting else { return }
    if let alert = alertToken, voipToken != nil || force {
      waiting = nil
      done(["platform": "ios", "token": alert, "voip_token": voipToken ?? "", "sandbox": Self.sandbox] as [String: Any])
    } else if force {
      waiting = nil
      done(nil)  // máy ảo hoặc bản ký thiếu quyền thông báo
    }
  }

  /// Bản cài từ Xcode dùng máy chủ thử của Apple; TestFlight và App Store dùng máy chủ thật (không kèm file này).
  private static let sandbox: Bool = {
    guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
      let data = try? Data(contentsOf: url),
      let text = String(data: data, encoding: .isoLatin1),
      let key = text.range(of: "<key>aps-environment</key>")
    else { return false }
    return text[key.upperBound...].prefix(60).contains("development")
  }()

  func gotAlertToken(_ data: Data) {
    alertToken = Self.hex(data)
    finishStart(force: false)
  }

  private static func hex(_ data: Data) -> String {
    data.map { String(format: "%02x", $0) }.joined()
  }

  private func startVoip() {
    if registry == nil {
      let registry = PKPushRegistry(queue: .main)
      registry.delegate = self
      registry.desiredPushTypes = [.voIP]
      self.registry = registry
    }
    if let token = registry?.pushToken(for: .voIP) { voipToken = Self.hex(token) }
  }

  private func stop() {
    for key in ["push_on", "push_server", "push_db"] { store.removeObject(forKey: key) }
    registry?.desiredPushTypes = []
    registry = nil
    voipToken = nil
    pending = nil
    UIApplication.shared.unregisterForRemoteNotifications()
    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
  }

  private func clear(_ id: Int) {
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { list in
      let ids = list.filter { $0.request.content.threadIdentifier == String(id) }.map { $0.request.identifier }
      center.removeDeliveredNotifications(withIdentifiers: ids)
    }
  }

  // MARK: tin nhắn

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let info = notification.request.content.userInfo
    if listening, info["type"] as? String == "message" {
      emit(event("message", info))
      completionHandler([])
    } else {
      completionHandler([.banner, .list, .sound])
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    emit(event("open", response.notification.request.content.userInfo))
    completionHandler()
  }

  private func event(_ action: String, _ info: [AnyHashable: Any]) -> [String: Any] {
    [
      "action": action, "channel": Self.channelId(info),
      "title": info["title"] as? String ?? "", "body": info["body"] as? String ?? "",
    ]
  }

  private static func channelId(_ info: [AnyHashable: Any]) -> Int {
    Int(info["channel"] as? String ?? "") ?? 0
  }

  // MARK: cuộc gọi

  func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
    voipToken = Self.hex(pushCredentials.token)
    finishStart(force: false)
  }

  /// iOS tắt app nếu nhận thông báo cuộc gọi mà không hiện cuộc gọi, nên luôn báo CallKit trước rồi mới xét tiếp.
  func pushRegistry(
    _ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType, completion: @escaping () -> Void
  ) {
    let info = payload.dictionaryPayload
    let title = info["title"] as? String ?? "Thảo luận"
    let ringing = Ringing(
      id: UUID(), channel: Self.channelId(info), title: title, token: info["token"] as? String ?? "")
    let update = CXCallUpdate()
    update.remoteHandle = CXHandle(type: .generic, value: title)
    update.localizedCallerName = title
    update.hasVideo = false
    update.supportsHolding = false
    update.supportsGrouping = false
    update.supportsUngrouping = false
    update.supportsDTMF = false
    let busy = current != nil || !store.bool(forKey: "push_on")
    if !busy { current = ringing }
    provider.reportNewIncomingCall(with: ringing.id, update: update) { error in
      DispatchQueue.main.async {
        if busy {
          self.provider.reportCall(with: ringing.id, endedAt: nil, reason: .unanswered)
        } else if error != nil {
          self.current = nil  // đang bật Không làm phiền
        } else {
          if self.listening { self.emit(["action": "system_ring", "channel": ringing.channel]) }
          self.startPolling(ringing)
        }
        completion()
      }
    }
  }

  /// Người gọi cúp máy hoặc bạn nghe ở máy khác thì tắt chuông.
  private func startPolling(_ ringing: Ringing) {
    poll?.invalidate()
    let started = Date()
    poll = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
      guard let self = self, let now = self.current, now.id == ringing.id else { return }
      if Date().timeIntervalSince(started) > 60 {
        self.end(now, .unanswered)
        return
      }
      self.ask("status", ringing.token) { still in
        guard let now = self.current, now.id == ringing.id, !now.handed, still == false else { return }
        self.end(now, .remoteEnded)
      }
    }
  }

  private func stopPolling() {
    poll?.invalidate()
    poll = nil
  }

  private func end(_ ringing: Ringing, _ reason: CXCallEndedReason) {
    provider.reportCall(with: ringing.id, endedAt: nil, reason: reason)
    forget(ringing)
  }

  private func forget(_ ringing: Ringing) {
    guard current?.id == ringing.id else { return }
    current = nil
    stopPolling()
    if pending?["action"] as? String == "answer" { pending = nil }
    if listening { emit(["action": "system_done", "channel": ringing.channel]) }
  }

  private func ask(_ what: String, _ token: String, _ done: @escaping (Bool?) -> Void) {
    guard let server = store.string(forKey: "push_server"), let base = URL(string: server),
      let url = URL(string: "/hutieu_mobile/call/\(what)", relativeTo: base)
    else { return }
    var request = URLRequest(url: url, timeoutInterval: 6)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(store.string(forKey: "push_db"), forHTTPHeaderField: "X-Odoo-Database")
    request.httpBody = try? JSONSerialization.data(
      withJSONObject: ["jsonrpc": "2.0", "params": ["token": token]] as [String: Any])
    URLSession.shared.dataTask(with: request) { data, _, _ in
      let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
      let ringing = (json?["result"] as? [String: Any])?["ringing"] as? Bool
      DispatchQueue.main.async { done(ringing) }
    }.resume()
  }

  func providerDidReset(_ provider: CXProvider) {
    if let ringing = current { forget(ringing) }
  }

  func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    guard let ringing = current, ringing.id == action.callUUID else {
      action.fail()
      return
    }
    current?.answered = true
    let audio = AVAudioSession.sharedInstance()
    try? audio.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
    action.fulfill()
    // Chờ iOS giao loa và micrô (didActivate) rồi mới vào cuộc gọi, vào sớm hơn sẽ không có tiếng.
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.handOver(ringing.id) }
  }

  func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    if let ringing = current { handOver(ringing.id) }
  }

  private func handOver(_ id: UUID) {
    guard let ringing = current, ringing.id == id, ringing.answered, !ringing.handed,
      pending?["action"] as? String != "answer"
    else { return }
    emit(["action": "answer", "channel": ringing.channel, "title": ringing.title])
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    if let ringing = current, ringing.id == action.callUUID {
      if ringing.handed {
        emit(["action": "hangup", "channel": ringing.channel])
      } else {
        ask("decline", ringing.token) { _ in }
      }
      forget(ringing)
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    if let ringing = current, ringing.handed {
      emit(["action": "mute", "channel": ringing.channel, "muted": action.isMuted])
    }
    action.fulfill()
  }
}
