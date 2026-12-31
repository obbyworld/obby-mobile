import AVFoundation
import Flutter

/// Does what a call needs from the system.
final class OngoingCall {
  private var player: AVAudioPlayer?

  init(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(
      name: "world.obby.mobile/call", binaryMessenger: messenger
    ).setMethodCallHandler { call, result in
      guard call.method == "playReturn" else { return result(FlutterMethodNotImplemented) }
      self.playReturn()
      result(nil)
    }
  }

  // We play a file, since a phone on silent mutes the sounds of the system.
  private func playReturn() {
    let asset = FlutterDartProject.lookupKey(forAsset: "assets/sounds/call_return.wav")
    guard let sound = Bundle.main.url(forResource: asset, withExtension: nil) else { return }
    player = try? AVAudioPlayer(contentsOf: sound)
    player?.play()
  }
}
