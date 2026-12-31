import 'package:obby_mobile/data/links/chat_link.dart';

enum GateFailure {
  /// No route, no such host, a broken connection, or a host in trouble.
  unreachable,
  timedOut,
  badCertificate,

  /// The host is on a private network or on this device.
  refusedAddress,

  /// A redirect led somewhere the reader has not agreed to.
  refusedRedirect,

  /// The host answered with anything but the file.
  noFile,
  wrongType,

  /// The bytes are not the ones that the sender encrypted.
  altered,
  tooLarge,

  /// The device has no room for the file.
  notSaved,

  /// The reader tapped it, and the one request that allows is used up.
  notHere,
  cancelled;

  /// Whether the same request may work a moment later.
  bool get isPassing => switch (this) {
    unreachable || timedOut || notSaved => true,
    _ => false,
  };
}

final class GateException implements Exception {
  const new(this.failure, {this.movedTo, this.bytes});

  final GateFailure failure;

  /// Where a granted address leads now, for the reader to decide again.
  final ChatLink? movedTo;

  /// How large a file is that we did not load for its size, if the host said
  /// so.
  final int? bytes;

  @override
  String toString() => 'GateException(${failure.name})';
}
