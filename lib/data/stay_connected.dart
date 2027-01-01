import 'package:flutter/services.dart';

const _channel = OptionalMethodChannel('world.obby.mobile/stay');

/// Keeps the app running in the background, with a notification that
/// says [text].
Future<void> stayConnected(String text) => _channel.invokeMethod('stay', text);

Future<void> stopStaying() => _channel.invokeMethod('leave');

/// Runs [act] when the system keeps us running, which can start the app after
/// the phone restarted.
void onStay(Future<void> Function() act) =>
    _channel.setMethodCallHandler((_) => act());
