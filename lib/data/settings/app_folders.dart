import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Where the app keeps its files.
final class AppFolders {
  new({required this.settings, required this.noBackup});

  static Future<AppFolders> find() async {
    final support = await getApplicationSupportDirectory();
    // Android never copies the folder with this name beside our files, and the
    // iOS runner takes the one inside them out of backups at launch.
    final beside = Platform.isAndroid ? support.parent : support;
    return AppFolders(
      settings: support,
      noBackup: Directory(p.join(beside.path, 'no_backup')),
    );
  }

  final Directory settings;

  /// For chat history, downloaded media and the files of unsent messages.
  final Directory noBackup;

  File get history => File(p.join(noBackup.path, 'history.db'));
  File get values => File(p.join(settings.path, 'values.json'));
  File get secretNames => File(p.join(settings.path, 'secret_names.json'));
  Directory get attachments => Directory(p.join(noBackup.path, 'attachments'));

  /// Ask before anything is saved.
  bool get isFreshInstall => !values.existsSync() && !history.existsSync();
}
