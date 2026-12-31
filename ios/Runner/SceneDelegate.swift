import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  static var hidesFromCapture = false
  private var cover: UIView?

  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    take(connectionOptions.urlContexts)
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    take(URLContexts)
  }

  private func take(_ contexts: Set<UIOpenURLContext>) {
    let addresses = contexts.map(\.url)
    ReceivedFiles.shared.take(addresses.filter(\.isFileURL))
    LinkStream.shared.take(addresses.first { !$0.isFileURL })
  }

  // iOS takes the picture for the app switcher right after this.
  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    guard Self.hidesFromCapture, cover == nil, let window else { return }
    let cover = UIView(frame: window.bounds)
    cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    cover.backgroundColor = .systemBackground
    window.addSubview(cover)
    self.cover = cover
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    cover?.removeFromSuperview()
    cover = nil
  }
}

/// Hands over the links that open the app. One waits here while nobody listens yet.
class LinkStream: NSObject, FlutterStreamHandler {
  static let shared = LinkStream()
  private var sink: FlutterEventSink?
  private var waiting: String?

  func take(_ link: URL?) {
    guard let link = link?.absoluteString else { return }
    waiting = link
    deliver()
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
    guard let link = waiting, let sink else { return }
    waiting = nil
    sink(link)
  }
}
