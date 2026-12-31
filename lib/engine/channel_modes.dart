import 'package:obby_client/types.dart';

extension ModeText on NamedMode {
  /// What a channel with these modes has for this one: `on` for a switch, a
  /// star for a value that the server hides, and nothing when it is not set.
  String textIn(Map<String, String?> modes, Map<String, String?> namedModes) {
    final all = letter == null ? namedModes : modes;
    final key = letter ?? name;
    if (!all.containsKey(key)) return '';
    return kind == .flag ? 'on' : all[key] ?? '*';
  }
}
