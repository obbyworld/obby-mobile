import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/session.dart';

import '../../engine/connected_session.dart';

Bot _bot(String nick, BotStatus status, {bool fromConfig = false}) => Bot(
  nick: nick,
  id: nick,
  network: true,
  fromConfig: fromConfig,
  status: status,
  online: status == BotStatus.active,
  realname: 'The $nick bot',
  channels: const [],
  commands: const [],
);

/// A server with three bots, that does with them what an operator asks for.
final class Bots {
  new _();

  static Future<Bots> start(
    WidgetTester tester, {
    bool isOperator = true,
    bool isSecure = false,
  }) async {
    final all = Bots._();
    final (_, session) = (await tester.runAsync(
      () => connectedSession(
        tester,
        isSecure: isSecure,
        hasLink: true,
        modes: isOperator ? 'io' : 'i',
        bots: all._bots,
        onSend: all._answer,
      ),
    ))!;
    all.session = session;
    return all;
  }

  final List<Bot> _bots = [
    _bot('weather', .active, fromConfig: true),
    _bot('helper', .pending),
    _bot('dice', .suspended),
    _bot('former', .deleted),
  ];

  late final Session session;
  final List<Command> sent = [];
  SendFailure? refusal;

  List<(String, BotChange)> get changes => [
    for (final command in sent)
      if (command case CommandManageBot(:final nick, :final change))
        (nick, change),
  ];

  List<ObbyEvent> _answer(Command command) {
    final id = command.toJson()['id'] as int?;
    if (id == null) return const [];
    sent.add(command);
    if (refusal case final reason?) {
      return [ObbyEventSendFailed(id: id, reason: reason)];
    }
    return [
      if (command case CommandManageBot(:final nick, :final change))
        _change(nick, change),
      ObbyEventSendConfirmed(id: id),
    ];
  }

  ObbyEvent _change(String nick, BotChange change) {
    final place = _bots.indexWhere((bot) => bot.nick == nick);
    switch (change) {
      case .approve || .unsuspend:
        _bots[place] = _bot(nick, .active);
      case .suspend:
        _bots[place] = _bot(nick, .suspended);
      case .delete:
        _bots.removeAt(place);
    }
    return ObbyEventBotsChanged(nick: nick);
  }
}
