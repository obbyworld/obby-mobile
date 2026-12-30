import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _domains = {
  'root',
  'file',
  'database',
  'sharedpref',
  'external',
  'device_root',
  'device_file',
  'device_database',
  'device_sharedpref',
};

void main() {
  const main = 'android/app/src/main';

  Set<String?> excludedIn(String xml) => {
    for (final match in RegExp(
      '<exclude domain="([a-z_]+)" path="."/>',
    ).allMatches(xml))
      match[1],
  };

  test('Android backs up nothing and moves nothing to another phone', () {
    final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:allowBackup="false"'));
    expect(
      manifest,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));

    final old = File('$main/res/xml/backup_rules.xml').readAsStringSync();
    final rules = File('$main/res/xml/data_extraction_rules.xml')
        .readAsStringSync();
    expect('$old$rules', isNot(contains('<include')));
    expect(excludedIn(old), _domains);
    for (final section in ['cloud-backup', 'device-transfer']) {
      final content = RegExp(
        '<$section>(.*)</$section>',
        dotAll: true,
      ).firstMatch(rules)![1]!;
      expect(excludedIn(content), _domains, reason: section);
    }
  });

  test('iOS keeps the private folder out of backups and out of Files', () {
    final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(delegate, contains('"no_backup"'));
    expect(delegate, contains('isExcludedFromBackup = true'));
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, isNot(contains('UIFileSharingEnabled')));
    expect(plist, isNot(contains('LSSupportsOpeningDocumentsInPlace')));
  });
}
