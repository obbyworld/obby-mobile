import 'package:obby_client/types.dart';

/// What the engine would tell of a channel after a change, without reading all
/// of its people again. Every list is in the order of the folded nicks, as the
/// engine gives it.
extension MemberChanges on List<Member> {
  List<Member> withMember(Member member, CaseFolded Function(String) fold) {
    final (:at, :isKnown) = _placeOf(member.person.nick, fold);
    return [...take(at), member, ...skip(isKnown ? at + 1 : at)];
  }

  List<Member> without(String nick, CaseFolded Function(String) fold) {
    final (:at, :isKnown) = _placeOf(nick, fold);
    return isKnown ? [...take(at), ...skip(at + 1)] : this;
  }

  List<Member> withNick(
    String from,
    String to,
    CaseFolded Function(String) fold,
  ) {
    final (:at, :isKnown) = _placeOf(from, fold);
    if (!isKnown) return this;
    return without(from, fold).withMember(this[at]._with({'nick': to}), fold);
  }

  List<Member> withMetadata(
    String nick,
    String key,
    String? value,
    CaseFolded Function(String) fold,
  ) {
    final (:at, :isKnown) = _placeOf(nick, fold);
    if (!isKnown) return this;
    final metadata = {...this[at].person.metadata}..remove(key);
    if (value != null) metadata[key] = value;
    return withMember(this[at]._with({'metadata': metadata}), fold);
  }

  ({int at, bool isKnown}) _placeOf(
    String nick,
    CaseFolded Function(String) fold,
  ) {
    final wanted = fold(nick);
    var (low, high) = (0, length);
    while (low < high) {
      final middle = (low + high) ~/ 2;
      final order = _compare(fold(this[middle].person.nick), wanted);
      if (order == 0) return (at: middle, isKnown: true);
      if (order < 0) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return (at: low, isKnown: false);
  }
}

/// The engine orders by code point, and `String.compareTo` by UTF-16 unit.
int _compare(String a, String b) {
  final (left, right) = (a.runes.iterator, b.runes.iterator);
  while (left.moveNext()) {
    if (!right.moveNext()) return 1;
    if (left.current != right.current) return left.current - right.current;
  }
  return right.moveNext() ? -1 : 0;
}

extension on Member {
  Member _with(Map<String, Object?> changed) => Member(
    person: Person.fromJson({...person.toJson(), ...changed}),
    prefixes: prefixes,
  );
}
