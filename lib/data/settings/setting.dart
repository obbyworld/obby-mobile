import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:obby_mobile/data/net/gate.dart' show MediaLevel;
import 'package:obby_mobile/data/settings/chat_state.dart';

/// Whether there is one value for the app, one for each server or one for each
/// chat. What is about the [link] is the same for a bouncer and its networks.
enum SettingScope { app, server, link, chat }

enum CameraFacing { front, back }

/// Everything the app remembers, besides secrets and messages.
///
/// The name on the disk is the name of the value here, so renaming one forgets
/// what the reader chose.
enum Setting<T extends Object> {
  /// How the app looks, or as the system does.
  theme<ThemeMode>(.system, options: ThemeMode.values),
  awayMessage<String>(''),
  quitMessage<String>(''),
  showNotifications<bool>(false),

  /// The app that brings a push, by its package. Empty before the reader first
  /// turned notifications on.
  pushCarrier<String>(''),

  /// Only on Android, which lets an app run on in the background for that.
  stayConnected<bool>(false),
  highlightMentions<bool>(true),

  /// The last answers from a notification that may have left, so that none goes
  /// out again.
  sentAnswers<List<String>>([]),

  /// The last ones that did not leave, so that none does later.
  heldAnswers<List<String>>([]),
  mentionWords<List<String>>([]),
  sendTyping<bool>(true),
  swipeToReply<bool>(false),
  renderMarkdown<bool>(true),
  showMotd<bool>(true),
  showEvents<bool>(true),
  showNickChanges<bool>(true),
  showJoinsParts<bool>(true),
  showQuits<bool>(true),
  showKicks<bool>(true),
  multilineInput<bool>(true),
  newLineOnShiftEnter<bool>(true),

  mediaLevel<MediaLevel>(.safe, options: MediaLevel.values),
  echoCancellation<bool>(true),
  noiseSuppression<bool>(true),
  autoGain<bool>(true),

  /// The camera a call used last.
  cameraFacing<CameraFacing>(.front, options: CameraFacing.values),

  /// Whom we hide, as `nick!user@host`.
  ignoreList<List<String>>(['HistServ!*@*']),
  keepHistory<bool>(true),
  historyLimitMb<int>(500, options: [100, 250, 500, 1000, 2000, 5000]),
  muted<bool>(false, scope: .chat),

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

  /// Machines besides the server's own that may see our address in a call.
  callRelays<List<String>>([], scope: .link),

  /// The reader agreed to calls without a relay, where the server learns the
  /// address of the phone in its own network.
  allowsDirectCalls<bool>(false, scope: .link),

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

  /// The reader chooses files for this chat in another app.
  picking<bool>(false, scope: .chat),

  /// Only for `Drafts`, which knows what may be saved.
  draft<Draft>(Draft(), scope: .chat),

  /// The messages whose files are on their way, also only for `Drafts`.
  outgoing<List<Draft>>([], scope: .chat);

  new(this.initial, {this.scope = SettingScope.app, this.options});

  final T initial;
  final SettingScope scope;

  /// The only values it can have, or null for any.
  final List<T>? options;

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
      List<Draft>() when json is List<Object?> => List<Draft>.unmodifiable(
        json.map(Draft.fromJson).nonNulls,
      ),
      ScrollPosition() => ScrollPosition.fromJson(json),
      Draft() => Draft.fromJson(json),
      _ => json,
    };
    return value is T && (options?.contains(value) ?? true) ? value : null;
  }
}
