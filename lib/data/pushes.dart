import 'dart:convert';

import 'package:flutter/services.dart';

/// A line that a server pushed to us.
typedef Pushed = ({String server, String line});

/// Hands every push to [act], also those from before now. The phone stays awake
/// until that is done.
void onPush(Future<void> Function(Pushed pushed) act) =>
    const OptionalMethodChannel('world.obby.mobile/push')
        .setMethodCallHandler((call) async {
          // Only a server that has our key can have written what we decrypted.
          if (call.arguments case {
            'server': final String server,
            'content': final Uint8List content,
            'isDecrypted': true,
          }) {
            final line = utf8.decode(content, allowMalformed: true);
            await act((server: server, line: line));
          }
        });
