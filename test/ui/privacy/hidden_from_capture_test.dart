import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/ui/privacy/hidden_from_capture.dart';
import 'package:obby_mobile/ui/privacy/privacy_channel.dart';

void main() {
  testWidgets('the screen is hidden while any secret on it shows', (
    tester,
  ) async {
    final told = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      privacyChannel,
      (call) async => told.add((call.method, call.arguments)),
    );
    Future<void> show(List<bool> secrets) => tester.pumpWidget(
      Column(
        children: [
          for (final isShown in secrets)
            HiddenFromCapture(isSecretShown: isShown, child: const SizedBox()),
        ],
      ),
    );
    await show([false, false]);
    expect(told, isEmpty);
    await show([true, true]);
    await show([false, true]);
    expect(told, [('hideFromCapture', true)]);
    await show([false]);
    expect(told, [('hideFromCapture', true), ('hideFromCapture', false)]);
  });
}
