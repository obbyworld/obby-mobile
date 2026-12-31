import 'dart:ffi';

const _error = 6;

/// Keeps everything but errors out of the log of the phone. WebRTC writes each
/// address there that it finds, and its own setting for that does nothing.
/// Android has this for one app since version 11.
void logOnlyErrors() {
  final log = DynamicLibrary.open('liblog.so');
  const name = '__android_log_set_minimum_priority';
  if (!log.providesSymbol(name)) return;
  log.lookupFunction<Int32 Function(Int32), int Function(int)>(name)(_error);
}
