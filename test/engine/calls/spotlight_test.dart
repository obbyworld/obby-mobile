import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';

import 'call_stage.dart';

void main() {
  testWidgets('one picture stands for the call: a screen first, then whoever '
      'spoke last', (tester) async {
    final stage = await CallStage.start(tester);
    final spotlight = stage.calls.spotlight;
    await stage.joinAndConnect();
    await stage.show([caller('ada', video: .on), caller('iris', video: .on)]);
    expect(spotlight.value, isNull);
    await stage.showPicturesOf(['ada', 'iris']);
    expect(spotlight.value!.id, 'ada');

    await stage.show([
      caller('ada', video: .on),
      caller('iris', video: .on, speaking: .on),
    ]);
    expect(spotlight.value!.id, 'iris');
    await stage.show([caller('ada', video: .on), caller('iris', video: .on)]);
    expect(spotlight.value!.id, 'iris');

    await stage.show([caller('ada', screen: .on), caller('iris', video: .on)]);
    expect((spotlight.value!.id, spotlight.value!.isScreen), ('ada', true));

    await stage.show([caller('ada', video: .off), caller('iris', video: .off)]);
    expect(spotlight.value, isNull);
  });

  testWidgets('no picture stands for a call that is away', (tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.show([caller('ada', video: .on)]);
    await stage.showPicturesOf(['ada']);
    expect(stage.calls.spotlight.value, isNotNull);
    await stage.hearEnd(const CallEndDisconnected());
    expect(stage.calls.spotlight.value, isNull);
  });
}
