import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';

typedef RawMessage = ({int timeMs, String msgid, String text});

/// A plain second opinion on what a server has, without our engine.
final class RawClient {
  new _(this._socket, this.nick);

  static Future<RawClient> connect(int port, String nick) async {
    final client = RawClient._(await Socket.connect('127.0.0.1', port), nick);
    client._socket.done.ignore();
    client._socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(client._onLine, onError: (Object _) {});
    client
      ..say('CAP REQ :batch message-tags server-time draft/chathistory')
      ..say('NICK $nick')
      ..say('USER $nick 0 * $nick')
      ..say('CAP END');
    await client.heard(' 001 ');
    return client;
  }

  final Socket _socket;
  final String nick;
  final List<String> _lines = [];

  void say(String line) => _socket.write('$line\r\n');

  void _onLine(String line) {
    if (line.startsWith('PING')) say(line.replaceFirst('PING', 'PONG'));
    _lines.add(line);
  }

  /// Waits for the last of so many lines with [part].
  Future<String> heard(String part, {int times = 1}) async {
    final waited = Stopwatch()..start();
    while (true) {
      final found = _lines.where((line) => line.contains(part));
      if (found.length >= times) return found.elementAt(times - 1);
      if (waited.elapsed > const Duration(seconds: 60)) {
        throw TimeoutException('$nick heard "$part" ${found.length} times');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// All messages the server keeps for [channel]. Between two pages Ergo can
  /// leave out what others wrote at the same moment, so one page has to do.
  Future<List<RawMessage>> historyOf(String channel, {int page = 500}) async {
    final all = <RawMessage>[];
    while (true) {
      _lines.clear();
      final range = all.isEmpty
          ? 'LATEST $channel *'
          : 'BEFORE $channel msgid=${all.first.msgid}';
      say('CHATHISTORY $range $page');
      final start = await heard(' BATCH +');
      final batch = start.split(' BATCH +').last.split(' ').first;
      await heard(' BATCH -$batch');
      final message = RegExp(
        // Ergo tells joins as messages of this name.
        '^@(?=[^ ]*batch=$batch)(?=[^ ]*time=([^; ]+))[^ ]*msgid=([^; ]+)[^ ]* '
        r':(?!HistServ)[^ ]+ PRIVMSG [^ ]+ :?(.*)$',
      );
      final messages = [
        for (final match in _lines.map(message.firstMatch).nonNulls)
          (
            timeMs: DateTime.parse(match[1]!).millisecondsSinceEpoch,
            msgid: match[2]!,
            text: match[3]!,
          ),
      ];
      // Messages of one millisecond can come with two pages.
      final older = messages.whereNot(all.contains).toList();
      if (older.isEmpty) return all;
      all.insertAll(0, older);
    }
  }

  Future<void> quit() async {
    say('QUIT');
    await _socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    _socket.destroy();
  }
}

/// Stands between us and a server, so a test can cut the link.
final class Cable {
  new _(this._server, this._target);

  static Future<Cable> to(int port) async {
    final cable = Cable._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      port,
    );
    cable._server.listen(cable._join);
    return cable;
  }

  final ServerSocket _server;
  final int _target;
  final List<({Socket near, Socket far})> _links = [];
  final Set<Socket> _lost = {};
  int joins = 0;

  int get port => _server.port;

  Future<void> _join(Socket near) async {
    joins++;
    final far = await Socket.connect('127.0.0.1', _target);
    _links.add((near: near, far: far));
    for (final (from, to) in [(near, far), (far, near)]) {
      to.done.ignore();
      from.listen(
        (bytes) => _lost.contains(near) ? null : to.add(bytes),
        onDone: () => _lost.contains(near) ? null : to.destroy(),
        onError: (Object _) {},
      );
    }
  }

  void cut() {
    for (final (:near, :far) in _links) {
      near.destroy();
      far.destroy();
    }
    _links.clear();
  }

  /// Cuts only our side, as a change of network does. The server keeps what it
  /// had until the test calls what this returns.
  void Function() lose() {
    final links = [..._links];
    _links.clear();
    for (final (:near, far: _) in links) {
      _lost.add(near);
      near.destroy();
    }
    return () {
      for (final (near: _, :far) in links) {
        far.destroy();
      }
    };
  }

  Future<void> remove() async {
    cut();
    await _server.close();
  }
}
