import AVKit
import Flutter
import WebRTC
import flutter_webrtc

/// Shows the video that Dart plays, or somebody in a call, in a small window over other apps.
final class SmallWindow: NSObject, AVPictureInPictureControllerDelegate {
  private let channel: FlutterMethodChannel
  private var controller: AVPictureInPictureController?
  private var stage: PlayerStage?
  private var goesBackToApp = false

  /// Who shows in the window of a call. It draws only while the window is open.
  private var caller: RTCVideoTrack?
  private var picture: CallPicture?

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "world.obby.mobile/small_window", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { call, result in
      guard call.method == "follow" else { return result(FlutterMethodNotImplemented) }
      let shown = call.arguments as? [String: Any]
      if let track = shown?["track"] as? String {
        self.followCall(
          track,
          shape: CGSize(width: shown!["width"] as! Double, height: shown!["height"] as! Double))
      } else {
        self.leave()
        if shown != nil { self.follow() }
      }
      result(nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(goBackToApp),
      name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  private var window: UIWindow? {
    UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
  }

  private func followCall(_ track: String, shape: CGSize) {
    let caller = FlutterWebRTCPlugin.sharedSingleton()?.remoteTrack(forId: track) as? RTCVideoTrack
    if let picture {
      self.caller = caller
      if controller?.isPictureInPictureActive == true { picture.track = caller }
      return
    }
    leave()
    self.caller = caller
    guard AVPictureInPictureController.isPictureInPictureSupported(),
      let app = window?.rootViewController?.view
    else { return }
    let picture = CallPicture()
    let content = AVPictureInPictureVideoCallViewController()
    content.preferredContentSize = CGSize(width: shape.width * 100, height: shape.height * 100)
    picture.frame = content.view.bounds
    picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    content.view.addSubview(picture)
    self.picture = picture
    start(.init(activeVideoCallSourceView: app, contentViewController: content))
  }

  private func start(_ source: AVPictureInPictureController.ContentSource) {
    let controller = AVPictureInPictureController(contentSource: source)
    controller.canStartPictureInPictureAutomaticallyFromInline = true
    controller.delegate = self
    self.controller = controller
  }

  // The system only takes a layer that is in a window and has a size. Ours lies
  // behind the app, which draws the same video itself.
  private func follow() {
    guard AVPictureInPictureController.isPictureInPictureSupported(),
      let window,
      let player = playerOfDart(in: window)
    else { return }
    let stage = PlayerStage(frame: window.bounds)
    stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    stage.playerLayer.player = player
    window.insertSubview(stage, at: 0)
    self.stage = stage
    start(.init(playerLayer: stage.playerLayer))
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
    picture?.track = nil
    picture = nil
    caller = nil
  }

  @objc private func goBackToApp() {
    goesBackToApp = true
    controller?.stopPictureInPicture()
  }

  func pictureInPictureControllerWillStartPictureInPicture(_: AVPictureInPictureController) {
    goesBackToApp = false
    picture?.track = caller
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
    picture?.track = nil
    channel.invokeMethod("changed", arguments: false)
    if !goesBackToApp, stopped === controller { channel.invokeMethod("closed", arguments: nil) }
  }
}

private final class PlayerStage: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
