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

  /// Every microphone, camera and screen that was ever started.
  final List<String> started = [];
  final Map<String, String> _trackOfSender = {};
  final List<String> descriptions = [];

  /// Fails to capture with this.
  String? refusal;

  /// Holds the answer to the question for a microphone or a camera back.
  Completer<void>? question;
  double loudness = 0;

  /// What reaches the server now.
  Set<String> get sent => {
    for (final track in _trackOfSender.values) ?captured[track],
  };

  String get _connection => 'connection${connections.length}';

  void change(String state) => _sinks[_connection]!.success({
    'event': 'peerConnectionState',
    'state': state,
  });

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
        return {
          'transceiverId': '$_connection $kind',
          'mid': '',
          'direction': 'sendrecv',
          'sender': {
            'senderId': '$_connection $kind',
            'ownsTrack': true,
            'track': <Object?, Object?>{},
            'rtpParameters': _parameters([
              {'active': true},
            ]),
          },
          'receiver': {
            'receiverId': '$_connection $kind',
            'track': _track('others $kind', kind),
            'rtpParameters': _parameters(const []),
          },
        };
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
        return null;
      case 'getTransceivers':
        return {'transceivers': <Object>[]};
      case 'rtpSenderReplaceTrack':
        _trackOfSender[arguments['rtpSenderId']! as String] =
            arguments['trackId'] as String? ?? '';
        return null;
      case 'rtpSenderSetParameters':
        return {'result': true};
      case 'getStats':
        return {
          'stats': [
            {
              'id': '1',
              'type': 'media-source',
              'timestamp': 1.0,
              'values': {'audioLevel': loudness},
            },
          ],
        };
      case 'getUserMedia':
        final wanted = arguments['constraints']! as Map<Object?, Object?>;
        return await _capture(wanted['video'] is Map ? 'camera' : 'microphone');
      case 'getDisplayMedia':
        return await _capture('screen');
      case 'trackDispose':
        captured.remove(arguments['trackId']);
        return null;
      case 'peerConnectionDispose':
        closed.add(arguments['peerConnectionId']! as String);
        return null;
      case _:
        return null;
    }
  }
}
