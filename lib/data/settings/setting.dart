import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/settings/stored_value.dart';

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

enum PushMethod { google, unifiedPush, background }

/// How much the reader lets load by itself.
enum MediaLevel { off, safe, trustedSources, external }

enum CameraFacing { front, back }

/// Everything the reader can set. The settings page and its search are made
/// from this list.
enum Setting<T extends Object> implements StoredValue<T> {
  language<String>('', Language(), SettingGroup.language, 'locale translate'),
  awayMessage<String>('', Line(), SettingGroup.statusMessages, 'afk busy'),
  quitMessage<String>('', Line(), SettingGroup.statusMessages, 'leave bye'),
  showNotifications<bool>(
    false,
    Toggle(),
    SettingGroup.alerts,
    'push alert banner',
  ),
  pushMethod<PushMethod>(
    PushMethod.google,
    Choice(PushMethod.values),
    SettingGroup.alerts,
    'firebase fcm unifiedpush battery',
    needs: showNotifications,
    onlyOn: TargetPlatform.android,
  ),
  playSounds<bool>(true, Toggle(), SettingGroup.sounds, 'audio ring silent'),
  notificationSound<String>(
    '',
    Sound(),
    SettingGroup.sounds,
    'audio ringtone file',
    needs: playSounds,
  ),
  highlightMentions<bool>(
    true,
    Toggle(),
    SettingGroup.mentions,
    'ping nick highlight',
  ),
  mentionWords<List<String>>(
    [],
    Words(),
    SettingGroup.mentions,
    'keywords ping highlight',
  ),
  sendTyping<bool>(true, Toggle(), SettingGroup.chat, 'typing privacy'),
  renderMarkdown<bool>(false, Toggle(), SettingGroup.chat, 'format bold code'),
  showMotd<bool>(true, Toggle(), SettingGroup.chat, 'message of the day'),
  showEvents<bool>(true, Toggle(), SettingGroup.events, 'system noise'),
  showNickChanges<bool>(
    true,
    Toggle(),
    SettingGroup.events,
    'rename',
    needs: showEvents,
  ),
  showJoinsParts<bool>(
    true,
    Toggle(),
    SettingGroup.events,
    'enter leave',
    needs: showEvents,
  ),
  showQuits<bool>(
    true,
    Toggle(),
    SettingGroup.events,
    'disconnect leave',
    needs: showEvents,
  ),
  showKicks<bool>(
    true,
    Toggle(),
    SettingGroup.events,
    'remove ban',
    needs: showEvents,
  ),
  multilineInput<bool>(true, Toggle(), SettingGroup.input, 'newline enter'),
  newLineOnShiftEnter<bool>(
    true,
    Toggle(),
    SettingGroup.input,
    'keyboard newline',
    needs: multilineInput,
  ),
  splitWithoutMultiline<bool>(
    true,
    Toggle(),
    SettingGroup.input,
    'fallback single line',
    needs: multilineInput,
  ),
  ignoreList<List<String>>(
    ['HistServ!*@*'],
    Words(),
    SettingGroup.privacy,
    'block mute hide user',
  ),
  keepHistory<bool>(
    true,
    Toggle(),
    SettingGroup.history,
    'save messages offline storage',
  ),
  historyLimitMb<int>(
    500,
    Amount([100, 250, 500, 1000, 2000, 5000]),
    SettingGroup.history,
    'disk space storage size',
    needs: keepHistory,
  ),
  mediaLevel<MediaLevel>(
    MediaLevel.safe,
    Choice(MediaLevel.values),
    SettingGroup.media,
    'images videos previews privacy',
  ),
  cameraFacing<CameraFacing>(
    CameraFacing.front,
    Choice(CameraFacing.values),
    SettingGroup.camera,
    'video call selfie',
  ),
  echoCancellation<bool>(
    true,
    Toggle(),
    SettingGroup.callAudio,
    'microphone voice',
  ),
  noiseSuppression<bool>(
    true,
    Toggle(),
    SettingGroup.callAudio,
    'microphone voice background',
  ),
  autoGain<bool>(
    true,
    Toggle(),
    SettingGroup.callAudio,
    'microphone voice volume',
  ),
  operName<String>(
    '',
    Line(),
    SettingGroup.operator,
    'ircop admin',
    scope: ValueScope.server,
  ),
  operOnConnect<bool>(
    false,
    Toggle(),
    SettingGroup.operator,
    'ircop admin login',
    scope: ValueScope.server,
  ),
  muted<bool>(
    false,
    Toggle(),
    SettingGroup.alerts,
    'silence notifications',
    scope: ValueScope.chat,
  );

  new(
    this.initial,
    this.kind,
    this.group,
    this.searchWords, {
    this.scope = ValueScope.app,
    this.needs,
    this.onlyOn,
  });

  @override
  final T initial;
  @override
  final ValueKind<T> kind;
  @override
  final ValueScope scope;
  final SettingGroup group;

  /// More words that find this one, besides its label.
  final String searchWords;

  /// This one has no effect while that one is off.
  final Setting<bool>? needs;

  /// The only system that has this one, or null for all.
  final TargetPlatform? onlyOn;
}
