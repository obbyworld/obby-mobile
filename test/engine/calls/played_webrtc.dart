import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays the native half of the WebRTC plugin.
final class PlayedWebRtc {
  new() {
    _messenger
      ..setMockMethodCallHandler(_methods, _onCall)
      ..setMockStreamHandler(
        const EventChannel('FlutterWebRTC.Event'),
        MockStreamHandler.inline(onListen: (_, _) {}),
      );
    addTearDown(() => _messenger.setMockMethodCallHandler(_methods, null));
  }

  static const _methods = MethodChannel('FlutterWebRTC.Method');
  final TestDefaultBinaryMessenger _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final List<String> called = [];
  final Map<String, MockStreamHandlerEventSink> _sinks = {};

  /// The settings of each connection, the last one is the current one.
  final List<Map<Object?, Object?>> connections = [];
  final Set<String> closed = {};

  /// What runs: the id of each track, and whether it is a microphone, a camera
  /// or the screen.
  final Map<String, String> captured = {};

  /// The streams that the plugin still holds.
  final Set<String> held = {};

  /// Every microphone, camera and screen that was ever started.
  final List<String> started = [];
  final Map<String, String> _trackOfSender = {};
  final List<String> descriptions = [];

  /// Who sends us a picture.
  final List<String> _pictureOf = [];

  /// The places on the screen that draw a picture now.
  final Set<int> drawn = {};
  int _lastTexture = 0;

  /// Fails to capture with this.
  String? refusal;

  /// What the reader answers when the system asks for the screen.
  bool maySeeScreen = true;

  /// Holds that answer back.
  Completer<void>? screenQuestion;

  /// Refuses every description of the server.
  bool isStubborn = false;

  /// Holds the answer to the question for a microphone or a camera back.
  Completer<void>? question;
  double loudness = 0;

  /// Whether the microphone gives us sound, which also silence is.
  bool hasSound = true;
  double _soundLength = 0;

  /// How many pictures the camera gave us.
  int pictureCount = 0;

  final Set<String> _silenced = {};

  /// The places that may send.
  final Set<String> _active = {};

  /// Whether WebRTC records. It does so for a place that may send, also when
  /// that place has no track.
  bool get records =>
      hasOpenConnection && _active.contains('$_connection audio');

  /// What reaches the server now.
  Set<String> get sent => {
    for (final MapEntry(key: sender, value: track) in _trackOfSender.entries)
      if (_active.contains(sender) && !_silenced.contains(track))
        ?captured[track],
  };

  void _setActive(String sender, Object? settings, String encodings) {
    final all = (settings! as Map<Object?, Object?>)[encodings]! as List;
    final isActive = (all.single as Map<Object?, Object?>)['active']! as bool;
    isActive ? _active.add(sender) : _active.remove(sender);
  }

  bool get hasOpenConnection => !closed.contains(_connection);

  String get _connection => 'connection${connections.length}';

  void change(String state) => _sinks[_connection]!.success({
    'event': 'peerConnectionState',
    'state': state,
  });

  /// These people send a picture from now on. The server names them in its next
  /// offer.
  void sendPicturesOf(List<String> members) {
    for (final member in members) {
      _pictureOf.add(member);
      _sinks[_connection]!.success({
        'event': 'onAddStream',
        'streamId': member,
        'audioTracks': <Object>[],
        'videoTracks': [_track('picture of $member', 'video')],
      });
    }
  }

  void _addTexture(int id) {
    drawn.add(id);
    _messenger.setMockStreamHandler(
      EventChannel('FlutterWebRTC/Texture$id'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
  }

  Map<String, Object?> _place(String id, String kind, {String mid = ''}) => {
    'transceiverId': id,
    'mid': mid,
    'direction': 'sendrecv',
    'sender': {
      'senderId': id,
      'ownsTrack': true,
      'track': <Object?, Object?>{},
      'rtpParameters': _parameters([
        {'active': _active.contains(id)},
      ]),
    },
    'receiver': {
      'receiverId': id,
      'track': _track(mid.isEmpty ? 'others $kind' : id, kind),
      'rtpParameters': _parameters(const []),
    },
  };

  int _lastId = 0;

  Map<String, Object?> _track(String id, String kind) => {
    'id': id,
    'label': '',
    'kind': kind,
    'enabled': true,
  };

  Map<String, Object?> _parameters(List<Object> encodings) => {
    'transactionId': '',
    'rtcp': {'cname': '', 'reducedSize': false},
    'encodings': encodings,
    'headerExtensions': <Object>[],
    'codecs': <Object>[],
  };

  Future<Map<String, Object?>> _capture(String source) async {
    await question?.future;
    if (refusal case final refusal?) {
      throw PlatformException(code: source, message: refusal);
    }
    final id = 'track${++_lastId}';
    captured[id] = source;
    started.add(source);
    held.add('stream$_lastId');
    final isSound = source == 'microphone';
    return {
      'streamId': 'stream$_lastId',
      'audioTracks': [if (isSound) _track(id, 'audio')],
      'videoTracks': [if (!isSound) _track(id, 'video')],
    };
  }

  Future<Object?> _onCall(MethodCall call) async {
    called.add(call.method);
    final arguments = call.arguments as Map<Object?, Object?>? ?? const {};
    switch (call.method) {
      case 'createPeerConnection':
        connections.add(arguments['configuration']! as Map<Object?, Object?>);
        final id = _connection;
        _messenger.setMockStreamHandler(
          EventChannel('FlutterWebRTC/peerConnectionEvent$id'),
          MockStreamHandler.inline(
            onListen: (_, sink) {
              _sinks[id] = sink;
            },
          ),
        );
        return {'peerConnectionId': id};
      case 'addTransceiver':
        final kind = arguments['mediaType']! as String;
        final id = '$_connection $kind';
        _setActive(id, arguments['transceiverInit'], 'sendEncodings');
        return _place(id, kind);
      case 'getRtpReceiverCapabilities':
        return {
          'codecs': [
            {'mimeType': 'video/VP8', 'clockRate': 90000},
            {'mimeType': 'video/AV1', 'clockRate': 90000},
            {'mimeType': 'audio/opus', 'clockRate': 48000},
          ],
          'headerExtensions': <Object>[],
          'fecMechanisms': <Object>[],
        };
      case 'createOffer' || 'createAnswer':
        return {
          'type': call.method == 'createOffer' ? 'offer' : 'answer',
          'sdp':
              'a=setup:active\r\n'
              'a=extmap:3 http://example.org/transport-wide-cc-extensions-01\r\n'
              'a=extmap:4 urn:ietf:params:rtp-hdrext:sdes:mid\r\n',
        };
      case 'setLocalDescription' || 'setRemoteDescription':
        final description = arguments['description']! as Map<Object?, Object?>;
        descriptions.add('${call.method} ${description['type']}');
        if (isStubborn && call.method == 'setRemoteDescription') {
          throw PlatformException(code: 'setRemoteDescription');
        }
        return null;
      case 'getTransceivers':
        return {
          'transceivers': [
            for (final member in _pictureOf)
              _place('picture of $member', 'video', mid: member),
          ],
        };
      case 'createVideoRenderer':
        _addTexture(++_lastTexture);
        return {'textureId': _lastTexture};
      case 'videoRendererDispose':
        drawn.remove(arguments['textureId']);
        return null;
      case 'rtpSenderReplaceTrack':
        _trackOfSender[arguments['rtpSenderId']! as String] =
            arguments['trackId'] as String? ?? '';
        return null;
      case 'rtpSenderSetParameters':
        final id = arguments['rtpSenderId']! as String;
        _setActive(id, arguments['parameters'], 'encodings');
        return {'result': true};
      case 'getStats':
        return {
          'stats': [
            {
              'id': '1',
              'type': 'media-source',
              'timestamp': 1.0,
              'values': {
                'audioLevel': loudness,
                'totalSamplesDuration': _soundLength += hasSound ? 0.01 : 0,
                'frames': pictureCount,
              },
            },
          ],
        };
      case 'getUserMedia':
        final wanted = arguments['constraints']! as Map<Object?, Object?>;
        return await _capture(wanted['video'] is Map ? 'camera' : 'microphone');
      case 'requestCapturePermission':
        await screenQuestion?.future;
        return maySeeScreen;
      case 'getDisplayMedia':
        return await _capture('screen');
      case 'mediaStreamTrackSetEnable':
        final track = arguments['trackId']! as String;
        arguments['enabled']! as bool
            ? _silenced.remove(track)
            : _silenced.add(track);
        return null;
      case 'trackDispose':
        captured.remove(arguments['trackId']);
        return null;
      case 'createLocalMediaStream':
        return {'streamId': 'made'};
      case 'streamDispose':
        held.remove(arguments['streamId']);
        return null;
      case 'peerConnectionDispose':
        closed.add(arguments['peerConnectionId']! as String);
        return null;
      case _:
        return null;
    }
  }
}
