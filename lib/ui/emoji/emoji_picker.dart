import 'dart:math';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/emoji/emoji_search.dart';
import 'package:obby_mobile/ui/sheets/obby_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:unicode_emojis/unicode_emojis.dart';

const _mostRecent = 24;
const _tones = 5;

/// Opens the picker on its own and returns the emoji the reader picked.
Future<String?> pickEmoji(
  BuildContext context, {
  required ValueNotifier<List<String>> recent,
  required ValueNotifier<int> tone,
  Set<String> chosen = const {},
}) => showObbyListSheet(
  context,
  builder: (context, scroll) => EmojiPicker(
    recent: recent,
    tone: tone,
    chosen: chosen,
    scroll: scroll,
    onPick: (emoji) => Navigator.pop(context, emoji),
  ),
);

/// Every emoji, the recent ones first. It fills the space it gets.
class EmojiPicker extends StatefulWidget {
  const new({
    required this.recent,
    required this.tone,
    required this.onPick,
    this.chosen = const {},
    this.scroll,
    super.key,
  });

  /// The last ones picked, newest first. The picker adds to it.
  final ValueNotifier<List<String>> recent;

  /// The skin tone from 1 to 5, or 0 for none. The picker changes it.
  final ValueNotifier<int> tone;
  final ValueChanged<String> onPick;

  /// Marked, for example because we reacted with them.
  final Set<String> chosen;
  final ScrollController? scroll;

  @override
  State<EmojiPicker> createState() => _EmojiPickerState();
}

/// A shown emoji and what a screen reader calls it.
typedef _Cell = ({String emoji, String name});

/// One line of the grid: the title of a group, or some of its emoji.
typedef _Line = ({String? title, List<_Cell> cells});

class _EmojiPickerState extends State<EmojiPicker> {
  late final ScrollController _scroll = widget.scroll ?? ScrollController();
  final _query = TextEditingController();

  /// Picking does not move what is under the finger, so a new recent one shows
  /// up the next time.
  late final List<String> _recent = widget.recent.value;

  /// The lines of the last build, which the keyboard and a dragged sheet ask
  /// for again in every frame.
  ({(String, int, int, String) of, List<_Line> lines})? _built;

  @override
  void dispose() {
    _query.dispose();
    if (widget.scroll == null) _scroll.dispose();
    super.dispose();
  }

  void _pick(String emoji) {
    widget.recent.value = [
      emoji,
      ...widget.recent.value.where((other) => other != emoji),
    ].take(_mostRecent).toList();
    widget.onPick(emoji);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_query, widget.tone]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final size = max(
          kMinInteractiveDimension,
          MediaQuery.textScalerOf(context).scale(_Cells.fontSize) * 1.5,
        );
        final columns = max(1, (constraints.maxWidth - 16) ~/ size);
        final lines = _linesOf(L10n.of(context), columns);
        return Column(
          children: [
            _buildSearch(context),
            if (_query.text.trim().isEmpty)
              _Groups(lines: lines, lineHeight: size, scroll: _scroll),
            Expanded(
              child: lines.isEmpty
                  ? Center(child: Text(L10n.of(context).emojiNoResults))
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      keyboardDismissBehavior: .onDrag,
                      itemExtent: size,
                      itemCount: lines.length,
                      itemBuilder: (context, index) => switch (lines[index]) {
                        (:final title?, cells: _) => _Title(title),
                        (title: null, :final cells) => _Cells(
                          cells,
                          columns: columns,
                          chosen: widget.chosen,
                          onPick: _pick,
                        ),
                      },
                    ),
            ),
          ],
        );
      },
    ),
  );

  Widget _buildSearch(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 0),
    child: Row(
      spacing: 4,
      children: [
        Expanded(
          child: TextField(
            controller: _query,
            onChanged: (_) {
              if (_scroll.hasClients) _scroll.jumpTo(0);
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              fillColor: ObbyColors.of(context).chat,
              hintText: L10n.of(context).emojiSearch,
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
        ),
        IconButton(
          tooltip: L10n.of(context).emojiChangeSkinTone,
          onPressed: () =>
              widget.tone.value = (widget.tone.value + 1) % (_tones + 1),
          icon: Text(
            tinted(_hand, widget.tone.value),
            style: const TextStyle(fontSize: _Cells.fontSize),
          ),
        ),
      ],
    ),
  );

  static final Emoji _hand = UnicodeEmojis.allEmojis.firstWhere(
    (emoji) => emoji.shortName == 'hand',
  );

  List<_Line> _linesOf(L10n l10n, int columns) {
    final of = (
      _query.text.trim(),
      widget.tone.value,
      columns,
      l10n.localeName,
    );
    if (_built case final built? when built.of == of) return built.lines;
    final lines = of.$1.isEmpty
        ? _groupsOf(l10n, columns)
        : _rowsOf(_cellsOf(findEmoji(of.$1)), columns);
    _built = (of: of, lines: lines);
    return lines;
  }

  List<_Line> _groupsOf(L10n l10n, int columns) => [
    if (_recent.isNotEmpty) ...[
      (title: l10n.emojiRecent, cells: const []),
      ..._rowsOf([
        for (final emoji in _recent) (emoji: emoji, name: emoji),
      ], columns),
    ],
    for (final MapEntry(key: group, value: emoji) in _byGroup.entries) ...[
      (title: _nameOf(l10n, group), cells: const []),
      ..._rowsOf(_cellsOf(emoji), columns),
    ],
  ];

  List<_Cell> _cellsOf(Iterable<Emoji> emoji) => [
    for (final one in emoji)
      (emoji: tinted(one, widget.tone.value), name: one.name),
  ];

  static final Map<Category, List<Emoji>> _byGroup = shownEmoji.groupListsBy(
    (emoji) => emoji.category,
  );

  static List<_Line> _rowsOf(List<_Cell> cells, int columns) => [
    for (final row in cells.slices(columns)) (title: null, cells: row),
  ];
}

/// Jumps to a group, and marks the one that is at the top.
class _Groups extends StatelessWidget {
  const new({
    required this.lines,
    required this.lineHeight,
    required this.scroll,
  });

  final List<_Line> lines;
  final double lineHeight;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final starts = [
      for (final (index, line) in lines.indexed)
        if (line.title != null) index,
    ];
    final icons = [
      if (starts.length > Category.values.length) Icons.schedule_rounded,
      ...Category.values.map(_iconOf),
    ];
    return ListenableBuilder(
      listenable: scroll,
      builder: (context, _) {
        final top = scroll.hasClients
            ? (scroll.offset / lineHeight).round()
            : 0;
        final current = max(0, starts.lastIndexWhere((start) => start <= top));
        return SizedBox(
          height: kMinInteractiveDimension,
          child: LayoutBuilder(
            builder: (context, constraints) => ListView(
              scrollDirection: Axis.horizontal,
              itemExtent: max(
                kMinInteractiveDimension,
                constraints.maxWidth / starts.length,
              ),
              children: [
                for (final (index, start) in starts.indexed)
                  IconButton(
                    tooltip: lines[start].title,
                    isSelected: index == current,
                    icon: Icon(icons[index]),
                    onPressed: () => scroll.jumpTo(
                      min(start * lineHeight, scroll.position.maxScrollExtent),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Title extends StatelessWidget {
  const new(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      alignment: AlignmentDirectional.bottomStart,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
      child: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleSmall,
      ),
    ),
  );
}

class _Cells extends StatelessWidget {
  const new(
    this.cells, {
    required this.columns,
    required this.chosen,
    required this.onPick,
  });

  static const fontSize = 26.0;

  final List<_Cell> cells;
  final int columns;
  final Set<String> chosen;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (:emoji, :name) in cells)
        Expanded(
          child: Semantics(
            button: true,
            selected: chosen.contains(emoji),
            label: name,
            excludeSemantics: true,
            onTap: () => onPick(emoji),
            child: Material(
              type: MaterialType.button,
              color: chosen.contains(emoji)
                  ? ObbyColors.of(context).accent.withValues(alpha: 0.3)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(ObbyRadius.control),
              child: InkWell(
                borderRadius: BorderRadius.circular(ObbyRadius.control),
                onTap: () => onPick(emoji),
                child: Center(
                  child: Text(
                    emoji,
                    style: const TextStyle(
                      fontSize: fontSize,
                      height: 1,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      if (cells.length < columns) Spacer(flex: columns - cells.length),
    ],
  );
}

IconData _iconOf(Category group) => switch (group) {
  Category.smileysAndEmotion => Icons.emoji_emotions_outlined,
  Category.peopleAndBody => Icons.emoji_people_rounded,
  Category.animalsAndNature => Icons.pets_outlined,
  Category.foodAndDrink => Icons.lunch_dining_outlined,
  Category.travelAndPlaces => Icons.directions_car_outlined,
  Category.activities => Icons.sports_soccer_rounded,
  Category.objects => Icons.lightbulb_outline_rounded,
  Category.symbols => Icons.emoji_symbols_rounded,
  Category.flags => Icons.flag_outlined,
};

String _nameOf(L10n l10n, Category group) => switch (group) {
  Category.smileysAndEmotion => l10n.emojiSmileys,
  Category.peopleAndBody => l10n.emojiPeople,
  Category.animalsAndNature => l10n.emojiNature,
  Category.foodAndDrink => l10n.emojiFood,
  Category.travelAndPlaces => l10n.emojiTravel,
  Category.activities => l10n.emojiActivities,
  Category.objects => l10n.emojiObjects,
  Category.symbols => l10n.emojiSymbols,
  Category.flags => l10n.emojiFlags,
};
