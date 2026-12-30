import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';

/// A server of the public list.
@immutable
final class PublicServer {
  const new({
    required this.name,
    required this.link,
    this.description = '',
    this.users,
    this.channels,
    this.icon,
  });

  /// Null for an entry we cannot use. An icon has to lie beside the list, at
  /// [base].
  static PublicServer? fromJson(Object? json, {required Uri base}) {
    if (json case {'name': final String name, 'ircs': final String address}
        when shownName(name).isNotEmpty) {
      final link = ChatLink.parse(address);
      if (link is! ServerLink || !link.isSecure) return null;
      return PublicServer(
        name: shownName(name),
        link: link,
        description: switch (json['description']) {
          final String text => shownName(text),
          _ => '',
        },
        users: _count(json['users']),
        channels: _count(json['channels']),
        icon: _iconAt(base, json['icon']),
      );
    }
    return null;
  }

  static int? _count(Object? json) => json is int && json >= 0 ? json : null;

  static String? _iconAt(Uri base, Object? path) {
    final relative = path is String ? Uri.tryParse(path) : null;
    if (relative == null) return null;
    final icon = '${base.resolveUri(relative)}';
    return icon.startsWith('$base') ? icon : null;
  }

  final String name;
  final String description;
  final ServerLink link;
  final int? users;
  final int? channels;
  final String? icon;
}

/// The public list of servers, which we load when the reader opens it.
final class PublicServers extends ChangeNotifier {
  new(this._gate, {String address = _repository}) : base = Uri.parse(address);

  static const _repository =
      'https://raw.githubusercontent.com/obbyworld/server-list/refs/heads/main/';
  static const _owner = 'public servers';

  final Gate _gate;
  final Uri base;

  /// Null until they are here.
  List<PublicServer>? get servers => _servers;
  List<PublicServer>? _servers;

  bool get hasFailed => _hasFailed;
  bool _hasFailed = false;
  bool _isLoading = false;

  Future<void> load() async {
    if (_isLoading) return;
    _isLoading = true;
    try {
      // The gate keeps every file it has, and an old list is of no use.
      await _gate.forgetServer(_owner);
      _hasFailed = false;
      notifyListeners();
      final list = ChatLink.parse('${base.resolve('servers.json')}')!;
      final context = GateContext(
        server: _owner,
        level: MediaLevel.safe,
        trustedOrigins: ['$base'],
      );
      final file = switch (allowOnce(list, MediaUse.serverList, context)) {
        LoadIt(:final url) => await _gate.fetch(url),
        ShowLink() => throw const GateException(GateFailure.refusedAddress),
      };
      final json = jsonDecode(utf8.decode(await file.readBytes()));
      if (json is! List<Object?>) throw const FormatException();
      _servers = [
        for (final entry in json) ?PublicServer.fromJson(entry, base: base),
      ];
    } on GateException {
      _hasFailed = true;
    } on FormatException {
      _hasFailed = true;
    } on FileSystemException {
      _hasFailed = true;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
