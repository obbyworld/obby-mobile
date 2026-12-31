import 'package:obby_mobile/data/net/encryption_limits.dart';
import 'package:obby_mobile/data/net/media_format.dart';
import 'package:obby_mobile/engine/outbox.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

const int _megabyte = 1024 * 1024;

/// What the reader can do about a file that did not go out.
String textOfFileProblem(FileProblem problem, L10n texts) => switch (problem) {
  UploadFailed(:final failure) => switch (failure) {
    .unreachable || .cancelled => texts.fileUnreachable,
    .tooLarge => texts.fileTooLarge,
    .wrongType || .refused => texts.fileRefused,
    .badAnswer => texts.fileBadAnswer,
    .noFile => texts.fileGone,
  },
  FileTooLarge(:final mostBytes) when mostBytes >= _megabyte =>
    texts.fileTooLargeFor(texts.settingsMegabytes(mostBytes ~/ _megabyte)),
  FileTooLarge() => texts.fileTooLarge,
  FileTypeRefused(taken: Set(isEmpty: true)) => texts.fileRefused,
  FileTypeRefused(:final taken) => texts.fileTypeRefused(
    [
      if (taken.contains(MediaKind.image)) texts.mediaImage,
      if (taken.contains(MediaKind.video)) texts.mediaVideo,
      if (taken.contains(MediaKind.audio)) texts.mediaSound,
    ].join(', '),
  ),
  FileFormatRefused(:final ending) => texts.fileFormatRefused(
    ending.toUpperCase(),
  ),
  NoFilesHere(:final sending) => switch (sending) {
    .keysBlocked => texts.encryptionKeysUnreadable,
    .notHere => texts.fileNotHere,
    .needsLogin => texts.fileNeedsLogin,
    .notEncrypted || .waitsForLock => texts.fileNotEncrypted,
    .notOffered || .offered => texts.composerNotOffered,
  },
  OtherFileProblem.unclean => texts.fileUnclean,
  OtherFileProblem.noRoom => texts.fileNoRoom,
  OtherFileProblem.gone => texts.fileGone,
  OtherFileProblem.elsewhere => texts.fileElsewhere,
  OtherFileProblem.notReady => texts.composerNotConnected,
  OtherFileProblem.encryptionChanged => texts.fileEncryptionChanged,
  OtherFileProblem.encryptedRefused => texts.fileEncryptedRefused,
  OtherFileProblem.tooLargeToEncrypt => texts.fileTooLargeToEncrypt(
    texts.settingsMegabytes(mostEncryptedBytes ~/ _megabyte),
  ),
};
