import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/test/test_flutter_secure_storage_platform.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart' hide Secret;
import 'package:obby_mobile/data/db/history_store.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_network.dart';
import 'package:obby_mobile/data/secrets/secret_store.dart';
import 'package:obby_mobile/data/settings/drafts.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/engine/worker_calls.dart';
import 'package:obby_mobile/features/chat/composer/composer.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:provider/provider.dart';

import '../../../../tool/demo/messages.dart';

const server = 'home';

ChatMessage messageOf(
  String sender,
  String text, {
  String? context,
  String? recipient,
  String? msgid = 'm1',
  bool own = false,
}) => ChatMessage(
  key: const MessageKey(timeMs: 1, seq: 1),
  msgid: msgid,
  sender: sender,
  kind: const MessageKindPrivmsg(),
  text: text,
  mentionsMe: false,
  ignored: false,
  tags: const {},
  historical: false,
  own: own,
  pushed: false,
  context: context,
  recipient: recipient,
  reactions: const {},
);

Member memberOf(String nick, {String? displayName}) => Member(
  person: Person(
    nick: nick,
    bot: false,
    operator: false,
    metadata: {'display-name': ?displayName},
  ),
  prefixes: '',
);

TargetSummary targetOf(
  String name, {
  int memberCount = 1,
  bool mayWrite = true,
  EncryptionState encryption = const EncryptionStateNone(),
}) => TargetSummary(
  name: name,
  isChannel: name.startsWith('#'),
  modes: const {},
  namedModes: const {},
  channelMetadata: const {},
  mayWrite: mayWrite,
  maySetTopic: .unknown,
  mayChangeModes: .no,
  mayInvite: .unknown,
  mayDeleteOthers: .no,
  memberCount: memberCount,
  unread: 0,
  mentions: 0,
  readMarker: const ReadMarkerNotTold(),
  typing: const [],
  encryption: encryption,
);

/// Has no room for a folder with our copies.
final class FullDisk extends IOOverrides {
  @override
  Directory getSystemTempDirectory() => Directory('/no/room');
}

/// A composer whose engine we play: we see its commands and say what the engine
/// knows.
final class ComposerFixture {
  new _(this._tester, this.values, this.drafts, this.session, this._calls);

  static Future<ComposerFixture> start(WidgetTester tester) async {
    final folder = Directory.systemTemp.createTempSync('composer');
    FlutterSecureStoragePlatform.instance = TestFlutterSecureStoragePlatform(
      {},
    );
    final (history, secrets) = (await tester.runAsync(
      () async => (
        await HistoryStore.openInMemory(),
        await SecretStore.open(
          File('${folder.path}/secrets.json'),
          isFreshInstall: true,
        ),
      ),
    ))!;
    final values = ValueStore.open(File('${folder.path}/values.json'));
    values.of(Setting.servers).value = [server];
    final drafts = Drafts.open(values, Directory('${folder.path}/attachments'));
    final gate = Gate(
      cacheDirectory: Directory('${folder.path}/media'),
      network: GateNetwork(
        lookup: (_) => throw const SocketException('no network here'),
      ),
    );
    final calls = <WorkerCall>[];
    late final ComposerFixture fixture;
    final session = Session(
      server,
      (call) {
        calls.add(call);
        fixture._answer(call);
      },
      values: values,
      secrets: secrets,
      drafts: drafts,
      disk: history,
      memory: history,
      gate: gate,
    );
    fixture = ComposerFixture._(tester, values, drafts, session, calls);
    addTearDown(
      () => tester.runAsync(() async {
        await history.closeForAll();
        folder.deleteSync(recursive: true);
      }),
    );
    await fixture.know();
    return fixture;
  }

  final WidgetTester _tester;
  final ValueStore values;
  final Drafts drafts;
  final Session session;
  final List<WorkerCall> _calls;
  final ValueNotifier<ChatMessage?> answering = ValueNotifier(null);
  final ValueNotifier<({String chat, String text})?> line = ValueNotifier(null);

  /// The chats that the composer opened.
  final List<String> opened = [];

  /// The people whose profile it opened.
  final List<String> lookedUp = [];

  late final Calls calls = Calls(values);

  /// How often it asked everything else to be quiet.
  int sounds = 0;

  /// How often it asked for a login.
  int logins = 0;

  late ClientState _state;
  late List<TargetSummary> _targets;
  List<Member> members = const [];

  /// Whether the engine lets a text to the shown chat reach the disk.
  bool isKept = true;

  /// What the composer told the engine.
  Iterable<Command> get commands =>
      _calls.whereType<Send>().map((call) => call.command);
  List<CommandSend> get sent => commands.whereType<CommandSend>().toList();
  List<String> get typing => [
    for (final command in commands.whereType<CommandSetTyping>())
      command.state.name,
  ];

  int? _engine;

  void _answer(WorkerCall call) {
    switch (call) {
      case SetUp(:final engine):
        _engine = engine;
      case Read<ClientState>(:final answer):
        answer.send(_state);
      case Read<List<TargetSummary>>(:final answer):
        answer.send(_targets);
      case Read<List<Member>>(:final answer):
        answer.send(members);
      case Read<bool>(:final answer):
        answer.send(isKept);
      case Read<String>(:final answer):
        answer.send(null);
      case _:
    }
  }

  /// Sets what the engine knows.
  Future<void> know({
    ConnectionPhase phase = ConnectionPhase.registered,
    bool canReply = true,
    List<String> commands = const [],
    List<Bot> bots = const [],
    List<Capability> caps = const [],
    Map<String, String?> isupport = const {},
    Map<String, String> metadata = const {},
    String? away,
    List<TargetSummary>? targets,
    List<String> fileHosts = const [],
    String? tokenHost,
    String? account,
    bool isCaughtUp = true,
  }) async {
    _state = ClientState(
      phase: phase,
      me: LocalUser(
        nick: 'ada',
        modes: '',
        metadata: metadata,
        away: away,
        account: account,
      ),
      caps: caps,
      confirmsCommands: false,
      extendedBans: const ExtendedBans(),
      can: Abilities(
        reply: canReply,
        react: false,
        unreact: false,
        delete: false,
      ),
      isupport: isupport,
      bouncerNetworks: const [],
      offeredModes: const [],
      commands: commands,
      bots: bots,
      services: Services(
        fileHost: tokenHost,
        openFileHosts: fileHosts,
        tokenServices: const {},
      ),
      watched: const [],
    );
    _targets = targets ?? [targetOf('#garden')];
    if (_engine == null) {
      session.setUp();
      while (_engine == null) {
        await hearFromEngine();
      }
    }
    session
      ..handle(
        LinkChanged(
          _engine!,
          isSecure: phase == .registered
              ? values.of(Setting.isSecure, server: server).value
              : null,
        ),
      )
      ..handle(KeysLoaded(_engine!))
      ..handle(
        Happened(_engine!, [if (isCaughtUp) const ObbyEventCaughtUp(atMs: 1)]),
      );
    await hearFromEngine();
  }

  Future<void> set<T extends Object>(
    Setting<T> setting,
    T value, {
    String? server,
    String? chat,
  }) {
    values.of(setting, server: server, chat: chat).value = value;
    return hearFromEngine();
  }

  /// Attaches files with these names and contents.
  Future<void> attach(
    Map<String, List<int>> files, {
    String to = '#garden',
  }) async {
    startAttaching(files, to: to);
    await finishAttaching(to: to);
  }

  Future<void> finishAttaching({String to = '#garden'}) async {
    while (session.outbox.preparingFor(to) > 0) {
      await hearFromEngine();
    }
    await hearFromEngine();
  }

  void startAttaching(Map<String, List<int>> files, {String to = '#garden'}) {
    final folder = Directory.systemTemp.createTempSync('picked');
    addTearDown(() => folder.deleteSync(recursive: true));
    unawaited(
      session.outbox.attach(to, [
        for (final MapEntry(key: name, value: content) in files.entries)
          (
            file: File('${folder.path}/$name')..writeAsBytesSync(content),
            name: null,
          ),
      ]),
    );
  }

  /// Waits until every message with files is out, or a draft again.
  Future<void> finishUploads() async {
    while (session.outbox.to('#garden').isNotEmpty) {
      await hearFromEngine();
    }
  }

  /// The answers of the engine come from outside of the test's own clock.
  Future<void> hearFromEngine() async {
    for (var i = 0; i < 3; i++) {
      await _tester.pump();
      await _tester.runAsync(() => Future<void>.delayed(.zero));
    }
    await _tester.pump();
  }

  Future<void> tell(ObbyEvent event) async {
    session.handle(Happened(_engine!, [event]));
    await hearFromEngine();
  }

  Future<void> rename(String from, String to) => tell(
    ObbyEventModelChanged(
      change: ModelChangeNickChanged(from: from, to: to),
    ),
  );

  Future<void> renameChannel(String from, String to) {
    _targets = [targetOf(to)];
    return tell(
      ObbyEventModelChanged(
        change: ModelChangeChannelRenamed(from: from, to: to),
      ),
    );
  }

  Future<void> show({
    String chat = '#garden',
    Size size = const Size(360, 640),
    double keyboard = 0,
    double textScale = 1,
    Brightness brightness = Brightness.dark,
    TextDirection direction = TextDirection.ltr,
    Widget messages = const SizedBox(),
  }) async {
    _tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(_tester.view.reset);
    await _tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider.value(value: values),
          Provider.value(value: drafts),
          Provider.value(value: calls),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: obbyTheme(brightness),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          builder: (context, child) => MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            maxScaleFactor: textScale,
            child: Directionality(textDirection: direction, child: child!),
          ),
          home: Scaffold(
            resizeToAvoidBottomInset: false,
            body: Padding(
              padding: EdgeInsets.only(bottom: keyboard),
              child: LayoutBuilder(
                builder: (context, constraints) => Column(
                  children: [
                    Expanded(child: messages),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: constraints.maxHeight,
                      ),
                      child: Composer(
                        key: ValueKey(chat),
                        session: session,
                        chat: chat,
                        answering: answering,
                        line: line,
                        quote: (message) =>
                            ReplyQuote(message, demoScope(), onTap: () {}),
                        onOpen: opened.add,
                        onPerson: lookedUp.add,
                        onLogin: () => logins++,
                        onSound: () => sounds++,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _tester.pump();
  }

  /// Leaves the chat, as a reader who opens another one.
  Future<void> leave() => _tester.pumpWidget(const SizedBox());

  Finder get field => find.byType(TextField);
  Finder get sendButton => find.byTooltip('Send message');
  TextEditingController get _controller =>
      _tester.widget<TextField>(field).controller!;
  String get text => _controller.text;
  TextEditingValue get value => _controller.value;

  Future<void> focus() async {
    await _tester.tap(field);
    await _tester.pump();
  }

  /// The message a system keyboard sends after each change.
  Future<void> keyboardSays(
    String text, {
    int? caret,
    TextRange composing = TextRange.empty,
  }) async {
    _tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret ?? text.length),
        composing: composing,
      ),
    );
    await _tester.pump();
  }
}
