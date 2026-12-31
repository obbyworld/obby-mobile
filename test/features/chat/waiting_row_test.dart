import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/secrets/encryption_keys.dart';
import 'package:obby_mobile/features/chat/waiting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../../tool/demo/channels.dart';
import '../../../tool/demo/messages.dart';
import '../encryption/encryption_states.dart';

void main() {
  testWidgets('a private message says when it would leave unencrypted', (
    tester,
  ) async {
    for (final isPrivate in [true, false]) {
      for (final keys in KeysStatus.values) {
        for (final state in encryptionStates.values) {
          final asked = <bool>[];
          final failed = demoSend(
            1,
            'hello',
            failure: const SendFailureDisconnected(),
            isPrivate: isPrivate,
          );
          await tester.pumpWidget(
            MaterialApp(
              theme: obbyTheme(Brightness.dark),
              localizationsDelegates: L10n.localizationsDelegates,
              supportedLocales: L10n.supportedLocales,
              home: Material(
                child: WaitingRow(
                  failed,
                  demoMessage('Maya', 'hello'),
                  scope: demoScope(
                    summary: sampleTarget('iris', encryption: state),
                    keys: keys,
                    sendAgain: (_, {required mayBePlain}) =>
                        asked.add(mayBePlain),
                  ),
                  child: const SizedBox(),
                ),
              ),
            ),
          );
          final isPlain =
              isPrivate &&
              !keys.isBlocking &&
              (state is EncryptionStateNone ||
                  state is EncryptionStateOfferReceived);
          await tester.tap(
            find.text(isPlain ? 'Send unencrypted' : 'Try again'),
          );
          expect(asked, [isPlain], reason: '$isPrivate $keys $state');
        }
      }
    }
  });

  testWidgets('a file goes again only while the chat is encrypted', (
    tester,
  ) async {
    const file = EncryptedFile(
      url: 'https://files.example.test/a.obb',
      key: 'a',
      nonce: 'b',
      mime: 'image/png',
      name: 'cat.png',
      size: 1,
    );
    for (final state in encryptionStates.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: obbyTheme(Brightness.dark),
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Material(
            child: WaitingRow(
              demoSend(
                1,
                '',
                failure: const SendFailureDisconnected(),
                isPrivate: true,
              ),
              demoMessage(
                'Maya',
                '',
                encryption: const MessageEncryptionFile(file: file),
              ),
              scope: demoScope(
                summary: sampleTarget('iris', encryption: state),
              ),
              child: const SizedBox(),
            ),
          ),
        ),
      );
      final isOpen =
          state is EncryptionStateNone || state is EncryptionStateOfferReceived;
      expect(
        find.text('Try again'),
        isOpen ? findsNothing : findsOne,
        reason: '$state',
      );
      expect(
        find.text('Encrypt this chat to send files'),
        isOpen ? findsOne : findsNothing,
      );
      expect(find.text('Send unencrypted'), findsNothing);
      expect(find.text('Copy'), findsNothing);
      expect(find.text('Delete'), findsOne);
    }
  });
}
