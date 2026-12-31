import AVKit
import Flutter

/// Shows the video that Dart plays in a small window over other apps.
final class SmallWindow: NSObject, AVPictureInPictureControllerDelegate {
  private let channel: FlutterMethodChannel
  private var controller: AVPictureInPictureController?
  private var stage: PlayerStage?
  private var goesBackToApp = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "world.obby.mobile/small_window", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { call, result in
      guard call.method == "follow" else { return result(FlutterMethodNotImplemented) }
      self.leave()
      if call.arguments is [String: Any] { self.follow() }
      result(nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(goBackToApp),
      name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  // The system only takes a layer that is in a window and has a size. Ours lies
  // behind the app, which draws the same video itself.
  private func follow() {
    guard AVPictureInPictureController.isPictureInPictureSupported(),
      let window = UIApplication.shared.connectedScenes
        .compactMap({ ($0 as? UIWindowScene)?.windows.first }).first,
      let player = playerOfDart(in: window)
    else { return }
    let stage = PlayerStage(frame: window.bounds)
    stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    stage.playerLayer.player = player
    window.insertSubview(stage, at: 0)
    let controller = AVPictureInPictureController(
      contentSource: .init(playerLayer: stage.playerLayer))
    controller.canStartPictureInPictureAutomaticallyFromInline = true
    controller.delegate = self
    self.stage = stage
    self.controller = controller
  }

  /// The plugin that plays for Dart adds a layer without a size to its view.
  private func playerOfDart(in window: UIWindow) -> AVPlayer? {
    window.rootViewController?.view.layer.sublayers?
      .compactMap { ($0 as? AVPlayerLayer)?.player }.last
  }

  private func leave() {
    // Nobody hears of the end once the controller is gone.
    if controller?.isPictureInPictureActive == true {
      channel.invokeMethod("changed", arguments: false)
    }
    controller?.stopPictureInPicture()
    controller = nil
    stage?.removeFromSuperview()
    stage = nil
  }

  @objc private func goBackToApp() {
    goesBackToApp = true
    controller?.stopPictureInPicture()
  }

  func pictureInPictureControllerWillStartPictureInPicture(_: AVPictureInPictureController) {
    goesBackToApp = false
    channel.invokeMethod("changed", arguments: true)
  }

  func pictureInPictureController(
    _: AVPictureInPictureController, failedToStartPictureInPictureWithError _: Error
  ) {
    channel.invokeMethod("changed", arguments: false)
  }

  func pictureInPictureController(
    _: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion:
      @escaping (Bool) -> Void
  ) {
    goesBackToApp = true
    completion(true)
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ stopped: AVPictureInPictureController) {
    channel.invokeMethod("changed", arguments: false)
    if !goesBackToApp, stopped === controller { channel.invokeMethod("closed", arguments: nil) }
  }
}

private final class PlayerStage: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
