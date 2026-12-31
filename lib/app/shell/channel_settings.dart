import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/features/members/channel_settings/channel_settings_page.dart';
import 'package:provider/provider.dart';

void openChannelSettings(
  BuildContext context,
  String server,
  String channel,
) => unawaited(
  context.push(
    '/channel/${Uri.encodeComponent(server)}/${Uri.encodeComponent(channel)}',
  ),
);

/// The page with the settings of [channel] on [server].
class ChannelSettings extends StatelessWidget {
  const new(this.server, this.channel, {super.key});

  final String server;
  final String channel;

  @override
  Widget build(BuildContext context) {
    final session = context.read<Startup>().connections?[server];
    if (session == null) return const SizedBox.shrink();
    return ChannelSettingsPage(
      session,
      channel,
      pictureBuilder: (context, metadata, fallback) => GatedPicture(
        server: server,
        address: metadata['avatar'],
        fallback: fallback,
      ),
    );
  }
}
