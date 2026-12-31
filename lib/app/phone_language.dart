import 'package:flutter/widgets.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Our words where there is no window to ask for them.
L10n phoneL10n() => lookupL10n(
  resolveLocale(
    WidgetsBinding.instance.platformDispatcher.locales,
    L10n.supportedLocales,
  ),
);

/// Flutter only compares the region, and Hong Kong or a phone set to
/// traditional characters elsewhere would get the simplified ones.
Locale resolveLocale(List<Locale>? wanted, Iterable<Locale> known) =>
    basicLocaleListResolution([
      for (final locale in wanted ?? const <Locale>[])
        switch (locale) {
          Locale(languageCode: 'zh', scriptCode: 'Hant') ||
          Locale(
            languageCode: 'zh',
            scriptCode: null,
            countryCode: 'HK' || 'MO',
          ) => const Locale('zh', 'TW'),
          _ => locale,
        },
    ], known);
