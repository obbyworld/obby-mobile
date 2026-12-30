import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gated_image.dart';
import 'package:obby_mobile/data/settings/setting.dart';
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
    final startup = context.read<Startup>();
    final level = startup.values.of(Setting.mediaLevel);
    final fileHosts = startup.values.of(Setting.fileHosts, server: server);
    return ListenableBuilder(
      listenable: Listenable.merge([level, fileHosts]),
      builder: (context, _) {
        final context = GateContext(
          server: server,
          level: level.value,
          trustedOrigins: trustedOrigins ?? fileHosts.value,
          typedHost: startup.values.of(Setting.host, server: server).value,
        );
        return switch (decide(link, MediaUse.avatar, context)) {
          ShowLink() => fallback,
          LoadIt(:final url) => Image(
            image: GatedImage(
              url,
              gate: startup.gate,
              longestSide: _longestSide,
            ),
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
