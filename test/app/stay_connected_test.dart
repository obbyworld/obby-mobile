import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/app/obby_app.dart';

import '../engine/engine_fixture.dart';
import '../engine/scripted_server.dart';
import '../features/chat/history_server.dart';
import '../let_work.dart';
import 'live_app.dart';
import 'notification_shade.dart';

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'a service keeps us connected without a window, also after a press',
    (tester) async {
      FlutterSecureStoragePlatform.instance = LockableKeyStore();
      final shade = NotificationShade(tester);
      final history = HistoryServer();
      final server = await ScriptedServer.start(
        offers: HistoryServer.offers,
        answer: history.answer,
      );
      final folders = await phoneOn(server.port);
      await tester.pumpWidget(ObbyApp(folders, hasWindow: false));

      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'world.obby.mobile/stay',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('stay')),
        (_) {},
      );
      await tester.letWorkUntil(() => server.clients.isNotEmpty);
      final isDone = shade.press(
        '["one","bob"]',
        about: '["one","bob",1,false,null]',
      );
      expect(await isDone, isTrue);
      final heard = server.clients.single.heard;
      expect(heard.where((line) => line.startsWith('QUIT')), isEmpty);

      await tester.pumpWidget(const SizedBox());
      await tester.letWorkUntil(() => heard.last.startsWith('QUIT'));
    },
  );
}
