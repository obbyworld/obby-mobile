import Flutter

/// The app of this process. The system also starts one without a window, and the window that
/// comes later has to show the same app. A second one would connect to every server again.
enum RunningApp {
  private(set) static var engine: FlutterEngine?
  private static var parts: [AnyObject] = []

  @discardableResult
  static func start(hasWindow: Bool) -> FlutterEngine {
    if let engine { return engine }
    let engine = FlutterEngine(name: "app")
    self.engine = engine
    engine.run(
      withEntrypoint: nil, libraryURI: nil, initialRoute: nil,
      entrypointArgs: hasWindow ? [] : ["no-window"])
    GeneratedPluginRegistrant.register(with: engine)
    let messenger = engine.binaryMessenger
    FlutterEventChannel(name: "world.obby.mobile/links", binaryMessenger: messenger)
      .setStreamHandler(LinkStream.shared)
    Pictures.register(with: messenger)
    ReceivedFiles.shared.register(with: messenger)
    ChatNotifications.shared.register(with: messenger)
    parts = [
      PlayingNow(messenger: messenger), SmallWindow(messenger: messenger),
      OngoingCall(messenger: messenger),
    ]
    AppDelegate.answer(messenger)
    return engine
  }
}
