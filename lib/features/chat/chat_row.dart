import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/features/chat/chat_links.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/event_text.dart';
import 'package:obby_mobile/features/chat/message_author.dart';
import 'package:obby_mobile/features/chat/message_gestures.dart';
import 'package:obby_mobile/features/chat/message_reader.dart';
import 'package:obby_mobile/features/chat/preview_card.dart';
import 'package:obby_mobile/features/chat/reactions_bar.dart';
import 'package:obby_mobile/features/chat/reply_quote.dart';
import 'package:obby_mobile/features/chat/waiting_row.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_block.dart';
import 'package:obby_mobile/ui/message_text/message_text.dart';
import 'package:obby_mobile/ui/message_text/short_box.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

const _inset = 16.0;
const _avatarSize = 40.0;
const _gap = 12.0;
const _groupGap = 8.0;
const _mostCharactersInLine = 80;
const _mostLines = 8;

class ChatRow extends StatelessWidget {
  const new(this.line, {required this.scope, super.key});

  final ChatLine line;
  final ChatScope scope;

  @override
  Widget build(BuildContext context) {
    final event = eventTextOf(line, L10n.of(context), scope.parser);
    if (event != null) return _EventRow(event, line.time);
    final message = line.message;
    final written = line.startsGroup
        ? ValueListenableBuilder(
            valueListenable: scope.personOf(message.sender),
            builder: (context, person, _) => _MessageRow(
              line,
              MessageAuthor(message, person, fold: scope.fold),
              scope: scope,
            ),
          )
        : _MessageRow(line, null, scope: scope);
    if (line.send case final send?) {
      return WaitingRow(send, message, scope: scope, child: written);
    }
    final row = line.isMarked ? _FadingMark(child: written) : written;
    return MessageGestures(
      message,
      scope,
      label: line.startsGroup
          ? null
          : '${shownName(message.sender)}, ${timeText(context, line.time)}',
      child: row,
    );
  }
}

/// Shows the reader which message they came for.
class _FadingMark extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(begin: 0.25, end: 0),
    duration: ChatLine.markStays,
    curve: Curves.easeInExpo,
    builder: (context, alpha, child) => ColoredBox(
      color: ObbyColors.of(context).accent.withValues(alpha: alpha),
      child: child,
    ),
    child: child,
  );
}

class _EventRow extends StatelessWidget {
  const new(this.text, this.time);

  final String text;
  final DateTime time;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.fromSTEB(
      _inset + (showsPictures(context) ? _avatarSize + _gap : 0),
      6,
      _inset,
      6,
    ),
    child: Text(
      '$text  ${timeText(context, time)}',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class _MessageRow extends StatelessWidget {
  const new(this.line, this.author, {required this.scope});

  final ChatLine line;

  /// Null in a row that belongs to the one above.
  final MessageAuthor? author;
  final ChatScope scope;

  ChatMessage get _message => line.message;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final isMarked = scope.marksMentions && _message.mentionsMe;
    final width =
        MediaQuery.textScalerOf(context).scale(8) * _mostCharactersInLine;
    return Container(
      margin: EdgeInsets.only(top: author == null ? 0 : _groupGap),
      decoration: isMarked
          ? BoxDecoration(
              color: colors.mention.withValues(alpha: 0.08),
              border: BorderDirectional(
                start: BorderSide(color: colors.mention, width: 3),
              ),
            )
          : null,
      padding: EdgeInsetsDirectional.fromSTEB(
        _inset - (isMarked ? 3 : 0),
        author == null ? 2 : 8,
        _inset,
        isMarked ? 8 : 2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: _gap,
        children: [
          if (showsPictures(context))
            SizedBox(width: _avatarSize, child: _buildAvatar()),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.topStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4,
                  children: _buildContent(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget? _buildAvatar() {
    final author = this.author;
    if (author == null) return null;
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: () => scope.onPerson(_message.sender),
      child: ExcludeSemantics(
        child: CirclePicture(
          builder: scope.avatars,
          metadata: author.metadata,
          fallback: IdentityCircle(
            id: author.id,
            name: author.name,
            size: _avatarSize,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildContent(BuildContext context) {
    final isAction = _message.kind is MessageKindCtcp;
    final author = this.author;
    return [
      if (author != null && !isAction)
        AuthorLine(
          author,
          line.time,
          onPerson: () => scope.onPerson(_message.sender),
        ),
      if (author != null)
        for (final (:icon, :label, :isWarning) in _notesOf(L10n.of(context)))
          _Note(icon, label, isWarning: isWarning),
      if (_message.redacted case final redacted?)
        _Note(Icons.delete_outline_rounded, _deletedText(context, redacted))
      else ...[
        if (_message.invokedBy case final invocation?)
          _Note(Icons.terminal_rounded, _ranText(context, invocation)),
        if (_message.replyTo case final msgid?)
          ReplyQuote(
            line.repliedTo,
            scope,
            onTap: () => scope.onReplyTo(msgid),
          ),
        ..._buildBody(context, isAction ? author : null),
        if (_message.reactions.isNotEmpty) ReactionsBar(_message, scope),
      ],
    ];
  }

  /// Nobody checked this, so we say who claims it.
  static String _ranText(BuildContext context, BotInvocation invocation) {
    final BotInvocation(:nick, :command, :options) = invocation;
    return L10n.of(context).chatRanCommand(
      '\u2068${shownName(['/$command', ...options.values].join(' '))}\u2069',
      '\u2068${shownName(nick)}\u2069',
    );
  }

  List<Widget> _buildBody(BuildContext context, MessageAuthor? actor) =>
      switch (_message.encryption) {
        MessageEncryptionUnreadable() => [
          _Note(Icons.lock_rounded, L10n.of(context).chatEncryptedMessage),
        ],
        MessageEncryptionFile(:final file) => _buildFile(context, file),
        null ||
        MessageEncryptionEncrypted() ||
        MessageEncryptionUnprotected() => _buildSaid(context, actor),
      };

  List<Widget> _buildFile(BuildContext context, EncryptedFile file) {
    final parsed = scope.parser.parse(_message.text);
    Widget text(ParsedMessage said) => _buildText(context, said, null);
    return [
      if (scope.media case final media?)
        media(context, _message, parsed, scope, text: text)
      else ...[
        _Note(Icons.lock_rounded, shownName(file.name)),
        if (_message.text.isNotEmpty) text(parsed),
      ],
    ];
  }

  List<Widget> _buildSaid(BuildContext context, MessageAuthor? actor) {
    final parsed = scope.parser.parse(_message.text);
    Widget text(ParsedMessage said) => _buildText(context, said, actor);
    // The host of a link in an encrypted message would learn that we read it.
    if (_message.encryption != null) return [text(parsed)];
    final preview = switch (_message.linkPreview) {
      final preview? => PreviewCard(
        preview,
        address: parsed.firstLink,
        scope: scope,
      ),
      null => null,
    };
    final media = scope.media;
    return media == null || parsed.links.isEmpty
        ? [text(parsed), ?preview]
        : [
            media(
              context,
              _message,
              parsed,
              scope,
              text: text,
              preview: preview,
            ),
          ];
  }

  Widget _buildText(
    BuildContext context,
    ParsedMessage text,
    MessageAuthor? actor,
  ) {
    final body = MessageText(
      text,
      lead: actor == null ? null : nameSpan(actor, context),
      tail: actor == null
          ? null
          : TextSpan(
              text: '  ${timeText(context, line.time)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
      onLink: (address, shownText) => openChatLink(
        context,
        scope.onIrcLink,
        address,
        shownText,
        onLoad: _message.encryption == null
            ? scope.loaderOf?.call(address)
            : null,
      ),
      channelAction: scope.channelAction,
      emoji: scope.emoji,
    );
    if (!_mayBeLong) return body;
    final style = Theme.of(context).textTheme.bodyLarge!;
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return ShortBox(
      height: lineHeight * _mostLines,
      isAlwaysCut: text.isCut,
      more: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          style: TextButton.styleFrom(
            alignment: AlignmentDirectional.centerStart,
            padding: const EdgeInsetsDirectional.only(end: 12),
          ),
          onPressed: () => showMessageReader(context, _message, scope),
          child: Text(L10n.of(context).chatReadAll),
        ),
      ),
      child: body,
    );
  }

  /// Most messages are short, and those need no button built for them.
  bool get _mayBeLong =>
      _message.text.length > 120 || _message.text.contains('\n');

  String _deletedText(BuildContext context, Redaction redacted) {
    final l10n = L10n.of(context);
    final text = scope.fold(redacted.by) == scope.fold(_message.sender)
        ? l10n.chatDeleted
        : l10n.chatDeletedBy('\u2068${shownName(redacted.by)}\u2069');
    final reason = scope.parser.parse(redacted.reason ?? '').oneLine;
    return reason.isEmpty ? text : '$text (\u2068$reason\u2069)';
  }

  List<({IconData icon, String label, bool isWarning})> _notesOf(L10n l10n) => [
    if (_message case ChatMessage(:final recipient?, :final context))
      (
        icon: Icons.visibility_off_outlined,
        label: context == null
            ? l10n.chatOperatorsOnly
            : l10n.chatWhisperTo('\u2068${shownName(recipient)}\u2069'),
        isWarning: false,
      ),
    if (_message.kind is MessageKindNotice)
      (icon: Icons.campaign_outlined, label: l10n.chatNotice, isWarning: false),
    if (_message.encryption is MessageEncryptionUnprotected)
      (
        icon: Icons.no_encryption_gmailerrorred_outlined,
        label: l10n.chatNotEncrypted,
        isWarning: true,
      ),
  ];
}

class _Note extends StatelessWidget {
  const new(this.icon, this.text, {this.isWarning = false});

  final IconData icon;
  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final color = isWarning ? colors.danger : colors.muted;
    return Text.rich(
      TextSpan(
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: Icon(icon, size: 16, color: color),
            ),
          ),
          TextSpan(text: text),
        ],
      ),
      style: Theme.of(context).textTheme.bodySmall!.copyWith(color: color),
    );
  }
}
