/// The codes for bold and the like, which the reader does not see.
const formatCode = '(?:[\x02\x11\x1d\x1e\x1f\x0f]|\x03(?:\\d\\d)?)';
final _slashes = RegExp('^(?:\\s|$formatCode)*/($formatCode*/)?');

/// Whether a typed text runs a command. One with two slashes is a message that
/// begins with one.
bool isCommand(String typed) => switch (_slashes.firstMatch(typed)) {
  final match? => match[1] == null,
  null => false,
};

/// What the chat gets of a text that was [typed].
String messageOf(String typed) => _slashes.firstMatch(typed)?[1] == null
    ? typed
    : typed.replaceFirst('/', '');

/// How to type [message], so that it is never a command.
String typedAs(String message) =>
    _slashes.hasMatch(message) ? message.replaceFirst('/', '//') : message;

/// Puts [typed] texts below each other. Only at the start of a message does a
/// slash need a second one.
String joinTyped(Iterable<String> typed) => typed
    .where((text) => text.isNotEmpty)
    .indexed
    .map((it) => it.$1 == 0 ? it.$2 : messageOf(it.$2))
    .join('\n');
