import Flutter
import UIKit
import UniformTypeIdentifiers

/// Takes over the files that other apps open with ours, and the picture on the clipboard.
final class ReceivedFiles: NSObject, FlutterStreamHandler {
  static let shared = ReceivedFiles()
  private static let mostBytes = 500 << 20
  private let folder = FileManager.default.temporaryDirectory
    .appendingPathComponent("received", isDirectory: true)
  private var sink: FlutterEventSink?
  private var waiting: [String: Any]?

  // The app ended before the reader chose a chat for what is in there.
  private override init() {
    try? FileManager.default.removeItem(at: folder)
  }

  func register(with messenger: FlutterBinaryMessenger) {
    FlutterEventChannel(name: "world.obby.mobile/shared", binaryMessenger: messenger)
      .setStreamHandler(self)
    FlutterMethodChannel(
      name: "world.obby.mobile/copied", binaryMessenger: messenger,
      codec: FlutterStandardMethodCodec.sharedInstance(),
      taskQueue: messenger.makeBackgroundTaskQueue?()
    ).setMethodCallHandler { call, result in
      switch call.method {
      case "hasPicture": result(UIPasteboard.general.hasImages)
      case "takePicture": result(self.takePicture()?.path)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  func take(_ files: [URL]) {
    if files.isEmpty { return }
    let isTooMuch = files.contains { size(of: $0) ?? 0 > Self.mostBytes }
    let ours = files.compactMap { file in
      move(file).map { ["path": $0.path, "name": file.lastPathComponent] }
    }
    for replaced in waiting?["files"] as? [[String: String]] ?? [] {
      try? FileManager.default.removeItem(atPath: replaced["path"] ?? "")
    }
    waiting = ["text": "", "files": ours]
    if ours.count < files.count { waiting?["missing"] = isTooMuch ? "tooMuch" : "unreadable" }
    deliver()
  }

  // The system copies a file into a folder of this name before it hands it to us, and never
  // deletes it.
  private func move(_ file: URL) -> URL? {
    let inbox = file.deletingLastPathComponent().lastPathComponent
    guard inbox.hasSuffix("Inbox") else { return nil }
    guard let size = size(of: file), size <= Self.mostBytes, let ours = newFile(),
      (try? FileManager.default.moveItem(at: file, to: ours)) != nil
    else {
      try? FileManager.default.removeItem(at: file)
      return nil
    }
    return ours
  }

  private func size(of file: URL) -> Int? {
    try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize
  }

  private func takePicture() -> URL? {
    let clipboard = UIPasteboard.general
    guard
      let type = clipboard.types.first(where: { UTType($0)?.conforms(to: .image) ?? false }),
      let picture = clipboard.data(forPasteboardType: type), let ours = newFile(),
      (try? picture.write(to: ours)) != nil
    else { return nil }
    return ours
  }

  private func newFile() -> URL? {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder.appendingPathComponent(UUID().uuidString)
  }

  func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    sink = events
    deliver()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func deliver() {
    guard let waiting, let sink else { return }
    self.waiting = nil
    sink(waiting)
  }
}
