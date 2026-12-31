import Flutter
import UIKit
import UserNotifications

/// Shows the messages that wait in a chat. Dart gives each chat a tag and decides what it says.
final class ChatNotifications: NSObject, UNUserNotificationCenterDelegate {
  static let shared = ChatNotifications()
  private static let answer = "answer"
  private static let markRead = "markRead"

  /// What a notification offers.
  private enum Offer: String, CaseIterable {
    case answer, answerEncrypted, markRead
  }

  private let center = UNUserNotificationCenter.current()
  private let pressed = LinkStream()

  func register(with messenger: FlutterBinaryMessenger) {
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
        self.withShown { result($0.compactMap { $0.content.userInfo["about"] }) }
      case ("isAllowed", _):
        center.getNotificationSettings { settings in
          let isAllowed = settings.authorizationStatus == .authorized
          DispatchQueue.main.async { result(isAllowed) }
        }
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

  private func withShown(_ act: @escaping ([UNNotificationRequest]) -> Void) {
    center.getDeliveredNotifications { shown in
      let requests = shown.map(\.request)
      DispatchQueue.main.async { act(requests) }
    }
  }

  private func show(_ call: [String: Any]) {
    func text(_ name: String) -> String { call[name] as? String ?? "" }
    let channel = call["channel"] as? String
    let messages = call["messages"] as? [[String: Any]] ?? []
    var lines = messages.map { message in
      let text = message["text"] as? String ?? ""
      // Nobody stands for the reader.
      let sender = message["sender"] as? String
      return channel == nil && sender != nil ? text : "\(sender ?? call["me"] ?? ""): \(text)"
    }
    if let note = call["note"] as? String { lines.append(note) }
    let content = UNMutableNotificationContent()
    content.title =
      channel ?? messages.compactMap { $0["sender"] as? String }.last ?? text("network")
    content.subtitle = text("network")
    content.body = lines.joined(separator: "\n")
    content.threadIdentifier = text("tag")
    content.userInfo = ["about": text("about")]
    let makesSound = call["makesSound"] as? Bool == true
    content.sound = makesSound ? .default : nil
    content.interruptionLevel = makesSound ? .active : .passive
    let offer: Offer =
      call["canAnswer"] as? Bool != true
      ? .markRead : call["isEncrypted"] as? Bool == true ? .answerEncrypted : .answer
    content.categoryIdentifier = offer.rawValue
    let answer = UNTextInputNotificationAction(
      identifier: Self.answer, title: text("answer"), options: .authenticationRequired,
      textInputButtonTitle: text("answer"), textInputPlaceholder: "")
    func category(_ offer: Offer) -> UNNotificationCategory {
      let markRead = UNNotificationAction(
        identifier: Self.markRead, title: text("markRead"),
        options: offer == .answerEncrypted ? .authenticationRequired : [])
      return UNNotificationCategory(
        identifier: offer.rawValue, actions: offer == .markRead ? [markRead] : [answer, markRead],
        intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: text("hidden"))
    }
    center.setNotificationCategories(Set(Offer.allCases.map(category)))
    let request = UNNotificationRequest(identifier: text("tag"), content: content, trigger: nil)
    if call["isNews"] as? Bool == true { return center.add(request) }
    withShown { shown in
      if shown.contains(where: { $0.identifier == request.identifier }) { self.center.add(request) }
    }
  }

  // Dart knows which chat the reader looks at, so whatever it shows is for them.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler:
      @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    let makesSound = notification.request.content.sound != nil
    completionHandler(makesSound ? [.banner, .list, .sound] : .list)
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let request = response.notification.request
    switch response.actionIdentifier {
    case UNNotificationDefaultActionIdentifier:
      pressed.take(request.identifier)
      completionHandler()
    case Self.answer, Self.markRead:
      let press: [String: Any] = [
        "id": UUID().uuidString, "about": request.content.userInfo["about"] ?? "",
        "pressedMs": Int(Date().timeIntervalSince1970 * 1000),
        "answer": (response as? UNTextInputNotificationResponse)?.userText ?? NSNull(),
      ]
      act(on: press, onEnd: completionHandler)
    default:
      completionHandler()
    }
  }

  /// The system stops us soon after the reader leaves, unless we ask for this time.
  private func act(on press: [String: Any], onEnd: @escaping () -> Void) {
    var task = UIBackgroundTaskIdentifier.invalid
    var isOver = false
    func end() {
      if isOver { return }
      isOver = true
      onEnd()
      UIApplication.shared.endBackgroundTask(task)
    }
    task = UIApplication.shared.beginBackgroundTask(expirationHandler: end)
    let channel = FlutterMethodChannel(
      name: "world.obby.mobile/background",
      binaryMessenger: RunningApp.start(hasWindow: false).binaryMessenger)
    // What we send waits until Dart listens.
    channel.resizeBuffer(20)
    channel.invokeMethod("press", arguments: press) { _ in end() }
  }
}
