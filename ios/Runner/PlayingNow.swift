import Flutter
import MediaPlayer

/// Tells the system what Dart plays, and Dart what the reader presses there.
final class PlayingNow {
  private let channel: FlutterMethodChannel
  private let commands = MPRemoteCommandCenter.shared()
  private var isPlaying = false
  private var isShown = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "world.obby.mobile/playing", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch (call.method, call.arguments) {
      case ("show", let playing as [String: Any]):
        self.show(playing)
      case ("hide", _):
        self.hide()
      default:
        return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
  }

  private func show(_ playing: [String: Any]) {
    if !isShown { listen() }
    isShown = true
    isPlaying = playing["isPlaying"] as? Bool ?? false
    let isReading = playing["isReading"] as? Bool ?? false
    let length = playing["length"] as? Int
    commands.changePlaybackPositionCommand.isEnabled = length != nil
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: playing["title"] as? String ?? "",
      MPNowPlayingInfoPropertyElapsedPlaybackTime: seconds(playing["position"] as? Int ?? 0),
      MPNowPlayingInfoPropertyPlaybackRate: isPlaying && !isReading ? 1.0 : 0.0,
    ]
    info[MPMediaItemPropertyPlaybackDuration] = length.map(seconds)
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
  }

  private func hide() {
    isShown = false
    for command in all { command.removeTarget(nil) }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
  }

  private var all: [MPRemoteCommand] {
    [
      commands.playCommand, commands.pauseCommand, commands.stopCommand,
      commands.togglePlayPauseCommand, commands.changePlaybackPositionCommand,
    ]
  }

  private func listen() {
    answer(commands.playCommand) { _ in ("play", nil) }
    answer(commands.pauseCommand) { _ in ("pause", nil) }
    answer(commands.stopCommand) { _ in ("stop", nil) }
    answer(commands.togglePlayPauseCommand) { _ in (self.isPlaying ? "pause" : "play", nil) }
    answer(commands.changePlaybackPositionCommand) { event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return nil }
      return ("seek", Int(event.positionTime * 1000))
    }
  }

  private func answer(
    _ command: MPRemoteCommand, with say: @escaping (MPRemoteCommandEvent) -> (String, Int?)?
  ) {
    command.addTarget { event in
      guard let (method, value) = say(event) else { return .commandFailed }
      self.channel.invokeMethod(method, arguments: value)
      return .success
    }
  }

  private func seconds(_ milliseconds: Int) -> Double { Double(milliseconds) / 1000 }
}
