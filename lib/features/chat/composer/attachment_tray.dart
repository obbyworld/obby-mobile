import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:mime/mime.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/features/chat/composer/sound_preview.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:path/path.dart' as p;

const double _height = 56;
const double _longestName = 120;

/// The files that go out with the next message.
class AttachmentTray extends StatelessWidget {
  const new(
    this.files, {
    required this.preparing,
    required this.onRemove,
    required this.onLeave,
    required this.onSound,
    super.key,
  });

  final List<File> files;

  /// How many more come once we took the metadata out of them.
  final int preparing;
  final ValueChanged<int> onRemove;

  /// Moves the focus on when no file comes after the one that had it.
  final VoidCallback onLeave;

  /// The reader listens to one of them.
  final VoidCallback onSound;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
    child: Row(
      spacing: 8,
      children: [
        for (final (index, file) in files.indexed)
          _Attachment(
            file,
            key: ValueKey(file.path),
            onRemove: () => onRemove(index),
            onLeave: index + 1 < files.length
                ? FocusScope.of(context).nextFocus
                : onLeave,
            onSound: onSound,
          ),
        for (var i = 0; i < preparing; i++)
          SizedBox.square(
            dimension: _height,
            child: Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: L10n.of(context).timelineLoading,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Attachment extends StatelessWidget {
  const new(
    this.file, {
    required this.onRemove,
    required this.onLeave,
    required this.onSound,
    super.key,
  });

  final File file;
  final VoidCallback onRemove;
  final VoidCallback onLeave;
  final VoidCallback onSound;

  @override
  Widget build(BuildContext context) {
    final texts = L10n.of(context);
    final colors = ObbyColors.of(context);
    final fileName = p.basename(file.path);
    final name = fileName.startsWith(voiceMessage)
        ? texts.mediaVoiceMessage
        : shownName(fileName);
    final title = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: _longestName),
      child: OneLine(name, style: Theme.of(context).textTheme.bodySmall),
    );
    return Material(
      color: colors.chat,
      borderRadius: BorderRadius.circular(ObbyRadius.control),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          if (lookupMimeType(file.path)?.startsWith('audio/') ?? false)
            SoundPreview(file, title: title, side: _height, onSound: onSound)
          else ...[
            _buildPreview(context),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: title,
            ),
          ],
          Builder(
            builder: (button) => IconButton(
              tooltip: '${texts.fileSave}\n$name',
              color: colors.muted,
              icon: const Icon(Icons.download_rounded),
              onPressed: () => unawaited(_save(button)),
            ),
          ),
          Focus(
            canRequestFocus: false,
            child: Builder(
              builder: (button) => IconButton(
                tooltip: '${texts.fileRemove}\n$name',
                color: colors.muted,
                icon: const Icon(Icons.close_rounded),
                onPressed: () {
                  if (Focus.of(button).hasFocus) onLeave();
                  onRemove();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    final type = lookupMimeType(file.path) ?? '';
    final icon = Icon(switch (type.split('/').first) {
      'image' => Icons.image_outlined,
      'video' => Icons.movie_outlined,
      _ => Icons.insert_drive_file_outlined,
    }, color: ObbyColors.of(context).muted);
    final pixels = (_height * MediaQuery.devicePixelRatioOf(context)).ceil();
    return SizedBox.square(
      dimension: _height,
      child: type.startsWith('image/')
          ? Image(
              image: ResizeImage(
                FileImage(file),
                width: pixels * 2,
                height: pixels * 2,
                policy: .fit,
              ),
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => icon,
            )
          : icon,
    );
  }

  Future<void> _save(BuildContext button) async {
    final texts = L10n.of(button);
    final messenger = ScaffoldMessenger.of(button);
    final box = button.findRenderObject()! as RenderBox;
    final result = await keepFile(
      file,
      from: box.localToGlobal(Offset.zero) & box.size,
    );
    final note = switch (result) {
      .done => hasDownloads ? texts.mediaSaved : null,
      .notAllowed || .failed => texts.mediaNotSaved,
    };
    if (note == null) return;
    messenger.showSnackBar(
      SnackBar(content: Text(note), duration: const Duration(seconds: 2)),
    );
  }
}
