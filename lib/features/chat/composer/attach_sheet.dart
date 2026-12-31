import 'dart:async';
import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/media/cleaning/clean_file.dart';
import 'package:obby_mobile/data/media/received_files.dart';
import 'package:obby_mobile/data/media/safe_file_name.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:path/path.dart' as p;

/// Where a reader takes files from.
enum FileSource { library, camera, videoCamera, files }

/// Asks from which of [sources] the files for the next message come, and warns
/// that anybody can open them unless it [isEncrypted]. A guest gets [onLogin]
/// in place of that.
Future<void> showAttachSheet(
  BuildContext context, {
  required Iterable<FileSource> sources,
  required bool isEncrypted,
  required ValueChanged<FileSource> onPick,
  required VoidCallback? onLogin,
}) {
  final texts = L10n.of(context);
  return showRowSheet(
    context,
    title: texts.fileAttach,
    subtitle: isEncrypted || onLogin != null ? '' : texts.filePublic,
    actions: [
      if (onLogin != null)
        RowAction(
          label: texts.fileNeedsLogin,
          icon: Icons.login_rounded,
          onPressed: onLogin,
        )
      else
        for (final source in sources)
          RowAction(
            label: switch (source) {
              .library => texts.filePickPhotos,
              .camera => texts.fileTakePhoto,
              .videoCamera => texts.fileRecordVideo,
              .files => texts.filePickFiles,
            },
            icon: switch (source) {
              .library => Icons.photo_library_outlined,
              .camera => Icons.photo_camera_outlined,
              .videoCamera => Icons.videocam_outlined,
              .files => Icons.insert_drive_file_outlined,
            },
            onPressed: () => onPick(source),
          ),
    ],
  );
}

/// Returns nothing when the reader chooses nothing.
Future<List<ReceivedFile>> pickFrom(FileSource source) async {
  if (source == .files) {
    return _filesOf(await FilePicker.pickFiles());
  }
  if (ImagePickerPlatform.instance case final ImagePickerAndroid android) {
    // It gives us only what the reader picks, without a permission.
    android.useAndroidPhotoPicker = true;
  }
  final picker = ImagePicker();
  return _nameAll(switch (source) {
    .library => await picker.pickMultipleMedia(requestFullMetadata: false),
    .camera => [
      ?await picker.pickImage(source: .camera, requestFullMetadata: false),
    ],
    .videoCamera || .files => [?await picker.pickVideo(source: .camera)],
  });
}

/// What the reader picked before Android ended the app.
Future<List<ReceivedFile>> findLostFiles() async => [
  if (defaultTargetPlatform == .android)
    ..._nameAll((await ImagePicker().retrieveLostData()).files ?? const []),
  if (FilePickerPlatform.instance case final FilePickerAndroid android)
    ..._filesOf((await android.retrieveLostData())?.files ?? const []),
];

List<ReceivedFile> _nameAll(List<XFile> files) =>
    namePictures([for (final XFile(:path) in files) File(path)]);

List<ReceivedFile> _filesOf(List<PlatformFile> files) => [
  for (final PlatformFile(:path) in files)
    if (path != null) (file: File(path), name: null),
];

/// The library of a phone names its files after a number, or after a time that
/// can be years ago.
List<ReceivedFile> namePictures(List<File> files) {
  final time = timeForName();
  return [
    for (final (index, file) in files.indexed)
      (
        file: file,
        name:
            [
              if (formatOf(file)?.kind == MediaKind.video) 'video' else 'photo',
              time,
              if (files.length > 1) index + 1,
            ].join('-') +
            p.extension(file.path),
      ),
  ];
}

String textOfPickProblem(PlatformException problem, L10n texts) =>
    problem.code.startsWith('camera_access')
    ? texts.fileNoCamera
    : texts.mediaFileNotLoaded;
