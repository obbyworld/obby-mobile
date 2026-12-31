import AVFoundation
import CallKit
import Flutter
import WebRTC
import flutter_webrtc

/// Tells the system about the call, and Dart what the system does to it.
final class OngoingCall: NSObject {
  private let channel: FlutterMethodChannel
  private let provider: CXProvider
  private let controller = CXCallController()
  private let session = RTCAudioSession.sharedInstance()
  private var player: AVAudioPlayer?

  /// Null while there is no call.
  private var id: UUID?
  private var title = ""
  private var isMicrophoneOn = true
  private var isThroughEarpiece = false

  /// The reader took another call, and ours waits.
  private var isHeld = false

  /// What we asked for and the system still has to pass on to us. Any other one
  /// comes from the reader, outside of the app.
  private var askedToMute: Set<UUID> = []

  /// The system gives us the sound only a moment after the call began.
  private var hasHadSound = false

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "world.obby.mobile/call", binaryMessenger: messenger)
    let phone = CXProviderConfiguration()
    phone.supportsVideo = false
    // The call before may still end while the next one starts.
    phone.maximumCallGroups = 2
    phone.maximumCallsPerCallGroup = 1
    phone.supportedHandleTypes = [.generic]
    phone.includesCallsInRecents = false
    provider = CXProvider(configuration: phone)
    super.init()
    FlutterWebRTCPlugin.setAudioSessionManagementEnabled(false)
    provider.setDelegate(self, queue: nil)
    controller.callObserver.setDelegate(self, queue: nil)
    session.add(self)
    channel.setMethodCallHandler { [weak self] call, result in
      switch (call.method, call.arguments) {
      case ("show", let call as [String: Any]):
        self?.show(
          title: call["title"] as! String, isMicrophoneOn: call["isMicrophoneOn"] as! Bool)
      case ("hide", _): self?.hide()
      case ("playThrough", let route as String): self?.playThrough(route)
      case ("playReturn", _): self?.playReturn()
      case ("keepScreenOn", let isOn as Bool): UIApplication.shared.isIdleTimerDisabled = isOn
      case ("openSettings", _):
        UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
      default: return result(FlutterMethodNotImplemented)
      }
      result(nil)
    }
  }

  private func show(title: String, isMicrophoneOn: Bool) {
    let hasChanged = isMicrophoneOn != self.isMicrophoneOn
    self.isMicrophoneOn = isMicrophoneOn
    if let id {
      if hasChanged { askToMute(!isMicrophoneOn, id) }
      if hasChanged && isMicrophoneOn { goOn() }
      return
    }
    let id = UUID()
    self.id = id
    self.title = title
    isThroughEarpiece = false
    isHeld = false
    hasHadSound = false
    prepareSound()
    ask(CXStartCallAction(call: id, handle: CXHandle(type: .generic, value: title))) { error in
      // The call goes on without the system, which then shows nothing of it.
      if error != nil { self.takeSound() }
    }
    if !isMicrophoneOn { askToMute(true, id) }
  }

  private func hide() {
    guard let id else { return }
    self.id = nil
    isMicrophoneOn = true
    UIDevice.current.isProximityMonitoringEnabled = false
    ask(CXEndCallAction(call: id)) { error in
      guard self.id == nil else { return }
      if error != nil { self.change { try $0.setActive(false) } }
      self.change { try $0.setCategory(.playback, mode: .default, options: []) }
    }
    tell(isTaken: false)
  }

  private func goOn() {
    if let id, isHeld { ask(CXSetHeldCallAction(call: id, onHold: false)) }
  }

  private func ask(_ action: CXCallAction, then: @escaping (Error?) -> Void = { _ in }) {
    controller.request(CXTransaction(action: action)) { error in
      DispatchQueue.main.async { then(error) }
    }
  }

  private func askToMute(_ isMuted: Bool, _ id: UUID) {
    let action = CXSetMutedCallAction(call: id, muted: isMuted)
    askedToMute.insert(action.uuid)
    ask(action) { error in
      if error != nil { self.askedToMute.remove(action.uuid) }
    }
  }

  private func tell(isTaken: Bool) {
    channel.invokeMethod("microphoneTaken", arguments: isTaken)
  }

  // Where iOS refuses one of these, the sound stays as it was, and we show how it is.
  private func change(_ step: (RTCAudioSession) throws -> Void) {
    session.lockForConfiguration()
    try? step(session)
    session.unlockForConfiguration()
  }

  private func prepareSound() {
    change {
      try $0.setCategory(
        .playAndRecord, mode: .voiceChat,
        options: isThroughEarpiece ? [.allowBluetoothHFP] : [.allowBluetoothHFP, .defaultToSpeaker])
    }
  }

  private func takeSound() {
    if isHeld { return }
    change { try $0.setActive(true) }
    onSound()
  }

  private func onSound() {
    hasHadSound = true
    tell(isTaken: false)
    tellDevices()
  }

  private func playThrough(_ route: String) {
    let inputs = session.session.availableInputs ?? []
    isThroughEarpiece = route == "earpiece"
    prepareSound()
    change {
      try $0.overrideOutputAudioPort(route == "speaker" ? .speaker : .none)
      let input = inputs.first {
        route == "speaker" || route == "earpiece"
          ? $0.portType == .builtInMic : self.route(of: $0) == route
      }
      if let input { try $0.setPreferredInput(input) }
    }
    tellDevices()
  }

  private func route(of port: AVAudioSessionPortDescription) -> String {
    switch port.portType {
    case .builtInReceiver, .builtInMic: "earpiece"
    case .builtInSpeaker: "speaker"
    case .bluetoothHFP, .bluetoothA2DP, .bluetoothLE: "bluetooth"
    default: "wired"
    }
  }

  private func tellDevices() {
    guard id != nil, let used = session.currentRoute.outputs.first else { return }
    let usedRoute = route(of: used)
    UIDevice.current.isProximityMonitoringEnabled = usedRoute == "earpiece"
    let headsets = (session.session.availableInputs ?? []).filter { $0.portType != .builtInMic }
    var devices = headsets.map { (route: route(of: $0), name: $0.portName) }
    if !devices.contains(where: { $0.route == usedRoute }), usedRoute != "earpiece",
      usedRoute != "speaker"
    {
      devices.append((usedRoute, used.portName))
    }
    devices.append(("speaker", ""))
    if UIDevice.current.userInterfaceIdiom == .phone { devices.append(("earpiece", "")) }
    channel.invokeMethod(
      "devices",
      arguments: devices.map {
        ["route": $0.route, "name": $0.name, "isUsed": $0.route == usedRoute]
      })
  }

  // We play a file, since a phone on silent mutes the sounds of the system.
  private func playReturn() {
    let asset = FlutterDartProject.lookupKey(forAsset: "assets/sounds/call_return.wav")
    guard let sound = Bundle.main.url(forResource: asset, withExtension: nil) else { return }
    player = try? AVAudioPlayer(contentsOf: sound)
    player?.play()
  }
}

extension OngoingCall: CXProviderDelegate {
  func providerDidReset(_ provider: CXProvider) {
    if id != nil { channel.invokeMethod("leave", arguments: nil) }
  }

  func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
    let update = CXCallUpdate()
    update.localizedCallerName = title
    update.supportsHolding = true
    update.supportsGrouping = false
    update.supportsUngrouping = false
    update.supportsDTMF = false
    provider.reportCall(with: action.callUUID, updated: update)
    prepareSound()
    action.fulfill()
    provider.reportOutgoingCall(with: action.callUUID, connectedAt: nil)
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    if action.callUUID == id { channel.invokeMethod("leave", arguments: nil) }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    if askedToMute.remove(action.uuid) == nil && action.callUUID == id {
      isMicrophoneOn = !action.isMuted
      channel.invokeMethod("mute", arguments: action.isMuted)
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetHeldCallAction) {
    isHeld = action.isOnHold
    if isHeld { tell(isTaken: true) }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    session.audioSessionDidActivate(audioSession)
    onSound()
  }

  func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
    session.audioSessionDidDeactivate(audioSession)
    if id != nil && hasHadSound { tell(isTaken: true) }
  }
}

extension OngoingCall: CXCallObserverDelegate {
  func callObserver(_ observer: CXCallObserver, callChanged call: CXCall) {
    if call.hasEnded && call.uuid != id { goOn() }
  }
}

extension OngoingCall: RTCAudioSessionDelegate {
  func audioSessionDidBeginInterruption(_ session: RTCAudioSession) {
    DispatchQueue.main.async { if self.id != nil { self.tell(isTaken: true) } }
  }

  func audioSessionDidEndInterruption(_ session: RTCAudioSession, shouldResumeSession: Bool) {
    DispatchQueue.main.async { if self.id != nil && self.hasHadSound { self.takeSound() } }
  }

  func audioSessionDidChangeRoute(
    _ session: RTCAudioSession, reason: AVAudioSession.RouteChangeReason,
    previousRoute: AVAudioSessionRouteDescription
  ) {
    DispatchQueue.main.async { self.tellDevices() }
  }
}
