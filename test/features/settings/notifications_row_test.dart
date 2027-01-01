import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/settings/setting.dart';
import 'package:obby_mobile/data/settings/value_store.dart';
import 'package:obby_mobile/engine/push_registrations.dart';
import 'package:obby_mobile/features/settings/notifications_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:unifiedpush_platform_interface/data/failed_reason.dart';

import '../../app/notification_shade.dart';
import '../../engine/connected_session.dart';
import '../../engine/fake_push.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the row says only what we know about the servers', (
    tester,
  ) async {
    final platform = FakePush.install(
      carriers: ['world.obby.mobile', 'org.ntfy'],
    );
    NotificationShade(tester).names = {'org.ntfy': 'ntfy'};
    final (phone, session) = await connectedSession(
      tester,
      account: 'maya',
      services: const Services(
        openFileHosts: [],
        tokenServices: {},
        pushKey: 'key',
      ),
    );
    final values = phone.values;
    values.of(Setting.serverName, server: 'one').value = 'Fernwood';
    values.of(Setting.showNotifications).value = true;
    final carrier = values.of(Setting.pushCarrier)..value = 'org.ntfy';
    final push = PushRegistrations(
      ValueNotifier([session]),
      values,
      phone.secrets,
    );
    addTearDown(push.dispose);
    await tester.pumpWidget(
      Provider<ValueStore>.value(
        value: values,
        child: MaterialApp(
          localizationsDelegates: L10n.localizationsDelegates,
          supportedLocales: L10n.supportedLocales,
          home: Material(
            child: NotificationsRow(.notifications, 'Show Notifications', push),
          ),
        ),
      ),
    );
    await push.start();
    Future<void> settle() async {
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
    }

    await settle();
    expect(platform.registered, {'one': 'key'});
    final silent = find.textContaining('Only while the app is open: Fernwood');
    final finish = find.textContaining('to finish the setup');
    expect(find.text('ntfy'), findsOne);
    expect(silent, findsNothing);

    platform.fail(FailedReason.actionRequired, 'one');
    await settle();
    expect(find.textContaining('Open ntfy to finish the setup'), findsOne);

    carrier.value = 'world.obby.mobile';
    await settle();
    expect(silent, findsNothing);
    platform.fail(FailedReason.actionRequired, 'one');
    await settle();
    expect(finish, findsNothing);
    expect(silent, findsOne);

    values.of(Setting.stayConnected).value = true;
    await settle();
    expect(silent, findsNothing);
  });
}
