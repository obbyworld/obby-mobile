import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What Flutter cannot ask of the phone itself, where [hasPrivacyChannel].
const privacyChannel = MethodChannel('world.obby.mobile/privacy');

/// Only Android and iOS answer.
bool get hasPrivacyChannel => switch (defaultTargetPlatform) {
  .android || .iOS => true,
  .fuchsia || .linux || .macOS || .windows => false,
};

/// Whether the system itself tells the reader that something was copied.
Future<bool> confirmsCopies() async =>
    await OptionalMethodChannel(privacyChannel.name)
        .invokeMethod<bool>('confirmsCopies') ??
    false;
