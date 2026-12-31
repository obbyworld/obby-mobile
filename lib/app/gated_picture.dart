import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/data/settings/media_rules.dart';
import 'package:provider/provider.dart';

/// The picture of a server, a channel or a person, or [fallback] when the
/// reader does not let [address] load, and until it has loaded.
class GatedPicture extends StatelessWidget {
  const new({
    required this.server,
    required this.address,
    required this.fallback,
    this.trustedOrigins,
    super.key,
  });

  /// The largest one is a server tile, on a screen with three pixels for one.
  static const _longestSide = 144;

  final String server;
  final String? address;
  final Widget fallback;

  /// The file hosts of the server, unless you give others.
  final List<String>? trustedOrigins;

  @override
  Widget build(BuildContext context) {
    final link = switch (address) {
      final address? => ChatLink.parse(
        address.replaceAll('{size}', '$_longestSide'),
      ),
      null => null,
    };
    if (link == null) return fallback;
    final Startup(:values, :gate) = context.read();
    return ListenableBuilder(
      listenable: gateRulesOf(values, server),
      builder: (context, _) {
        final rules = gateContextOf(
          values,
          server,
          trustedOrigins: trustedOrigins,
        );
        return switch (decide(link, MediaUse.avatar, rules)) {
          ShowLink() => fallback,
          LoadIt(:final url) => Image(
            image: GatedImage(url, gate: gate, longestSide: _longestSide),
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            gaplessPlayback: true,
            frameBuilder: (_, picture, frame, _) =>
                frame == null ? fallback : picture,
            errorBuilder: (_, _, _) => fallback,
          ),
        };
      },
    );
  }
}
