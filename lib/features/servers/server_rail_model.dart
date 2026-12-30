import 'package:flutter/widgets.dart';
import 'package:obby_client/types.dart';

/// Builds the picture of the server [id]. [fallback] is what to show without
/// one, or until it has loaded.
typedef ServerPictureBuilder = Widget Function(
  BuildContext context,
  String id,
  Widget fallback,
);

@immutable
sealed class RailEntry {
  const new();

  String get id;
  String get name;
}

final class ServerEntry extends RailEntry {
  const new({
    required this.id,
    required this.name,
    required this.phase,
    this.isOff = false,
    this.unread = 0,
    this.mentions = 0,
    this.hasAlert = false,
  });

  @override
  final String id;
  @override
  final String name;
  final ConnectionPhase phase;

  /// The reader turned the server off.
  final bool isOff;
  final int unread;
  final int mentions;

  /// The server reported a problem in its notices.
  final bool hasAlert;
}

/// A bouncer and the networks behind it, which move together.
final class BouncerEntry extends RailEntry {
  const new({required this.control, required this.networks, this.accent});

  final ServerEntry control;
  final List<ServerEntry> networks;
  final Color? accent;

  @override
  String get id => 'bouncer:${control.id}';

  @override
  String get name => control.name;
}
