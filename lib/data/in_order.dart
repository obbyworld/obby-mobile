import 'dart:async';

/// Does [step] after [before]. When it fails, the error reaches the zone, and
/// whatever waits for the returned future goes on.
Future<void> inOrder(Future<void> before, FutureOr<void> Function() step) =>
    before.then((_) => step()).onError(Zone.current.handleUncaughtError);
