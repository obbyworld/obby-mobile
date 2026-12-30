import 'dart:io';

final _plainLabel = RegExp(r'^[a-z0-9_]([a-z0-9_-]*[a-z0-9_])?$');
final _wordLabel = RegExp(r'^[\p{L}\p{M}\p{N}-]+$', unicode: true);
final _undecodable = RegExp(r'%(?![0-9a-fA-F]{2})|[^\x00-\x7f]');
final _compatibilityForm = RegExp(r'[\uf900-\ufaff\ufb00-\ufb4f\uff00-\uffef]');

/// The ASCII form of a host as it goes into a lookup, or null when it is not a
/// host. A name in another script comes back as punycode, so nobody mistakes
/// it for the Latin one it resembles.
String? asciiHost(String host) {
  if (InternetAddress.tryParse(host) case final address?) {
    return host.contains('%') ? null : address.address;
  }
  final decoded = percentDecoded(host)?.toLowerCase();
  if (decoded == null) return null;
  final name = decoded.endsWith('.')
      ? decoded.substring(0, decoded.length - 1)
      : decoded;
  final labels = <String>[];
  for (final label in name.split('.')) {
    final ascii = _asciiLabel(label);
    if (ascii == null) return null;
    labels.add(ascii);
  }
  final joined = labels.join('.');
  return joined.length > 253 ? null : joined;
}

/// Whether [host] is a form the system resolver may read as a number, such as
/// `127.1`, `0x7f.1` or `2130706433`.
bool isNumericHost(String host) =>
    InternetAddress.tryParse(host) != null ||
    RegExp(r'(^|\.)(0x[0-9a-f]*|\d+)$').hasMatch(host);

/// [text] with its percent encoding undone, or null when it hides bytes that
/// are not text.
String? percentDecoded(String text) {
  if (!text.contains('%')) return text;
  if (_undecodable.hasMatch(text)) return null;
  try {
    return Uri.decodeComponent(text);
  } on FormatException {
    return null;
  }
}

String? _asciiLabel(String label) {
  if (label.length > 63) return null;
  if (_plainLabel.hasMatch(label)) return label;
  if (!_wordLabel.hasMatch(label) || _compatibilityForm.hasMatch(label)) {
    return null;
  }
  final ascii = 'xn--${_punycode(label.runes.toList())}';
  return ascii.length > 63 || !_plainLabel.hasMatch(ascii) ? null : ascii;
}

/// The encoder of RFC 3492, section 6.3.
String _punycode(List<int> points) {
  const base = 36;
  const tMin = 1;
  const tMax = 26;
  final output = StringBuffer()
    ..writeAll([
      for (final point in points)
        if (point < 0x80) String.fromCharCode(point),
    ]);
  final basic = output.length;
  if (basic > 0) output.write('-');

  var n = 0x80;
  var delta = 0;
  var bias = 72;
  var handled = basic;
  while (handled < points.length) {
    final next = points
        .where((point) => point >= n)
        .reduce((a, b) => a < b ? a : b);
    delta += (next - n) * (handled + 1);
    n = next;
    for (final point in points) {
      if (point < n) delta++;
      if (point != n) continue;
      var q = delta;
      for (var k = base; ; k += base) {
        final t = (k - bias).clamp(tMin, tMax);
        if (q < t) break;
        output.write(_punycodeDigit(t + (q - t) % (base - t)));
        q = (q - t) ~/ (base - t);
      }
      output.write(_punycodeDigit(q));
      bias = _adaptBias(delta, handled + 1, isFirst: handled == basic);
      delta = 0;
      handled++;
    }
    delta++;
    n++;
  }
  return output.toString();
}

String _punycodeDigit(int digit) =>
    String.fromCharCode(digit < 26 ? digit + 0x61 : digit - 26 + 0x30);

int _adaptBias(int delta, int count, {required bool isFirst}) {
  var scaled = isFirst ? delta ~/ 700 : delta ~/ 2;
  scaled += scaled ~/ count;
  var k = 0;
  while (scaled > 455) {
    scaled ~/= 35;
    k += 36;
  }
  return k + 36 * scaled ~/ (scaled + 38);
}
