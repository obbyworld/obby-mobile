import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:obby_mobile/app/gated_picture.dart';
import 'package:obby_mobile/app/startup.dart';
import 'package:obby_mobile/features/profile/profile_page.dart';
import 'package:provider/provider.dart';

void editProfile(BuildContext context, String server) =>
    unawaited(context.push('/profile/${Uri.encodeComponent(server)}'));

/// The page where the reader edits their profile on [server].
class OwnProfile extends StatelessWidget {
  const new(this.server, {super.key});

  final String server;

  @override
  Widget build(BuildContext context) {
    final session = context.read<Startup>().connections?[server];
    if (session == null) return const SizedBox.shrink();
    return ProfilePage(
      session,
      pictureBuilder: (context, metadata, fallback) => GatedPicture(
        server: server,
        address: metadata['avatar'],
        fallback: fallback,
      ),
    );
  }
}
