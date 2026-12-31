import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/features/media/player/player_controls.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/features/media/viewer/media_actions.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The box of an encrypted file, with its name and what the reader can do.
class _FileBox extends StatelessWidget {
  const new(this.file, {this.note, this.trailing = const [], this.below});

  final EncryptedFile file;

  /// What went wrong.
  final String? note;
  final List<Widget> trailing;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Material(
        color: colors.pane,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                spacing: 12,
                children: [
                  Icon(switch (kindOf(file)) {
                    .image => Icons.image_outlined,
                    .audio => Icons.audiotrack_rounded,
                    .video => Icons.movie_outlined,
                    .document || .data => Icons.insert_drive_file_outlined,
                  }, color: colors.muted),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shownName(file.name),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodyMedium,
                          ),
                          if (note case final note?)
                            Text(note, style: text.bodySmall),
                        ],
                      ),
                    ),
                  ),
                  if (trailing.isNotEmpty)
                    Row(mainAxisSize: MainAxisSize.min, children: trailing),
                ],
              ),
              ?below,
            ],
          ),
        ),
      ),
    );
  }
}

/// An encrypted file at an address that nothing loads from by itself. Without
/// [onLoad] we never contact it.
class FileElsewhere extends StatelessWidget {
  const new(this.file, this.link, {required this.onLoad, super.key});

  final EncryptedFile file;
  final ChatLink? link;
  final VoidCallback? onLoad;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return _FileBox(
      file,
      note: onLoad == null ? l10n.mediaFileNotLoaded : null,
      below: switch ((link, onLoad)) {
        (WebLink(:final host), final onLoad?) => TextButton(
          style: TextButton.styleFrom(
            padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 12, 8),
            alignment: AlignmentDirectional.centerStart,
          ),
          onPressed: onLoad,
          child: Text(l10n.mediaLoadFrom('\u2068${shownName(host)}\u2069')),
        ),
        _ => null,
      },
    );
  }
}

/// An encrypted file that we do not show. It loads when the reader hands it on.
class FileRow extends StatefulWidget {
  const new(
    this.file,
    this.url, {
    required this.gate,
    required this.onMoved,
    super.key,
  });

  final EncryptedFile file;
  final TrustedUrl url;
  final Gate gate;

  /// Hears where the address leads, when the reader has not agreed to that.
  final ValueChanged<ChatLink> onMoved;

  @override
  State<FileRow> createState() => _FileRowState();
}

class _FileRowState extends State<FileRow> {
  final _progress = ValueNotifier<double?>(null);
  bool _isLoading = false;
  GateFailure? _failure;

  @override
  void dispose() {
    if (_isLoading) widget.gate.cancel(widget.url);
    _progress.dispose();
    super.dispose();
  }

  Future<GatedFile?> _load() async {
    final FileRow(:gate, :url) = widget;
    _progress.value = null;
    setState(() {
      _isLoading = true;
      _failure = null;
    });
    GateException? failure;
    try {
      gate.askAgain(url);
      return await gate.fetch(
        url,
        onProgress: (received, total) {
          if (total != null && mounted) _progress.value = received / total;
        },
      );
    } on GateException catch (error) {
      failure = error;
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _failure = failure?.failure == .cancelled ? null : failure?.failure;
        });
        if (failure?.movedTo case final movedTo?) widget.onMoved(movedTo);
      }
    }
  }

  Future<void> _handOver(
    Future<HandOver> Function(GatedFile file) action, {
    required String failed,
    String? done,
  }) async {
    final file = await _load();
    if (file == null || !mounted) return;
    final result = await action(file);
    if (mounted) tellOf(context, result, failed: failed, done: done);
  }

  void _share(BuildContext button, L10n l10n) {
    final box = button.findRenderObject()! as RenderBox;
    final from = box.localToGlobal(Offset.zero) & box.size;
    unawaited(
      _handOver(
        (file) => shareFile(file, widget.file.name, from: from),
        failed: l10n.mediaFailed,
      ),
    );
  }

  void _save(L10n l10n) => unawaited(
    _handOver(
      (file) => saveToDownloads(file, widget.file.name),
      done: l10n.mediaSaved,
      failed: l10n.mediaNotSaved,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return _FileBox(
      widget.file,
      note: switch (_failure) {
        null => null,
        .altered => l10n.mediaAltered,
        .noFile => l10n.mediaFileExpired,
        .tooLarge => l10n.mediaFileTooLarge,
        _ => l10n.mediaFileNotLoaded,
      },
      trailing: _isLoading
          ? [
              Stack(
                alignment: Alignment.center,
                children: [
                  LoadingRing(_progress),
                  IconButton(
                    tooltip: l10n.mediaStop,
                    icon: const Icon(Icons.stop_rounded),
                    onPressed: () => widget.gate.cancel(widget.url),
                  ),
                ],
              ),
            ]
          : [
              Builder(
                builder: (button) => IconButton(
                  tooltip: l10n.mediaShare,
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () => _share(button, l10n),
                ),
              ),
              if (hasDownloads)
                IconButton(
                  tooltip: l10n.mediaSave,
                  icon: const Icon(Icons.download_rounded),
                  onPressed: () => _save(l10n),
                ),
            ],
    );
  }
}
