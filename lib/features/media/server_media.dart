import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/settings/media_rules.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// A file that may load, and how often the reader asked for it.
typedef AllowedMedia = ({TrustedUrl url, int tries});

/// Decides what the chats of one server show, and tells when that changes.
final class ServerMedia extends ChangeNotifier {
  new(this._values, this.gate, this.server)
    : _rules = Listenable.merge([
        gateRulesOf(_values, server),
        _values.of(Setting.keepHistory),
      ]),
      _context = gateContextOf(_values, server) {
    _rules.addListener(_onRules);
  }

  final ValueStore _values;
  final Gate gate;
  final String server;
  final Listenable _rules;
  GateContext _context;

  void _onRules() {
    _context = gateContextOf(_values, server);
    notifyListeners();
  }

  @override
  void dispose() {
    _rules.removeListener(_onRules);
    super.dispose();
  }

  /// The chats that show their links only.
  Set<CaseFolded> get encrypted => _encrypted;
  Set<CaseFolded> _encrypted = const {};
  set encrypted(Set<CaseFolded> chats) {
    if (setEquals(chats, _encrypted)) return;
    _encrypted = chats;
    notifyListeners();
  }

  bool get keepsHistory => _values.of(Setting.keepHistory).value;

  GateContext? _contextIn(CaseFolded chat) => _encrypted.contains(chat)
      ? null
      : keepsHistory
      ? _context
      : _context.untilClosed(chat);

  /// Deletes what [chat] may not leave behind. The reader closed it.
  void close(CaseFolded chat) {
    if (!keepsHistory) _asked.removeWhere((it, _) => it.chat == chat);
    unawaited(gate.forgetChat(server, chat));
  }

  /// What the reader asked for, by the address in the message. A redirect can
  /// have led us to another link.
  final _asked =
      <({CaseFolded chat, String address}), ({ChatLink link, int tries})>{};

  /// What [link] in [chat] shows or plays, or null when it stays a link.
  AllowedMedia? mediaAt(CaseFolded chat, ChatLink link) {
    final asked = _asked[(chat: chat, address: link.address)];
    final context = _contextIn(chat);
    if (context == null) return null;
    final decision = asked == null
        ? decide(link, _useOf(link), context)
        : allowOnce(asked.link, _useOf(link), context);
    return switch (decision) {
      LoadIt(:final url) => (url: url, tries: asked?.tries ?? 0),
      ShowLink() => null,
    };
  }

  /// Shows what is at [link] in [chat] from now on, because the reader
  /// wants that. Null when we never contact this address. [movedTo] is where it
  /// leads.
  VoidCallback? loaderOf(CaseFolded chat, ChatLink link, {ChatLink? movedTo}) {
    final context = _contextIn(chat);
    if (context == null) return null;
    final target = movedTo ?? link;
    final key = (chat: chat, address: link.address);
    return switch (allowOnce(target, _useOf(link), context)) {
      LoadIt(:final url) => () {
        _asked[key] = (link: target, tries: (_asked[key]?.tries ?? 0) + 1);
        gate.askAgain(url);
        notifyListeners();
      },
      ShowLink() => null,
    };
  }

  static MediaUse _useOf(ChatLink link) => switch (link) {
    WebLink(namedKind: .audio || .video) => MediaUse.media,
    _ => MediaUse.picture,
  };

  TrustedUrl? previewImageAt(CaseFolded chat, String address) =>
      _allowed(address, MediaUse.previewImage, _contextIn(chat));

  static TrustedUrl? _allowed(
    String address,
    MediaUse use,
    GateContext? context,
  ) {
    final link = ChatLink.parse(address);
    if (link == null || context == null) return null;
    return switch (decide(link, use, context)) {
      LoadIt(:final url) => url,
      ShowLink() => null,
    };
  }

  String? _networkPack;
  Map<CaseFolded, String> _chatPacks = const {};

  /// The emoji of each pack we have, by the address of the pack.
  final _packs = <String, Map<String, String>>{};

  /// Sets where the emoji of the network and of each chat are listed. Without a
  /// [network] we keep the last one, since it is unknown while offline.
  void usePacks({
    required String? network,
    required Map<CaseFolded, String> chats,
  }) {
    final networkPack = network ?? _networkPack;
    if (networkPack == _networkPack && mapEquals(chats, _chatPacks)) return;
    _networkPack = networkPack;
    _chatPacks = chats;
    notifyListeners();
  }

  /// The emoji [name] in [chat], or null while no pack we have knows it.
  TrustedUrl? emojiAt(CaseFolded chat, String name) {
    if (_encrypted.contains(chat)) return null;
    for (final address in [?_chatPacks[chat], ?_networkPack]) {
      final pack = _allowed(address, MediaUse.emojiPack, _context);
      if (pack == null) continue;
      final known = _packs[address];
      if (known == null) {
        unawaited(_loadPack(address, pack));
      } else if (known[name] case final reference?) {
        return switch (decideEmojiImage(reference, pack, _context)) {
          LoadIt(:final url) => url,
          ShowLink() => null,
        };
      }
    }
    return null;
  }

  final _askedFor = <String, DateTime>{};
  static const _waitToAskAgain = Duration(minutes: 1);

  Future<void> _loadPack(String address, TrustedUrl url) async {
    final now = DateTime.now();
    final last = _askedFor[address];
    if (last != null && now.difference(last) < _waitToAskAgain) return;
    _askedFor[address] = now;
    try {
      final file = await gate.fetch(url);
      _packs[address] = _emojiIn(
        jsonDecode(utf8.decode(await file.readBytes())),
      );
      if (hasListeners) notifyListeners();
    } on GateException {
      return;
    } on FormatException {
      return;
    } on FileSystemException {
      return;
    }
  }

  /// A file holds one pack or several, and the first one that has a name wins.
  static Map<String, String> _emojiIn(Object? json) => {
    for (final pack in (json is List ? json : [json]).reversed)
      if (pack case {'emoji': final Map<String, dynamic> emoji})
        for (final MapEntry(key: name, :value) in emoji.entries)
          if (value case {'url': final String url}) name: url,
  };
}
