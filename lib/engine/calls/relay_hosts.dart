import 'dart:io' show InternetAddress;

/// The machines in these relay addresses that would see our own address for the
/// first time. [host] and [address] are where our server is.
Set<String> unknownRelays(
  Iterable<String> urls, {
  required String host,
  required InternetAddress? address,
  required List<String> accepted,
}) {
  final known = {host.toLowerCase(), ?address?.address, ...accepted};
  return {
    for (final url in urls)
      if (_hostOf(url) case final relay
          when !known.contains(relay) &&
              !relay.endsWith('.${host.toLowerCase()}'))
        relay,
  };
}

String _hostOf(String url) =>
    Uri.parse('relay://${url.substring(url.indexOf(':') + 1)}').host;
