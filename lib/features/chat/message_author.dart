import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/ui/avatar/person_name.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Who wrote a message, with what the server knows about them now.
@immutable
final class MessageAuthor {
  factory(
    ChatMessage message,
    Person? person, {
    required CaseFolded Function(String nick) fold,
  }) {
    final account = message.account;
    // The nick may belong to somebody else by now.
    final isSomeoneElse =
        account != null &&
        person?.account != null &&
        fold(account) != fold(person!.account!);
    return MessageAuthor._(
      message,
      isSomeoneElse ? null : person,
      id: fold(message.sender),
      isVerified: account != null && fold(account) == fold(message.sender),
    );
  }

  const new _(
    this._message,
    this._person, {
    required this.id,
    required this.isVerified,
  });

  final ChatMessage _message;
  final Person? _person;

  /// The folded nick.
  final String id;

  /// Whether they were logged in to the account that has their nick.
  final bool isVerified;

  Map<String, String> get metadata => _person?.metadata ?? const {};
  String get nick => shownName(_message.sender);
  String? get _displayName => displayNameIn(metadata);
  String get name => _displayName ?? nick;
  bool get isRenamed => _displayName != null && _displayName != nick;
  bool get isBot => _person?.bot == true || _message.tags.containsKey('bot');
  bool get isOperator => _person?.operator == true;

  TextStyle styleOf(BuildContext context) => nameStyleOf(
    context,
    id: id,
    chose: metadata['color'],
    surface: ObbyColors.of(context).chat,
  );
}

/// The name inside a sentence, which it cannot turn around.
TextSpan nameSpan(MessageAuthor author, BuildContext context) => TextSpan(
  children: [
    const TextSpan(text: '\u2068'),
    TextSpan(text: author.name, style: author.styleOf(context)),
    const TextSpan(text: '\u2069 '),
  ],
);

String fullTimeText(BuildContext context, DateTime time) =>
    '${MaterialLocalizations.of(context).formatFullDate(time)}, '
    '${timeText(context, time)}';

String timeText(BuildContext context, DateTime time) =>
    TimeOfDay.fromDateTime(time).format(context);

class MessageTime extends StatelessWidget {
  const new(this.time, {super.key});

  final DateTime time;

  @override
  Widget build(BuildContext context) => Text(
    timeText(context, time),
    maxLines: 1,
    style: Theme.of(context).textTheme.bodySmall,
  );
}

/// The name above the first message of a group.
class AuthorLine extends StatelessWidget {
  const new(this.author, this.time, {required this.onPerson, super.key});

  final MessageAuthor author;
  final DateTime time;
  final VoidCallback onPerson;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: onPerson,
      child: Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OneLine(author.name, style: author.styleOf(context)),
          if (author.isRenamed)
            OneLine(
              author.nick,
              style: Theme.of(context).textTheme.bodySmall!.mono,
            ),
          if (author.isVerified || author.isBot || author.isOperator)
            PersonBadges(
              isVerified: author.isVerified,
              isBot: author.isBot,
              isOperator: author.isOperator,
            ),
          MessageTime(time),
        ],
      ),
    );
  }
}
