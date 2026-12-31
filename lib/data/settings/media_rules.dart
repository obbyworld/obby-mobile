import 'package:flutter/foundation.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';

/// What the reader lets the content of [server] load. Its file hosts are the
/// [trustedOrigins], unless you give others.
GateContext gateContextOf(
  ValueStore values,
  String server, {
  List<String>? trustedOrigins,
}) => GateContext(
  server: server,
  level: values.of(Setting.mediaLevel).value,
  trustedOrigins:
      trustedOrigins ?? values.of(Setting.fileHosts, server: server).value,
  typedHost: values.of(Setting.host, server: server).value,
);

/// Tells when [gateContextOf] gives another answer.
Listenable gateRulesOf(ValueStore values, String server) => Listenable.merge([
  values.of(Setting.mediaLevel),
  values.of(Setting.fileHosts, server: server),
  values.of(Setting.host, server: server),
]);
