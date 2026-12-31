import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/answers.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/sheets/sheet_form.dart';

/// Asks the server for something, and keeps why it said no.
mixin Asks<T extends StatefulWidget> on SheetForm<T> {
  String? failure;

  /// Whether it worked and the reader still waits for it.
  Future<bool> attempt(Future<Answer> Function() ask) async {
    setState(() {
      isWaiting = true;
      failure = null;
    });
    final answer = await ask();
    if (!mounted) return false;
    setState(() {
      isWaiting = false;
      failure = answer.worked
          ? null
          : failureText(answer.failure, L10n.of(context));
    });
    return answer.worked;
  }
}

/// Why something did not work. Without a [failure] the server left all as it
/// was.
String failureText(SendFailure? failure, L10n l10n) => switch (failure) {
  null => l10n.channelSettingsUnchanged,
  SendFailureRefused(:final text) => l10n.accountRefused(shownName(text)),
  SendFailureMissingCapability() => l10n.accountNotOffered,
  SendFailureDisconnected() => l10n.channelsNotConnected,
  SendFailureUnanswered() => l10n.accountNoAnswer,
  SendFailureTooLong() => l10n.profileTooLong,
  SendFailureInsecureLink() => l10n.accountNotEncrypted,
  SendFailureInvalid() || SendFailureWithheld() => l10n.accountInvalid,
};
