import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/calls/call_tile.dart';
import 'package:obby_mobile/features/calls/picture_view.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

import '../../engine/calls/played_webrtc.dart';

void main() {
  testWidgets('a new connection is drawn, though its tracks have old names', (
    tester,
  ) async {
    PlayedWebRtc();
    Future<State> show(MediaStream stream) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: obbyTheme(.dark),
          localizationsDelegates: L10n.localizationsDelegates,
          home: CallTile(
            (
              id: 'ada',
              nick: 'ada',
              isMe: false,
              isPublisher: true,
              mic: .on,
              isSpeaking: false,
              isHandUp: false,
              picture: (stream: stream, trackId: 'camera'),
              isScreen: false,
            ),
            person: ValueNotifier(null),
            pictures: (_, _, fallback) => fallback,
          ),
        ),
      );
      return tester.state(find.byType(PictureView));
    }

    final first = await createLocalMediaStream('ada');
    final before = await show(first);
    expect(await show(first), same(before));
    expect(
      await show(await createLocalMediaStream('ada')),
      isNot(same(before)),
    );
  });
}
