import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/theme/readable_color.dart';

final _hexColor = RegExp(r'^#?([0-9a-fA-F]{6})$');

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

  TextStyle styleOf(BuildContext context) {
    final chosen = _hexColor.firstMatch(metadata['color'] ?? '')?[1];
    final colors = ObbyColors.of(context);
    return Theme.of(context).textTheme.titleMedium!.mono.copyWith(
      color: readableOn(
        chosen == null
            ? Color.lerp(ObbyColors.identityOf(id), colors.text, 0.3)!
            : Color(0xFF000000 | int.parse(chosen, radix: 16)),
        colors.chat,
      ),
    );
  }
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
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    Widget badge(IconData icon, String label) =>
        Icon(icon, size: 16, color: colors.muted, semanticLabel: label);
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
          if (author.isVerified)
            badge(Icons.verified_outlined, l10n.chatVerified),
          if (author.isBot) badge(Icons.smart_toy_outlined, l10n.chatBot),
          if (author.isOperator)
            badge(Icons.shield_outlined, l10n.chatOperator),
          MessageTime(time),
        ],
      ),
    );
  }
}
