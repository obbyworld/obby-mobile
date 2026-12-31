import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/app/chat_notifier.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/engine/worker_calls.dart';

import '../data/db/history_fixture.dart';
import '../engine/connected_session.dart';
import 'live_app.dart';
import 'notification_shade.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('an encrypted chat only says that something came', (
    tester,
  ) async {
    final shade = NotificationShade(tester);
    late final int engine;
    final (phone, session) = await connectedSession(
      tester,
      onSetUp: (id) => engine = id,
    );
    phone.values.of(Setting.showNotifications).value = true;
    final notifier = ChatNotifier(session, phone.values, phone.openDrafts(), [
      phone.disk.read,
      phone.memory.read,
    ], isLookingAt: (_, _) => false);
    addTearDown(() => notifier.dispose(isGone: false));
    final saved = await phone.memory.save([
      said('the secret', at: 5, encryption: const MessageEncryptionEncrypted()),
    ], chat: session.keyOf('bob'));
    session.handle(HistorySaved(engine, [saved!], null));
    await tester.until(() => shade.shown.isNotEmpty);
    expect(shade.shown.values.single.says, ['bob: New message']);
  });
}
