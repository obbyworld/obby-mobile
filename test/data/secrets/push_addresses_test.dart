import 'package:flutter_test/flutter_test.dart';
import 'package:obby_mobile/data/secrets/push_addresses.dart';

import '../../engine/engine_fixture.dart';

const PushAddress _a = (
  host: 'h',
  account: 'maya',
  login: 'may',
  url: 'https://a.test',
);
const PushAddress _b = (
  host: 'h',
  account: 'maya',
  login: 'may',
  url: 'https://b.test',
);

void main() {
  test('says that it has an address only once that is saved', () async {
    final phone = await Phone.start();
    final addresses = PushAddresses('one', phone.secrets);
    await addresses.load();
    phone.keyStore.refused = .pushAddresses;
    expect(await addresses.add(_a), isFalse);
    expect(await addresses.add(_a), isFalse);
    expect(addresses.all, isEmpty);
    phone.keyStore.refused = null;
    expect(await addresses.add(_a), isTrue);
  });

  test('loses nothing when two changes overlap', () async {
    final phone = await Phone.start();
    final addresses = PushAddresses('one', phone.secrets);
    await addresses.load();
    await addresses.add(_a);
    await [addresses.add(_b), addresses.remove(_a)].wait;
    final later = PushAddresses('one', phone.secrets);
    await later.load();
    expect(later.all, {_b});
    await [later.remove(_b), later.add(_b)].wait;
    expect(later.all, {_b});
  });
}
