import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/features/media/viewer/copy_picture.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';

/// Says what came of giving a file to the system, when [done] has a text for
/// what worked.
void tellOf(
  BuildContext context,
  HandOver result, {
  required String failed,
  String? done,
}) {
  final note = switch (result) {
    HandOver.done => done,
    HandOver.notAllowed => L10n.of(context).mediaNoPhotoAccess,
    HandOver.failed => failed,
  };
  if (note == null) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(note), duration: const Duration(seconds: 2)),
  );
}

/// Shares and saves the picture or video at [url] once it is here, and copies a
/// picture. Give it a key of the file.
class MediaActions extends StatefulWidget {
  const new(
    this.url, {
    required this.name,
    required this.gate,
    required this.isPicture,
    super.key,
  });

  final TrustedUrl url;

  /// What its address calls the file.
  final String name;
  final Gate gate;
  final bool isPicture;

  @override
  State<MediaActions> createState() => _MediaActionsState();
}

class _MediaActionsState extends State<MediaActions> {
  GatedFile? _media;
  bool _isWaiting = true;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_wait());
  }

  @override
  void dispose() {
    if (_isWaiting) widget.gate.leave(widget.url);
    super.dispose();
  }

  Future<void> _wait() async {
    try {
      final file = await widget.gate
          .fetch(widget.url)
          .whenComplete(() => _isWaiting = false);
      // A picture without a size is none this device can open.
      if (mounted && (file.size != null || !widget.isPicture)) {
        setState(() => _media = file);
      }
    } on GateException {
      return;
    }
  }

  /// Gives the file to [action], and says what came of it when [done] has a
  /// text for that.
  Future<void> _handOver(
    Future<HandOver> Function(GatedFile media) action, {
    required String failed,
    String? done,
  }) async {
    if (_isBusy) return;
    _isBusy = true;
    final result = await action(_media!);
    _isBusy = false;
    if (mounted) tellOf(context, result, failed: failed, done: done);
  }

  void _save(L10n l10n) => unawaited(
    _handOver(
      (media) => saveToPhotos(media, widget.name),
      done: l10n.mediaSaved,
      failed: l10n.mediaNotSaved,
    ),
  );

  void _share(BuildContext button, L10n l10n) {
    final box = button.findRenderObject()! as RenderBox;
    final from = box.localToGlobal(Offset.zero) & box.size;
    unawaited(
      _handOver(
        (media) => shareFile(media, widget.name, from: from),
        failed: l10n.mediaFailed,
      ),
    );
  }

  Future<void> _copy(L10n l10n) async {
    final isSaid = await confirmsCopies();
    await _handOver(
      (picture) => copyPicture(picture, widget.gate.room),
      done: isSaid ? null : l10n.messageCopied,
      failed: l10n.mediaFailed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final isHere = _media != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.isPicture)
          IconButton(
            tooltip: l10n.messageCopy,
            icon: const Icon(Icons.copy_rounded),
            onPressed: isHere ? () => unawaited(_copy(l10n)) : null,
          ),
        Builder(
          builder: (button) => IconButton(
            tooltip: l10n.mediaShare,
            icon: const Icon(Icons.share_rounded),
            onPressed: isHere ? () => _share(button, l10n) : null,
          ),
        ),
        IconButton(
          tooltip: l10n.mediaSave,
          icon: const Icon(Icons.download_rounded),
          onPressed: isHere ? () => _save(l10n) : null,
        ),
      ],
    );
  }
}
