import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/media_link.dart';

/// What the call screen shows of one person.
typedef Caller = ({
  CaseFolded id,
  String nick,
  bool isMe,

  /// Whether they may talk, which a viewer of a stream may not.
  bool isPublisher,

  /// Null while nobody has told us.
  OnOff? mic,
  bool isSpeaking,
  bool isHandUp,
  Picture? picture,

  /// The picture is their screen, so all of it counts.
  bool isScreen,
});

/// Everybody the server lists, and always the reader, who comes last.
List<Caller> callersOf(Call call) {
  final state = call.session.state.value;
  final me = call.session.fold(state.me.nick);
  final people = state.call?.participants ?? const {};
  return [
    for (final MapEntry(key: id, value: person) in people.entries)
      if (id != me) _callerOf(id, person, call.pictures.value[id]),
    _ownCaller(me, call, people[me]),
  ];
}

Caller _callerOf(CaseFolded id, VoiceParticipant person, Picture? picture) {
  final VoiceParticipant(:nick, :role, :mic, :video, :screen) = person;
  final isSpeaking = person.speaking == .on;
  final sendsPicture =
      video == .on || screen == .on || video == null && screen == null;
  return (
    id: id,
    nick: nick,
    isMe: false,
    isPublisher: role != .viewer,
    mic: mic ?? (isSpeaking ? .on : null),
    isSpeaking: isSpeaking,
    isHandUp: person.hand == .on,
    picture: sendsPicture ? picture : null,
    isScreen: screen == .on,
  );
}

/// What we send is known here, whatever the server says of it.
Caller _ownCaller(CaseFolded id, Call call, VoiceParticipant? person) {
  final isOn = call.sound.now.value.state == .on;
  final (:source, :state, :stream) = call.picture.now.value;
  return (
    id: id,
    nick: call.session.state.value.me.nick,
    isMe: true,
    isPublisher: call.isPublisher.value,
    mic: isOn ? .on : .off,
    isSpeaking: isOn && person?.speaking == .on,
    isHandUp: person?.hand == .on,
    // Our own screen would show itself in itself without an end.
    picture: stream == null || state == .taken || source == .screen
        ? null
        : (stream: stream, trackId: stream.getTracks().single.id!),
    isScreen: source == .screen && state == .on,
  );
}
