import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/secrets/secret.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/servers.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/chat_saver.dart';
import 'package:obby_mobile/engine/connections.dart';
import 'package:obby_mobile/engine/link_problem.dart';
import 'package:obby_mobile/engine/session.dart';

SavingRules rulesWith({
  bool keepsHistory = true,
  List<String> ignored = const [],
  List<String> mentionWords = const [],
}) =>
    (keepsHistory: keepsHistory, ignored: ignored, mentionWords: mentionWords);

/// Draws frames as a phone does. `testWidgets` would stop the clock.
void drawFrames() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
}

/// The key store of a phone, which refuses while the phone is locked.
final class LockableKeyStore extends TestFlutterSecureStoragePlatform {
  new() : super({});

  bool isLocked = false;

  /// Holds back every answer.
  Completer<void>? opening;

  /// It then fails in a way that nobody expects.
  bool isBroken = false;

  /// Cannot be written, while everything else can.
  SecretKind? refused;

  /// The names we were asked for.
  final List<String> asked = [];

  Future<T> _ifOpen<T>(Future<T> Function() act) async {
    if (opening case final opening?) await opening.future;
    if (isBroken) throw StateError('broken');
    return isLocked ? throw PlatformException(code: 'locked') : await act();
  }

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) {
    asked.add(key);
    return _ifOpen(() => super.read(key: key, options: options));
  }

  @override
  Future<Map<String, String>> readAll({required Map<String, String> options}) =>
      _ifOpen(() => super.readAll(options: options));

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) => _ifOpen(
    () => key.contains('"${refused?.name}"')
        ? throw PlatformException(code: 'refused')
        : super.write(key: key, value: value, options: options),
  );

  @override
  Future<void> deleteAll({required Map<String, String> options}) =>
      _ifOpen(() => super.deleteAll(options: options));
}

/// All that a run of the app needs, in a folder of its own.
final class Phone {
  new _(this.folder, this.keyStore, this.secrets, this.disk, this.memory);

  static Future<Phone> start() async {
    final keyStore = LockableKeyStore();
    FlutterSecureStoragePlatform.instance = keyStore;
    final folder = Directory.systemTemp.createTempSync('phone');
    final phone = Phone._(
      folder,
      keyStore,
      await SecretStore.open(
        File('${folder.path}/secrets.json'),
        isFreshInstall: true,
      ),
      await HistoryStore.open(File('${folder.path}/history.db')),
      await HistoryStore.openInMemory(),
    );
    addTearDown(phone._stop);
    return phone;
  }

  final Directory folder;
  final LockableKeyStore keyStore;
  final SecretStore secrets;
  final HistoryStore disk;
  final HistoryStore memory;
  final StreamController<void> networkChanges = StreamController.broadcast();
  late ValueStore values = ValueStore.open(File('${folder.path}/values.json'));
  late Gate gate = Gate(cacheDirectory: Directory('${folder.path}/media'));
  Connections? _connections;

  /// Those of the last [connect].
  late Drafts drafts;

  void addServer(
    String id, {
    required int port,
    bool isSecure = false,
    String nick = 'ada',
    List<String> channels = const [],
  }) {
    T set<T extends Object>(Setting<T> setting, T value) =>
        values.of(setting, server: id).value = value;
    set(Setting.host, 'localhost');
    set(Setting.port, port);
    set(Setting.isSecure, isSecure);
    set(Setting.nick, nick);
    set(Setting.joinedChannels, channels);
    values.of(Setting.servers).value = [
      ...values.of(Setting.servers).value,
      id,
    ];
  }

  bool get keysAreChanging =>
      values.of(Setting.keysMark, server: 'one').value.isNotEmpty;

  Drafts openDrafts() =>
      Drafts.open(values, Directory('${folder.path}/attachments'));

  /// From now on no change of the settings can be written.
  void fillDisk() => _blocker.createSync();
  void emptyDisk() => _blocker.deleteSync();
  Directory get _blocker => Directory('${folder.path}/values.json.new');

  Future<void> savePassword(String server, String password) => secrets.save(
    secretOf(values, server, .accountPassword),
    Secret(password),
  );

  Future<Connections> connect() async => _connections = await Connections.start(
    values: values,
    secrets: secrets,
    drafts: drafts = openDrafts(),
    disk: disk,
    memory: memory,
    gate: gate,
    networkChanges: networkChanges.stream,
  );

  /// Ends the app.
  Future<void> disconnect() async {
    await _connections?.close();
    _connections = null;
  }

  /// Ends the app and starts it again with what is on the disk.
  Future<Connections> restart() async {
    await disconnect();
    await values.file.save();
    values = ValueStore.open(File('${folder.path}/values.json'));
    return await connect();
  }

  /// Whether any file of the app, such as the history, holds this text.
  bool hasOnDisk(String text) => folder
      .listSync(recursive: true)
      .whereType<File>()
      .any((file) => latin1.decode(file.readAsBytesSync()).contains(text));

  Future<void> _stop() async {
    await disconnect();
    await disk.closeForAll();
    await memory.closeForAll();
    await values.file.save();
    folder.deleteSync(recursive: true);
  }
}

extension SessionHelpers on Session {
  /// Waits for how far the chat with [nick] is encrypted.
  Future<TargetSummary> untilEncryption<T extends EncryptionState>(
    String nick,
  ) async {
    TargetSummary? find(List<TargetSummary> targets) => targets
        .where((it) => fold(it.name) == fold(nick) && it.encryption is T)
        .firstOrNull;
    return find(await targets.until((targets) => find(targets) != null))!;
  }

  /// Offers and accepts encryption, as both people have to.
  Future<void> encryptWith(Session other) async {
    final (we, they) = (state.value.me.nick, other.state.value.me.nick);
    send(CommandEncryption(nick: they, action: const EncryptionActionStart()));
    final offer = await other.untilEncryption<EncryptionStateOfferReceived>(we);
    other.send(
      CommandEncryption(
        nick: we,
        action: EncryptionActionAccept(safetyNumber: offer.safetyNumber!),
      ),
    );
    await untilEncryption<EncryptionStateEstablished>(they);
    await other.untilEncryption<EncryptionStateEstablished>(we);
  }

  /// Sends a text and says why it failed, or null when the server took it.
  Future<SendFailure?> say(String chat, String text) async {
    final id = Session.newId();
    final result = events
        .expand((events) => events)
        .firstWhere(
          (event) => switch (event) {
            ObbyEventSendConfirmed(id: final sent) ||
            ObbyEventSendFailed(id: final sent) => sent == id,
            _ => false,
          },
        );
    send(CommandSend(id: id, target: chat, text: text));
    return switch (await result) {
      ObbyEventSendFailed(:final reason) => reason,
      _ => null,
    };
  }

  /// Accepts the server's certificate, unless the system trusts it.
  Future<void> enter() async {
    await soon(
      () =>
          problem.value != null ||
          state.value.phase == ConnectionPhase.registered,
    );
    if (problem.value case final UntrustedCertificate refused) accept(refused);
    await untilRegistered();
  }

  Future<void> untilRegistered() =>
      state.until((state) => state.phase == ConnectionPhase.registered);

  Future<List<String>> texts(String chat) async => [
    for (final row in (await timelineOf(chat).newest()).messages)
      row.message.text,
  ];

  /// Waits until the saved history of a chat is right.
  Future<void> untilSaved(
    String chat,
    bool Function(List<String> texts) isRight,
  ) => _soon(() async => isRight(await texts(chat)));
}

extension Until<T> on ValueListenable<T> {
  Future<T> until(
    bool Function(T value) isRight, {
    Duration patience = const Duration(seconds: 25),
  }) async {
    await _soon(() async => isRight(value), patience);
    return value;
  }
}

Future<void> soon(bool Function() isRight) => _soon(() async => isRight());

Future<void> _soon(
  Future<bool> Function() isRight, [
  Duration patience = const Duration(seconds: 25),
]) async {
  final start = StackTrace.current;
  final waited = Stopwatch()..start();
  while (!await isRight()) {
    if (waited.elapsed > patience) {
      fail('never came\n$start');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
