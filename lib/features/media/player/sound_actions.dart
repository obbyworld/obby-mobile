import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:obby_mobile/features/media/viewer/media_actions.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';

/// Shares and saves [sound], which loads first when it is not here.
List<RowAction> soundActions(
  BuildContext context,
  LinkedMedia sound,
  Gate gate,
) {
  final l10n = L10n.of(context);
  final LinkedMedia(:link, :allowed) = sound;

  Future<void> handOver(
    Future<HandOver> Function(GatedFile file) action, {
    required String failed,
    String? done,
  }) async {
    gate.askAgain(allowed.url);
    HandOver result;
    try {
      result = await action(await gate.fetch(allowed.url));
    } on GateException {
      result = HandOver.failed;
    }
    if (context.mounted) tellOf(context, result, failed: failed, done: done);
  }

  void share() {
    final page = context.findRenderObject()! as RenderBox;
    // A tablet points at where the menu was.
    final end = page.localToGlobal(page.size.bottomCenter(Offset.zero));
    unawaited(
      handOver(
        (file) => shareFile(
          file,
          link.fileName,
          from: end.translate(-1, -2) & const Size(2, 2),
        ),
        failed: l10n.mediaFailed,
      ),
    );
  }

  return [
    RowAction(
      label: l10n.mediaShare,
      icon: Icons.share_rounded,
      onPressed: share,
    ),
    if (hasDownloads)
      RowAction(
        label: l10n.mediaSave,
        icon: Icons.download_rounded,
        onPressed: () => unawaited(
          handOver(
            (file) => saveToDownloads(file, link.fileName),
            done: l10n.mediaSaved,
            failed: l10n.mediaNotSaved,
          ),
        ),
      ),
  ];
}
