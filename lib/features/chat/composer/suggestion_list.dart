import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/chat/composer/completion.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Shows the suggestions above [child], the best one next to it.
///
/// They lie over the messages, which would otherwise move with every key.
class SuggestionList extends StatefulWidget {
  const new({
    required this.completion,
    required this.focus,
    required this.onAccept,
    required this.child,
    super.key,
  });

  final Completion completion;

  /// The field. Without the focus there are no suggestions.
  final FocusNode focus;
  final ValueChanged<Suggestion> onAccept;
  final Widget child;

  @override
  State<SuggestionList> createState() => _SuggestionListState();
}

class _SuggestionListState extends State<SuggestionList> {
  static const _mostShown = 5.5;

  final _overlay = OverlayPortalController();
  final _place = LayerLink();
  final _scroll = ScrollController();
  double _rowHeight = kMinInteractiveDimension;
  int _shown = 0;

  Completion get _completion => widget.completion;

  @override
  void initState() {
    super.initState();
    _completion
      ..addListener(_showChosen)
      ..addListener(_toggle);
    widget.focus.addListener(_toggle);
  }

  @override
  void dispose() {
    _completion
      ..removeListener(_showChosen)
      ..removeListener(_toggle);
    widget.focus.removeListener(_toggle);
    _scroll.dispose();
    super.dispose();
  }

  /// While it waits below another page, a new window size would break it.
  void _toggle() {
    final isWanted = _completion.isOpen && widget.focus.hasFocus;
    if (isWanted == _overlay.isShowing) return;
    isWanted ? _overlay.show() : _overlay.hide();
  }

  void _showChosen() {
    if (_shown == _completion.chosen) return;
    _shown = _completion.chosen;
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final end = _shown * _rowHeight;
    final start = end + _rowHeight - position.viewportDimension;
    position.jumpTo(max(start, min(position.pixels, end)));
  }

  @override
  Widget build(BuildContext context) {
    _rowHeight = SuggestionRow.heightOf(context);
    return CompositedTransformTarget(
      link: _place,
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _overlay,
        overlayChildBuilder: (context, layout) => ListenableBuilder(
          listenable: _completion,
          builder: (context, _) => _buildList(context, layout),
        ),
        child: widget.child,
      ),
    );
  }

  Widget _buildList(BuildContext context, OverlayChildLayoutInfo layout) {
    final suggestions = _completion.suggestions;
    final above = MatrixUtils.transformPoint(
      layout.childPaintTransform,
      Offset.zero,
    ).dy;
    final top = MediaQueryData.fromView(View.of(context)).padding.top;
    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _place,
        followerAnchor: Alignment.bottomLeft,
        child: TextFieldTapRegion(
          child: Container(
            width: layout.childSize.width,
            constraints: BoxConstraints(
              maxHeight: min(_mostShown * _rowHeight, above - top),
            ),
            padding: const EdgeInsets.only(bottom: 4),
            child: Material(
              color: ObbyColors.of(context).raised,
              borderRadius: BorderRadius.circular(ObbyRadius.panel),
              clipBehavior: Clip.antiAlias,
              child: ListView.builder(
                // Another word starts at its best suggestion again.
                key: ValueKey(_completion.word),
                controller: _scroll,
                reverse: true,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemExtent: _rowHeight,
                itemCount: suggestions.length,
                itemBuilder: (context, index) => SuggestionRow(
                  suggestions[index],
                  // A finger needs no mark for what a key would accept.
                  isChosen:
                      index == _completion.chosen &&
                      FocusManager.instance.highlightMode == .traditional,
                  onTap: () => widget.onAccept(suggestions[index]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SuggestionRow extends StatelessWidget {
  const new(
    this.suggestion, {
    required this.isChosen,
    required this.onTap,
    this.chosenColor,
    super.key,
  });

  static double heightOf(BuildContext context) =>
      max(kMinInteractiveDimension, MediaQuery.textScalerOf(context).scale(32));

  final Suggestion suggestion;
  final bool isChosen;
  final Color? chosenColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = ObbyColors.of(context);
    final Suggestion(:title, :detail) = suggestion;
    return Semantics(
      button: true,
      selected: isChosen,
      child: Material(
        color: isChosen ? chosenColor ?? colors.chat : Colors.transparent,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                spacing: 12,
                children: [
                  if (title.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: box.maxWidth / (detail.isEmpty ? 1 : 2),
                      ),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelLarge!.mono,
                      ),
                    ),
                  if (detail.isNotEmpty)
                    Flexible(
                      child: Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: title.isEmpty ? text.bodyMedium : text.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
