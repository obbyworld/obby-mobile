import 'dart:convert';
import 'dart:io';

/// Copies the public server list into the assets, without what changes by the
/// hour.
Future<void> main() async {
  final client = HttpClient();
  final request = await client.getUrl(
    Uri.https(
      'raw.githubusercontent.com',
      '/obbyworld/server-list/refs/heads/main/servers.json',
    ),
  );
  final response = await request.close();
  if (response.statusCode != HttpStatus.ok) {
    stderr.writeln('The list answered ${response.statusCode}.');
    exit(1);
  }
  final list = jsonDecode(await utf8.decodeStream(response)) as List<Object?>;
  client.close();
  final servers = [
    for (final entry in list.cast<Map<String, Object?>>())
      {
        for (final key in ['name', 'description', 'ircs']) key: ?entry[key],
      },
  ];
  File('assets/servers.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(servers)}\n',
  );
  stdout.writeln('Saved ${servers.length} servers.');
}
