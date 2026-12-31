import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/features/media/viewer/copy_picture.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Copies, shares and saves the picture at [url] once it is here. Give it a key
/// of the picture.
class PictureActions extends StatefulWidget {
  const new(this.url, {required this.name, required this.gate, super.key});

  final TrustedUrl url;

  /// What its address calls the file.
  final String name;
  final Gate gate;

  @override
  State<PictureActions> createState() => _PictureActionsState();
}

class _PictureActionsState extends State<PictureActions> {
  GatedFile? _picture;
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
      // One without a size is no picture this device can open.
      if (mounted && file.size != null) setState(() => _picture = file);
    } on GateException {
      return;
    }
  }

  /// Gives the picture to [action], and says what came of it when [done] has a
  /// text for that.
  Future<void> _handOver(
    Future<HandOver> Function(GatedFile picture) action, {
    required String failed,
    String? done,
  }) async {
    if (_isBusy) return;
    _isBusy = true;
    final noAccess = L10n.of(context).mediaNoPhotoAccess;
    final note = switch (await action(_picture!)) {
      HandOver.done => done,
      HandOver.notAllowed => noAccess,
      HandOver.failed => failed,
    };
    _isBusy = false;
    if (note == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(note), duration: const Duration(seconds: 2)),
    );
  }

  void _save(L10n l10n) => unawaited(
    _handOver(
      (picture) => savePicture(picture, widget.name),
      done: l10n.mediaSaved,
      failed: l10n.mediaNotSaved,
    ),
  );

  void _share(BuildContext button, L10n l10n) {
    final box = button.findRenderObject()! as RenderBox;
    final from = box.localToGlobal(Offset.zero) & box.size;
    unawaited(
      _handOver(
        (picture) => sharePicture(picture, widget.name, from: from),
        failed: l10n.mediaFailed,
      ),
    );
  }

  void _copy(L10n l10n) => unawaited(
    _handOver(
      (picture) => copyPicture(picture, widget.gate.room),
      done: l10n.messageCopied,
      failed: l10n.mediaFailed,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final isHere = _picture != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.messageCopy,
          icon: const Icon(Icons.copy_rounded),
          onPressed: isHere ? () => _copy(l10n) : null,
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
