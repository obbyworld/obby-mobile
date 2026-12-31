import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

void main() {
  test('the system asks for permissions in every language of the app', () {
    final catalog = jsonDecode(
      File('ios/Runner/InfoPlist.xcstrings').readAsStringSync(),
    );
    final {'strings': Map<String, dynamic> texts} =
        catalog as Map<String, dynamic>;
    final languages = {
      for (final locale in L10n.supportedLocales)
        switch ('$locale') {
          'zh' => 'zh-Hans',
          'zh_TW' => 'zh-Hant',
          final language => language,
        },
    };
    for (final text in texts.values) {
      final {'localizations': Map<String, dynamic> translations} =
          text as Map<String, dynamic>;
      expect(translations.keys.toSet(), languages);
    }
  });
}
