import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What the engine can do and the app does not offer yet. Take a command out
/// when a screen sends it.
const _unused = {
  'CommandJoin',
  'CommandPart',
  'CommandSend',
  'CommandSetNick',
  'CommandSetTopic',
  'CommandSetAway',
  'CommandSetTyping',
  'CommandAddReaction',
  'CommandRemoveReaction',
  'CommandRedactMessage',
  'CommandMarkRead',
  'CommandHistory',
  'CommandKick',
  'CommandSetMode',
  'CommandSetNamedMode',
  'CommandRequestModes',
  'CommandListMasks',
  'CommandListChannels',
  'CommandInvite',
  'CommandSetRealname',
  'CommandFetchMetadata',
  'CommandSetMetadata',
  'CommandSubscribeMetadata',
  'CommandWhois',
  'CommandRenameChannel',
  'CommandCreateInviteLink',
  'CommandListInviteLinks',
  'CommandDeleteInviteLink',
  'CommandRedeemInviteCode',
  'CommandGenerateToken',
  'CommandRegisterPush',
  'CommandUnregisterPush',
  'CommandWatchNicks',
  'CommandUnwatchNicks',
  'CommandSendVoiceSignal',
  'CommandRequestCallOffer',
  'CommandAnswerLogin',
  'CommandRegister',
  'CommandVerify',
  'CommandRequestRecovery',
  'CommandConfirmRecovery',
  'CommandSetPassword',
  'CommandManageTwoFactor',
  'CommandSetPersistence',
  'CommandManageBouncer',
  'CommandSendRawLine',
  'CommandEncryption',
  'CommandResetEncryptionIdentity',
};

void main() {
  test('this list of unused commands is right', () {
    final config = jsonDecode(
      File('.dart_tool/package_config.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final engine = (config['packages']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .firstWhere((package) => package['name'] == 'obby_client');
    final root = Uri.base
        .resolve('.dart_tool/')
        .resolve('${engine['rootUri']}/');
    final model = File.fromUri(root.resolve('lib/src/model.dart'))
        .readAsStringSync();
    final commands = {
      for (final match in RegExp(
        r'^class (\w+) extends Command\b',
        multiLine: true,
      ).allMatches(model))
        match[1]!,
    };
    expect(commands, contains('CommandJoin'));

    final app = [
      for (final file
          in Directory('lib')
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.dart'))
              // The connections handle commands and send only a few.
              .where((file) => !file.path.endsWith('engine/session.dart')))
        file.readAsStringSync(),
    ].join('\n');
    final unused = {
      for (final command in commands)
        if (!RegExp('\\b$command\\(').hasMatch(app)) command,
    };
    expect(unused, _unused);
  });
}
