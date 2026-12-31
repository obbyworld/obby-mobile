import 'package:flutter_test/flutter_test.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/engine/calls/call.dart';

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

  Future<CallStage> showAdaAndLoseTheCall(WidgetTester tester) async {
    final stage = await CallStage.start(tester);
    await stage.joinAndConnect();
    await stage.show([caller('ada', video: .on)]);
    await stage.showPicturesOf(['ada']);
    expect(stage.calls.spotlight.value, isNotNull);
    await stage.hearEnd(const CallEndRemoved());
    expect(stage.phase, isA<CallReturning>());
    return stage;
  }

  testWidgets('the picture stays through a short loss, until a new one is '
      'there', (tester) async {
    final stage = await showAdaAndLoseTheCall(tester);
    final before = stage.calls.spotlight.value!;
    var hasGone = false;
    stage.calls.spotlight.addListener(
      () => hasGone |= stage.calls.spotlight.value == null,
    );
    await stage.connect();
    expect(stage.phase, isA<CallRunning>());
    expect(stage.calls.spotlight.value, before);
    await stage.showPicturesOf(['ada']);
    expect(stage.calls.spotlight.value!.id, 'ada');
    expect(stage.calls.spotlight.value!.picture, isNot(same(before.picture)));
    expect(hasGone, isFalse);
  });

  testWidgets('the picture goes when its person is gone after a loss', (
    tester,
  ) async {
    final stage = await showAdaAndLoseTheCall(tester);
    await stage.connect();
    await stage.show([caller('ada', video: .off)]);
    expect(stage.calls.spotlight.value, isNull);
  });

  testWidgets('the picture goes when the call does not come back', (
    tester,
  ) async {
    final stage = await showAdaAndLoseTheCall(tester);
    await tester.pump(const Duration(seconds: 31));
    await stage.settle();
    expect(stage.phase, isA<CallOver>());
    expect(stage.calls.spotlight.value, isNull);
  });
}
