import Flutter
import UIKit
import UserNotifications

/// Shows the messages that wait in a chat. Dart gives each chat a tag and decides what it says.
final class ChatNotifications: NSObject, UNUserNotificationCenterDelegate {
  static let shared = ChatNotifications()
  private static let answer = "answer"
  private static let markRead = "markRead"
  private static let encrypted = "encrypted"
  private let center = UNUserNotificationCenter.current()
  private let pressed = LinkStream()
  private var runs: BackgroundRuns?

  func register(with messenger: FlutterBinaryMessenger) {
    runs = BackgroundRuns(messenger: messenger)
    FlutterEventChannel(name: "world.obby.mobile/pressed_chats", binaryMessenger: messenger)
      .setStreamHandler(pressed)
    FlutterMethodChannel(
      name: "world.obby.mobile/notifications", binaryMessenger: messenger
    ).setMethodCallHandler { [center] call, result in
      switch (call.method, call.arguments) {
      case ("show", let arguments as [String: Any]):
        self.show(arguments)
        result(nil)
      case ("remove", let tag as String):
        center.removeDeliveredNotifications(withIdentifiers: [tag])
        result(nil)
      case ("shown", _):
        self.withShown { result($0) }
      case ("allow", _):
        center.requestAuthorization(options: [.alert, .sound]) { isAllowed, _ in
          DispatchQueue.main.async { result(isAllowed) }
        }
      case ("openSettings", _):
        AppDelegate.openSettings()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func withShown(_ act: @escaping ([String]) -> Void) {
    center.getDeliveredNotifications { shown in
      let tags = shown.map(\.request.identifier)
      DispatchQueue.main.async { act(tags) }
    }
  }

  private func show(_ call: [String: Any]) {
    guard let tag = call["tag"] as? String, let isNews = call["isNews"] as? Bool,
      let network = call["network"] as? String,
      let messages = call["messages"] as? [[String: Any]]
    else { return }
    let channel = call["channel"] as? String
    let lines = messages.map { message in
      let text = message["text"] as? String ?? ""
      return channel == nil ? text : "\(message["sender"] as? String ?? ""): \(text)"
    }
    let content = UNMutableNotificationContent()
    content.title = channel ?? messages.last?["sender"] as? String ?? network
    content.subtitle = network
    content.body = (lines + [call["note"] as? String].compactMap(\.self))
      .joined(separator: "\n")
    content.threadIdentifier = tag
    content.categoryIdentifier = call["isEncrypted"] as? Bool == true ? Self.encrypted : "open"
    content.sound = isNews ? .default : nil
    content.interruptionLevel = isNews ? .active : .passive
    offerActions(call)
    let request = UNNotificationRequest(identifier: tag, content: content, trigger: nil)
    if isNews { return center.add(request) }
    withShown { if $0.contains(tag) { self.center.add(request) } }
  }

  private func offerActions(_ call: [String: Any]) {
    let answer = UNTextInputNotificationAction(
      identifier: Self.answer, title: call["answer"] as? String ?? "",
      options: .authenticationRequired,
      textInputButtonTitle: call["answer"] as? String ?? "", textInputPlaceholder: "")
    func category(_ name: String, marksReadWhenLocked: Bool) -> UNNotificationCategory {
      let markRead = UNNotificationAction(
        identifier: Self.markRead, title: call["markRead"] as? String ?? "",
        options: marksReadWhenLocked ? [] : .authenticationRequired)
      return UNNotificationCategory(
        identifier: name, actions: [answer, markRead], intentIdentifiers: [],
        hiddenPreviewsBodyPlaceholder: call["hidden"] as? String ?? "")
    }
    center.setNotificationCategories([
      category("open", marksReadWhenLocked: true),
      category(Self.encrypted, marksReadWhenLocked: false),
    ])
  }

  // Dart knows which chat the reader looks at, so whatever it shows is for them.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let isNews = notification.request.content.sound != nil
    completionHandler(isNews ? [.banner, .list, .sound] : .list)
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let request = response.notification.request
    var call = ["what": response.actionIdentifier, "tag": request.identifier]
    switch response.actionIdentifier {
    case UNNotificationDefaultActionIdentifier:
      pressed.take(request.identifier)
      return completionHandler()
    case Self.answer:
      call["text"] = (response as? UNTextInputNotificationResponse)?.userText ?? ""
      call["isEncrypted"] = "\(request.content.categoryIdentifier == Self.encrypted)"
    case Self.markRead:
      break
    default:
      return completionHandler()
    }
    RunningApp.start(hasWindow: false)
    guard let runs else { return completionHandler() }
    runs.run(call, onEnd: completionHandler)
  }
}

/// Hands Dart what to do without a window. It waits here until Dart has started.
final class BackgroundRuns {
  private let channel: FlutterMethodChannel
  private var waiting: [() -> Void] = []
  private var isReady = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "world.obby.mobile/background", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "ready" else { return result(FlutterMethodNotImplemented) }
      isReady = true
      result(nil)
      waiting.forEach { $0() }
      waiting.removeAll()
    }
  }

  /// The system stops us soon after the reader leaves, unless we ask for this time.
  func run(_ call: [String: String], onEnd: @escaping () -> Void) {
    var task = UIBackgroundTaskIdentifier.invalid
    func end() {
      if task == .invalid { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
      onEnd()
    }
    task = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
    let start = { [channel] in channel.invokeMethod("run", arguments: call) { _ in end() } }
    if isReady { start() } else { waiting.append(start) }
  }
}
