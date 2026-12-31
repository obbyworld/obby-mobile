import 'package:flutter_test/flutter_test.dart';

extension LetWork on WidgetTester {
  /// Lets the network and the disk work, and moves the clock of the test, until
  /// [isRight]. A busy machine can stand still for seconds.
  Future<void> letWorkUntil(
    bool Function() isRight, {
    Duration step = const Duration(milliseconds: 5),
  }) async {
    final waited = Stopwatch()..start();
    while (!isRight() && waited.elapsed < const Duration(minutes: 1)) {
      await runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await pump(step);
    }
    expect(isRight(), isTrue);
  }
}
