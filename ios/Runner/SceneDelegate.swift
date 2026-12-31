import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  static var hidesFromCapture = false
  private var cover: UIView?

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
