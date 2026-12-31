import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/db/history_model.dart';
import 'package:obby_mobile/data/db/history_search.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/engine/session.dart';
import 'package:obby_mobile/features/chat/search/search_result.dart';
import 'package:obby_mobile/features/chat/search/search_text.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/message_parser.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/panes/pane_scope.dart';

enum _Scope { chat, server, everywhere }

/// Finds what was said, in what we have first.
class SearchPane extends StatefulWidget {
  const new({
    required this.session,
    required this.chat,
    required this.onOpen,
    required this.onClose,
    required this.sessionOf,
    required this.nameOf,
    required this.serverNameOf,
    required this.avatarsOf,
    super.key,
  });

  final Session session;

  /// The chat that the reader came from.
  final String chat;
  final void Function(Session session, SearchHit hit) onOpen;
  final VoidCallback onClose;

  /// Null for a server that we no longer have.
  final Session? Function(ChatKey chat) sessionOf;
  final String Function(Session session, ChatKey chat) nameOf;
  final String Function(Session session) serverNameOf;
  final AvatarBuilder Function(Session session) avatarsOf;

  @override
  State<SearchPane> createState() => _SearchPaneState();
}

class _SearchPaneState extends State<SearchPane> {
  /// What a filter starts with, as the reader would type it.
  static const _filters = [
    'from:',
    'in:',
    'mentions:me',
    'has:link',
    'after:',
    'before:',
  ];
  static const _mostPages = 40;

  final _query = TextEditingController();
  final _focus = FocusNode();
  final _parser = MessageParser(linkLabel: ChatLink.labelOf);
  _Scope _scope = .chat;
  Timer? _typing;

  /// What [_hits] answer, or null while nothing is asked.
  HistorySearch? _search;
  List<SearchHit> _hits = const [];
  MessagePlace? _next;
  bool _isReading = false;

  bool _isAskingServer = false;
  bool _serverHasMore = true;

  Session get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _query.addListener(_onTyped);
    // The keyboard comes once the pane is in place.
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onTyped() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 150), _start);
  }

  void _start() {
    final here = _session.keyOf(widget.chat);
    final search = searchOf(
      _query.text,
      chat: _scope == .chat ? here : null,
      network: _scope == .server ? here.network : null,
      chatNamed: _chatNamed,
    );
    setState(() {
      _search = search;
      _hits = const [];
      _next = null;
    });
    if (search != null) unawaited(_read(search));
  }

  ChatKey? _chatNamed(String name) {
    final names = {_session.fold(name), _session.fold('#$name')};
    return _session.targets.value
        .where((it) => names.contains(_session.fold(it.name)))
        .map((it) => _session.keyOf(it.name))
        .firstOrNull;
  }

  /// Adds the page from [from] on, or starts over.
  Future<void> _read(HistorySearch search, {MessagePlace? from}) async {
    _isReading = true;
    final page = await _session.search(search, from: from);
    if (!mounted || search != _search) return;
    setState(() {
      _isReading = false;
      _hits = [
        if (from != null) ..._hits,
        // One from a server that we no longer have leads nowhere.
        for (final hit in page.hits)
          if (widget.sessionOf(hit.chat) != null) hit,
      ];
      _next = page.next;
    });
  }

  void _pick(_Scope scope) {
    _scope = scope;
    _start();
  }

  void _add(String filter) {
    final before = _query.text.trimRight();
    final text = '$before $filter${filter.endsWith(':') ? '' : ' '}'.trimLeft();
    _query.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  /// Gets what the server has from before our oldest message, page by page.
  Future<void> _askServer() async {
    setState(() => _isAskingServer = true);
    final timeline = _session.timelineOf(widget.chat);
    for (var page = 0; page < _mostPages && _isAskingServer; page++) {
      final known = await timeline.after((timeMs: 0, id: 0), limit: 1);
      final answer = await timeline.ask(switch (known.messages.firstOrNull) {
        final oldest? => HistoryRangeBefore(
          at: HistoryPoint(
            msgid: oldest.message.msgid,
            timeMs: oldest.message.key.timeMs,
          ),
        ),
        null => const HistoryRangeLatest(),
      });
      if (!mounted) return;
      if (answer is! ObbyEventHistoryPage || answer.isEmpty) {
        _serverHasMore = false;
        break;
      }
      if (_search case final search?) {
        await _read(search, from: _next ?? _hits.lastOrNull?.message.place);
      }
      // A server takes many questions at once for a flood.
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
    }
    setState(() => _isAskingServer = false);
  }

  bool get _mayAskServer {
    final ClientState(:phase, :caps) = _session.state.value;
    return _scope == .chat &&
        _serverHasMore &&
        phase == .registered &&
        caps.any((cap) => cap.name.endsWith('chathistory'));
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _buildField(context),
      _buildScopes(context),
      if (_isAskingServer) const LinearProgressIndicator(),
      Expanded(
        child: _search == null ? _buildFilters() : _buildResults(context),
      ),
    ],
  );

  Widget _buildField(BuildContext context) {
    final l10n = L10n.of(context);
    final panes = PaneScope.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 16, 8),
      child: Row(
        children: [
          if (panes.sideDocked)
            CloseButton(onPressed: widget.onClose)
          else
            BackButton(onPressed: panes.controller.back),
          Expanded(
            child: TextField(
              controller: _query,
              focusNode: _focus,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(hintText: l10n.searchMessages),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScopes(BuildContext context) {
    final l10n = L10n.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final scope in _Scope.values)
            ChoiceChip(
              label: OneLine(switch (scope) {
                .chat => widget.nameOf(_session, _session.keyOf(widget.chat)),
                .server => widget.serverNameOf(_session),
                .everywhere => l10n.searchEverywhere,
              }),
              selected: scope == _scope,
              onSelected: (_) => _pick(scope),
            ),
        ],
      ),
    );
  }

  Widget _buildFilters() => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final filter in _filters)
          ActionChip(label: Text(filter), onPressed: () => _add(filter)),
      ],
    ),
  );

  Widget _buildResults(BuildContext context) {
    final search = _search!;
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _hits.length + 1,
      itemBuilder: (context, index) {
        if (index == _hits.length) return _buildEnd(context);
        final hit = _hits[index];
        final session = widget.sessionOf(hit.chat);
        if (session == null) return const SizedBox.shrink();
        return SearchResult(
          hit.message.message,
          search: search,
          parser: _parser,
          place: [
            if (hit.chat != search.chat) widget.nameOf(session, hit.chat),
            if (_scope == .everywhere) widget.serverNameOf(session),
          ],
          person: session.personOf(hit.message.message.sender),
          fold: session.fold,
          avatars: widget.avatarsOf(session),
          onTap: () => widget.onOpen(session, hit),
        );
      },
    );
  }

  Widget _buildEnd(BuildContext context) {
    final l10n = L10n.of(context);
    if (_next case final next?) {
      if (!_isReading) unawaited(_read(_search!, from: next));
      return const SizedBox(height: 64);
    }
    if (_isReading) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          if (_hits.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  l10n.searchNoMatch,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ),
          if (_isAskingServer)
            TextButton(
              onPressed: () => setState(() => _isAskingServer = false),
              child: Text(l10n.searchStop),
            )
          else if (_mayAskServer)
            TextButton(
              onPressed: () => unawaited(_askServer()),
              child: Text(l10n.searchOlder, textAlign: TextAlign.center),
            ),
          if (_scope != .everywhere)
            TextButton(
              onPressed: () => _pick(_Scope.values[_scope.index + 1]),
              child: Text(l10n.searchMoreChats, textAlign: TextAlign.center),
            ),
        ],
      ),
    );
  }
}
