import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/net/gate.dart' show MediaLevel;
import 'package:obby_mobile/data/settings/chat_state.dart';

enum SettingGroup {
  language,
  statusMessages,
  alerts,
  sounds,
  mentions,
  chat,
  events,
  input,
  privacy,
  history,
  media,
  camera,
  callAudio,
  operator,
}

/// Whether there is one value for the app, one for each server or one for each
/// chat. What is about the [link] is the same for a bouncer and its networks.
enum SettingScope { app, server, link, chat }

enum PushMethod { google, unifiedPush, background }

enum CameraFacing { front, back }

/// Everything the app remembers, besides secrets and messages.
///
/// The name on the disk is the name of the value here, so renaming one forgets
/// what the reader chose. The settings page and its search are made from the
/// values with a [group].
enum Setting<T extends Object> {
  language<String>('', group: .language, searchWords: 'locale translate'),
  awayMessage<String>('', group: .statusMessages, searchWords: 'afk busy'),
  quitMessage<String>('', group: .statusMessages, searchWords: 'leave bye'),
  showNotifications<bool>(
    false,
    group: .alerts,
    searchWords: 'push alert banner',
  ),
  pushMethod<PushMethod>(
    PushMethod.google,
    group: .alerts,
    searchWords: 'firebase fcm unifiedpush battery',
    options: PushMethod.values,
    needs: showNotifications,
    onlyOn: TargetPlatform.android,
  ),
  playSounds<bool>(true, group: .sounds, searchWords: 'audio ring silent'),
  notificationSound<String>(
    '',
    group: .sounds,
    searchWords: 'audio ringtone file',
    needs: playSounds,
  ),
  highlightMentions<bool>(
    true,
    group: .mentions,
    searchWords: 'ping nick highlight',
  ),
  mentionWords<List<String>>(
    [],
    group: .mentions,
    searchWords: 'keywords ping highlight',
  ),
  sendTyping<bool>(true, group: .chat, searchWords: 'typing privacy'),
  swipeToReply<bool>(false, group: .chat, searchWords: 'gesture quote'),
  renderMarkdown<bool>(true, group: .chat, searchWords: 'format bold code'),
  showMotd<bool>(true, group: .chat, searchWords: 'message of the day'),
  showEvents<bool>(true, group: .events, searchWords: 'system noise'),
  showNickChanges<bool>(
    true,
    group: .events,
    searchWords: 'rename',
    needs: showEvents,
  ),
  showJoinsParts<bool>(
    true,
    group: .events,
    searchWords: 'enter leave',
    needs: showEvents,
  ),
  showQuits<bool>(
    true,
    group: .events,
    searchWords: 'disconnect leave',
    needs: showEvents,
  ),
  showKicks<bool>(
    true,
    group: .events,
    searchWords: 'remove ban',
    needs: showEvents,
  ),
  multilineInput<bool>(true, group: .input, searchWords: 'newline enter'),
  newLineOnShiftEnter<bool>(
    true,
    group: .input,
    searchWords: 'keyboard newline',
    needs: multilineInput,
  ),
  ignoreList<List<String>>(
    ['HistServ!*@*'],
    group: .privacy,
    searchWords: 'block mute hide user',
  ),
  keepHistory<bool>(
    true,
    group: .history,
    searchWords: 'save messages offline storage',
  ),
  historyLimitMb<int>(
    500,
    group: .history,
    searchWords: 'disk space storage size',
    options: [100, 250, 500, 1000, 2000, 5000],
    needs: keepHistory,
  ),
  mediaLevel<MediaLevel>(
    MediaLevel.safe,
    group: .media,
    searchWords: 'images videos previews privacy',
    options: MediaLevel.values,
  ),
  cameraFacing<CameraFacing>(
    CameraFacing.front,
    group: .camera,
    searchWords: 'video call selfie',
    options: CameraFacing.values,
  ),
  echoCancellation<bool>(
    true,
    group: .callAudio,
    searchWords: 'microphone voice',
  ),
  noiseSuppression<bool>(
    true,
    group: .callAudio,
    searchWords: 'microphone voice background',
  ),
  autoGain<bool>(
    true,
    group: .callAudio,
    searchWords: 'microphone voice volume',
  ),
  operName<String>(
    '',
    group: .operator,
    searchWords: 'ircop admin',
    scope: SettingScope.server,
  ),
  operOnConnect<bool>(
    false,
    group: .operator,
    searchWords: 'ircop admin login',
    scope: SettingScope.server,
  ),
  muted<bool>(
    false,
    group: .alerts,
    searchWords: 'silence notifications',
    scope: SettingScope.chat,
  ),

  /// The emoji picked last, newest first.
  recentEmojis<List<String>>([]),

  /// The skin tone from 1 to 5, or 0 for none.
  emojiTone<int>(0),

  /// The ids of the servers, in the reader's order.
  servers<List<String>>([]),
  openServer<String>(''),

  /// How wide the list beside an open chat is.
  listWidth<double>(0),

  serverName<String>('', scope: .server),
  host<String>('', scope: .link),
  port<int>(6697, scope: .link),
  isSecure<bool>(true, scope: .link),

  /// The path of a WebSocket, or empty for a plain connection.
  webSocketPath<String>('', scope: .link),

  /// The reader agreed to send everything to this server unencrypted.
  allowsPlainText<bool>(false, scope: .link),

  /// Only for `EncryptionKeys`: set while the stored keys may be out of date.
  keysMark<String>('', scope: .server),

  /// One exact certificate the reader accepted, with the address it is for.
  acceptedCertificate<String>('', scope: .link),

  /// This host wants encryption on that port, until that moment.
  stsHost<String>('', scope: .link),
  stsPort<int>(0, scope: .link),
  stsUntilMs<int>(0, scope: .link),

  /// How the server compared names and began the ones of channels, so that we
  /// find a saved chat before it answers.
  casemapping<String>('', scope: .server),
  channelPrefixes<String>('#&', scope: .server),
  nick<String>('', scope: .server),
  account<String>('', scope: .link),

  /// The login is a token of the provider below, and the server says which
  /// account it is for.
  usesToken<bool>(false, scope: .link),
  tokenIssuer<String>('', scope: .link),
  tokenClientId<String>('', scope: .link),
  tokenScopes<String>('openid', scope: .link),

  /// What the server calls the provider. Only a token that the server cannot
  /// read needs it.
  tokenProvider<String>('', scope: .link),

  /// The account that waits for the code the server sent by email.
  unverifiedAccount<String>('', scope: .server),
  realName<String>('', scope: .server),
  isEnabled<bool>(true, scope: .server),

  /// The bouncer that brings us to this network, or empty for any other server.
  bouncer<String>('', scope: .server),

  /// The bouncer's own id of this network, or empty for any other server.
  bouncerNetwork<String>('', scope: .server),

  /// An ARGB colour, or 0 for our own choice.
  accentColour<int>(0, scope: .server),
  dismissedStrips<List<String>>([], scope: .server),

  /// The address of the picture the server had last. It still has to pass the
  /// `Gate`.
  icon<String>('', scope: .server),

  /// Where the server keeps files, as it said last.
  fileHosts<List<String>>([], scope: .server),
  joinedChannels<List<String>>([], scope: .server),

  /// Order, folders and collapsed state of the channel list.
  channelTree<List<Object?>>([], scope: .server),
  pinnedChats<List<String>>([], scope: .server),
  showsPrivateChats<bool>(true, scope: .server),
  openChat<String>('', scope: .server),

  scrollPosition<ScrollPosition>(.newest, scope: .chat),

  /// The reader closed this private chat when its newest message was from this
  /// moment, or 0. A later message brings the chat back.
  closedAtMs<int>(0, scope: .chat),

  /// Only for `Drafts`, which knows what may be saved.
  draft<Draft>(Draft(), scope: .chat);

  new(
    this.initial, {
    this.scope = SettingScope.app,
    this.group,
    this.searchWords = '',
    this.options,
    this.needs,
    this.onlyOn,
  });

  final T initial;
  final SettingScope scope;

  /// Where its row is on the settings page, or null for a value without one.
  final SettingGroup? group;

  /// More words that find this one, besides its label.
  final String searchWords;

  /// The only values it can have, or null for any.
  final List<T>? options;

  /// This one has no effect while that one is off.
  final Setting<bool>? needs;

  /// The only system that has this one, or null for all.
  final TargetPlatform? onlyOn;

  /// Gives [use] this setting with its own type, where the caller may see it as
  /// a more general one.
  R typed<R>(R Function<S extends Object>(Setting<S> setting) use) => use(this);

  /// Returns null for anything this version cannot use.
  T? fromJson(Object? json) {
    final value = switch (initial) {
      Enum() =>
        options!.where((option) => (option as Enum).name == json).firstOrNull,
      List<String>() when json is List<Object?> => List<String>.unmodifiable(
        json.whereType<String>(),
      ),
      ScrollPosition() => ScrollPosition.fromJson(json),
      Draft() => Draft.fromJson(json),
      _ => json,
    };
    return value is T && (options?.contains(value) ?? true) ? value : null;
  }
}
