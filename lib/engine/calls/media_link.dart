import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/picture_size.dart';

/// A moving picture that someone sends, for a renderer.
typedef Picture = ({MediaStream stream, String trackId});

/// The plugin reports most failures as text, and some as they came.
bool isMediaFailure(Object error) =>
    error is String || error is PlatformException;

/// Our connection to the media server, from one `joined` to the end of that
/// call. It has a place for our microphone and our picture from the start, so
/// turning them on and off needs no new agreement with the server.
final class MediaLink {
  new _(this._connection, this._microphone, this._picture) {
    _connection
      ..onIceCandidate = (found) {
        onSignal?.call(
          VoiceSignalIce(
            cand: found.candidate!,
            mid: found.sdpMid,
            mlineidx: found.sdpMLineIndex,
          ),
        );
      }
      ..onConnectionState = (state) {
        switch (state) {
          case .RTCPeerConnectionStateConnected:
            onConnected?.call();
          case .RTCPeerConnectionStateDisconnected ||
              .RTCPeerConnectionStateFailed:
            onLost?.call();
          case .RTCPeerConnectionStateNew ||
              .RTCPeerConnectionStateConnecting ||
              .RTCPeerConnectionStateClosed:
        }
      }
      ..onAddStream = (_) => unawaited(
        // The connection may be over by then.
        _findPictures().onError((_, _) {}, test: isMediaFailure),
      );
  }

  static Future<MediaLink> open(TurnCredentials? relay) async {
    final connection = await createPeerConnection({
      'iceTransportPolicy': hasRelay(relay) ? 'relay' : 'all',
      'iceServers': [
        if (relay case TurnCredentials(
          :final urls,
          :final username,
          :final password,
        ))
          {'urls': urls, 'username': username, 'credential': password},
      ],
    });
    return MediaLink._(
      connection,
      await _addPlace(connection, .RTCRtpMediaTypeAudio),
      await _addPlace(connection, .RTCRtpMediaTypeVideo),
    );
  }

  static bool hasRelay(TurnCredentials? relay) =>
      relay?.urls.any((url) => url.toLowerCase().startsWith('turn')) ?? false;

  static Future<RTCRtpTransceiver> _addPlace(
    RTCPeerConnection connection,
    RTCRtpMediaType kind,
  ) async {
    final place = await connection.addTransceiver(
      kind: kind,
      init: RTCRtpTransceiverInit(
        direction: .SendRecv,
        // WebRTC records and sends for an active place, also without a track.
        sendEncodings: [RTCRtpEncoding(active: kind == .RTCRtpMediaTypeVideo)],
      ),
    );
    final known = await getRtpReceiverCapabilities(
      kind == .RTCRtpMediaTypeAudio ? 'audio' : 'video',
    );
    final codecs = known.codecs!;
    await place.setCodecPreferences([
      for (final used in _codecs)
        ...codecs.where((it) => it.mimeType.toLowerCase() == used),
    ]);
    return place;
  }

  /// The ones that everybody has, best first. IRC servers slow down whoever
  /// sends many lines, and each codec more makes our offers longer.
  static const _codecs = ['audio/opus', 'video/vp8', 'video/h264', 'video/rtx'];

  final RTCPeerConnection _connection;
  final RTCRtpTransceiver _microphone;
  final RTCRtpTransceiver _picture;

  void Function(VoiceSignal signal)? onSignal;
  void Function()? onConnected;
  void Function()? onLost;
  void Function(Map<String, Picture> pictures)? onPictures;

  /// Who sends in which part of the description.
  Map<String, String> _memberByMid = const {};
  Map<String, Picture> _pictures = const {};
  bool _awaitsAnswer = false;

  /// Whether the server answered an offer of ours yet.
  bool _isOfferTaken = false;

  Future<void> offer() async {
    await _takeOfferBack();
    final offer = await _connection.createOffer(_asWeAre);
    offer.sdp = _withoutExtensions(offer.sdp!, isOurs: true);
    await _connection.setLocalDescription(offer);
    _awaitsAnswer = true;
    onSignal?.call(VoiceSignalOffer(sdp: offer.sdp!));
  }

  /// Takes an offer of the server and answers it.
  Future<void> answer(VoiceSignalOffer offer) async {
    await _takeOfferBack();
    _noteMembers(offer.tracks);
    await _connection.setRemoteDescription(
      RTCSessionDescription(
        _withoutExtensions(offer.sdp, isOurs: _isOfferTaken),
        'offer',
      ),
    );
    final answer = await _connection.createAnswer(_asWeAre);
    // The server starts the encryption whenever it answers us, and WebRTC
    // refuses that later if we started it here.
    if (!_isOfferTaken) {
      answer.sdp = answer.sdp!.replaceAll('a=setup:active', 'a=setup:passive');
    }
    await _connection.setLocalDescription(answer);
    onSignal?.call(VoiceSignalAnswer(sdp: answer.sdp!));
    await _findPictures();
  }

  /// Takes the answer of the server to our offer.
  Future<void> accept(VoiceSignalAnswer answer) async {
    _awaitsAnswer = false;
    _noteMembers(answer.tracks);
    await _connection.setRemoteDescription(
      RTCSessionDescription(answer.sdp, 'answer'),
    );
    _isOfferTaken = true;
    await _findPictures();
  }

  Future<void> addCandidate(VoiceSignalIce found) => _connection.addCandidate(
    RTCIceCandidate(found.cand, found.mid, found.mlineidx),
  );

  /// Sends this track, or nothing at all.
  Future<void> send(RTCRtpMediaType kind, MediaStreamTrack? track) async {
    final isSound = kind == .RTCRtpMediaTypeAudio;
    final sender = (isSound ? _microphone : _picture).sender;
    await sender.replaceTrack(track);
    if (!isSound) return;
    final parameters = sender.parameters;
    parameters.encodings!.single.active = track != null;
    if (!await sender.setParameters(parameters)) {
      throw PlatformException(code: 'setParameters');
    }
  }

  Future<void> resizePicture(PictureSize size) {
    final sender = _picture.sender;
    final parameters = sender.parameters;
    parameters.encodings!.single
      ..scaleResolutionDownBy = size.scale
      ..maxBitrate = size.bitsPerSecond
      ..maxFramerate = size.framesPerSecond;
    return sender.setParameters(parameters);
  }

  Future<List<StatsReport>> statistics() => _connection.getStats();

  /// How loud our microphone is right now, from 0 to 1, and how many seconds of
  /// sound it has given us. Silence is sound too.
  Future<({num loudness, num length})> listen() async {
    final values = await _measure(_microphone);
    return (
      loudness: values['audioLevel'] as num? ?? 0,
      length: values['totalSamplesDuration'] as num? ?? 0,
    );
  }

  /// How many pictures our camera has given us, or null while we do not know.
  Future<num?> countPictures() async =>
      (await _measure(_picture))['frames'] as num?;

  Future<Map<Object?, Object?>> _measure(RTCRtpTransceiver place) async {
    final reports = await place.sender.getStats();
    final source = reports.firstWhereOrNull((it) => it.type == 'media-source');
    return source?.values ?? const {};
  }

  Future<void> close() {
    onSignal = null;
    onConnected = onLost = null;
    onPictures = null;
    return _connection.dispose();
  }

  /// The plugin would add places of its own for what we may receive.
  static const _asWeAre = <String, dynamic>{
    'mandatory': <String, dynamic>{},
    'optional': <Object>[],
  };

  /// The server passes the packets of everybody on with the numbers that their
  /// sender agreed on for the header extensions. We would take one for another
  /// and drop the packets, so we keep only the one that tells us how fast we
  /// may send. Its number has to be ours, since the server picks one that
  /// others use for something else.
  String _withoutExtensions(String sdp, {required bool isOurs}) =>
      const LineSplitter()
          .convert(sdp)
          .where(
            (line) =>
                !line.startsWith('a=extmap:') ||
                isOurs && line.contains('transport-wide-cc'),
          )
          .map((line) => '$line\r\n')
          .join();

  Future<void> _takeOfferBack() async {
    if (!_awaitsAnswer) return;
    _awaitsAnswer = false;
    await _connection.setLocalDescription(
      RTCSessionDescription('', 'rollback'),
    );
  }

  void _noteMembers(List<VoiceTrackHint>? tracks) {
    if (tracks == null) return;
    _memberByMid = {
      for (final track in tracks)
        if (track.mid case final mid? when mid.isNotEmpty) mid: track.member,
    };
  }

  /// We go through the places and not through what the plugin reports, since a
  /// place that someone left goes to the next one without a word.
  Future<void> _findPictures() async {
    final streams = _connection.getRemoteStreams().nonNulls;
    final found = <String, Picture>{};
    for (final place in await _connection.getTransceivers()) {
      final member = _memberByMid[place.mid];
      final track = place.receiver.track;
      if (member == null || track?.kind != 'video') continue;
      final stream = streams.firstWhereOrNull((it) => it.id == member);
      if (stream == null) continue;
      // Someone who sends two is seen in the last one.
      found[member] = (stream: stream, trackId: track!.id!);
    }
    if (const MapEquality<String, Picture>().equals(found, _pictures)) return;
    _pictures = found;
    onPictures?.call(found);
  }
}
