/// The pattern `nick!user@host` that [typed] means, or null when it is none.
/// A nick alone stands for everyone who has it.
String? ignorePatternOf(String typed) {
  final text = typed.trim();
  if (_nick.hasMatch(text)) return '$text!*@*';
  return _pattern.hasMatch(text) ? text : null;
}

final _nick = RegExp(r'^[^\s!@]+$');
final _pattern = RegExp(r'^[^\s!@]+![^\s!@]+@[^\s!@]+$');
