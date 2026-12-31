import Flutter
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    keepPrivateFilesOutOfBackups()
    UNUserNotificationCenter.current().delegate = ChatNotifications.shared
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // The flag can only be set on a folder that exists, so we create it before
  // Dart saves the chat history in it. We set it again at every launch.
  private func keepPrivateFilesOutOfBackups() {
    let support = FileManager.default.urls(
      for: .applicationSupportDirectory, in: .userDomainMask)[0]
    var folder = support.appendingPathComponent("no_backup", isDirectory: true)
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try? folder.setResourceValues(values)
  }

  static func answer(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(
      name: "world.obby.mobile/language", binaryMessenger: messenger
    ).setMethodCallHandler { call, result in
      guard call.method == "choose" else { return result(FlutterMethodNotImplemented) }
      openSettings()
      result(nil)
    }
    FlutterMethodChannel(
      name: "world.obby.mobile/privacy", binaryMessenger: messenger
    ).setMethodCallHandler { call, result in
      switch (call.method, call.arguments) {
      case ("copyPicture", let path as String):
        guard let png = FileManager.default.contents(atPath: path) else {
          return result(FlutterError(code: "no_picture", message: nil, details: nil))
        }
        UIPasteboard.general.setData(png, forPasteboardType: UTType.png.identifier)
      case ("copyPrivately", let text as String):
        copyPrivately(text)
      case ("hideFromCapture", let isHidden as Bool):
        SceneDelegate.hidesFromCapture = isHidden
      default:
        return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
  }

  static func openSettings() {
    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
  }

  private static func copyPrivately(_ text: String) {
    UIPasteboard.general.setItems(
      [[UTType.utf8PlainText.identifier: text]],
      options: [.localOnly: true, .expirationDate: Date(timeIntervalSinceNow: 120)])
  }
}
