import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:obby_mobile/features/media/server_media.dart';
import 'package:obby_mobile/features/media/viewer/media_actions.dart';
import 'package:obby_mobile/features/media/viewer/zoomable_picture.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/motion.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// The name of what shows a picture or a video over the whole screen.
Future<void> showPictureViewer(BuildContext context, PictureViewer viewer) =>
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (_, _, _) => viewer,
      ),
    );

/// Shows [pictures] one by one over the whole screen, from the one at [first].
class PictureViewer extends StatefulWidget {
  const new(
    this.pictures, {
    required this.first,
    required this.gate,
    required this.changes,
    required this.allowed,
    required this.onLink,
    required this.onRetry,
    super.key,
  });

  final List<LinkedMedia> pictures;
  final int first;
  final Gate gate;

  /// What may load now, or null once a picture is gone or not allowed any more.
  /// [changes] tells when that is something else.
  final AllowedMedia? Function(LinkedMedia picture) allowed;
  final Listenable changes;

  /// Asks what to do with the address of a picture.
  final void Function(BuildContext context, LinkedMedia picture) onLink;

  /// Loads a picture again that failed. The link is where its address
  /// leads now, when that is why.
  final void Function(
    BuildContext context,
    LinkedMedia picture,
    ChatLink? movedTo,
  )
  onRetry;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer>
    with SingleTickerProviderStateMixin {
  static const _farEnough = 120.0;
  static const _fastEnough = 800.0;
  static final ThemeData _theme = obbyTheme(Brightness.dark);

  late final PageController _pages = PageController(initialPage: widget.first);
  late int _index = widget.first;

  /// How far a finger pulled the picture down, or up when it is negative.
  late final AnimationController _pull = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );
  bool _areBarsShown = true;
  bool _isZoomed = false;
  int _fingers = 0;
  Size? _screen;

  LinkedMedia get _picture => widget.pictures[_index];

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_onChange);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final screen = MediaQuery.sizeOf(context);
    // A picture is shown as a whole again on a screen of another size.
    if (screen != _screen) _isZoomed = false;
    _screen = screen;
  }

  void _onChange() => setState(() {});

  @override
  void dispose() {
    widget.changes.removeListener(_onChange);
    _pages.dispose();
    _pull.dispose();
    super.dispose();
  }

  void _go(int step) {
    final target = _index + step;
    if (target < 0 || target >= widget.pictures.length) return;
    if (reducesMotion(context)) {
      _pages.jumpToPage(target);
    } else {
      _pages.animateToPage(
        target,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _countFingers(int change) {
    final hadTwo = _fingers > 1;
    _fingers += change;
    if (hadTwo == _fingers > 1) return;
    if (!hadTwo && _pull.value != 0) unawaited(_letGo());
    setState(() {});
  }

  /// The chat is only drawn while something of it can be seen.
  void _showChat({required bool isShown}) =>
      ModalRoute.of(context)!.overlayEntries.first.opaque = !isShown;

  void _onPull(DragUpdateDetails details) => _pull.value += details.delta.dy;

  Future<void> _onPullEnd(DragEndDetails details) async {
    final speed = details.velocity.pixelsPerSecond.dy;
    final isFlung = speed.abs() > _fastEnough && speed.sign == _pull.value.sign;
    if (isFlung || _pull.value.abs() > _farEnough) {
      Navigator.pop(context);
    } else {
      await _letGo();
    }
  }

  Future<void> _letGo() async {
    await _pull.animateTo(
      0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
    // A viewer that closes needs the chat behind it.
    if (mounted && _pull.value == 0 && ModalRoute.of(context)!.isActive) {
      _showChat(isShown: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isRightToLeft = Directionality.of(context) == TextDirection.rtl;
    return Theme(
      data: _theme,
      child: AnnotatedRegion(
        value: SystemUiOverlayStyle.light,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.pop(context),
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                _go(isRightToLeft ? 1 : -1),
            const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                _go(isRightToLeft ? -1 : 1),
          },
          child: Focus(
            autofocus: true,
            child: ScaffoldMessenger(
              child: AnimatedBuilder(
                animation: _pull,
                builder: (context, pages) => Scaffold(
                  backgroundColor: Colors.black.withValues(
                    alpha: (1 - _pull.value.abs() / 400).clamp(0, 1),
                  ),
                  extendBody: true,
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      Transform.translate(
                        offset: Offset(0, _pull.value),
                        child: pages,
                      ),
                      Align(
                        alignment: Alignment.topCenter,
                        child: _Bar(
                          isShown: _areBarsShown && _pull.value == 0,
                          child: SafeArea(
                            bottom: false,
                            child: _buildTop(context),
                          ),
                        ),
                      ),
                    ],
                  ),
                  // What we say about a button appears above this.
                  bottomNavigationBar: _Bar(
                    isShown: _areBarsShown && _pull.value == 0,
                    child: SafeArea(top: false, child: _buildBottom(context)),
                  ),
                ),
                child: _buildPages(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPages() {
    final canPull = !_isZoomed && _fingers < 2;
    return Listener(
      onPointerDown: (_) => _countFingers(1),
      onPointerUp: (_) => _countFingers(-1),
      onPointerCancel: (_) => _countFingers(-1),
      child: GestureDetector(
        excludeFromSemantics: true,
        onVerticalDragStart: canPull ? (_) => _showChat(isShown: true) : null,
        onVerticalDragUpdate: canPull ? _onPull : null,
        onVerticalDragEnd: canPull ? _onPullEnd : null,
        child: PageView.builder(
          controller: _pages,
          // Two fingers and a finger on a zoomed picture move the picture.
          physics: canPull ? null : const NeverScrollableScrollPhysics(),
          itemCount: widget.pictures.length,
          onPageChanged: (index) => setState(() {
            _index = index;
            _isZoomed = false;
          }),
          itemBuilder: _buildPage,
        ),
      ),
    );
  }

  Widget _buildPage(BuildContext context, int index) {
    final picture = widget.pictures[index];
    void onTap() => setState(() => _areBarsShown = !_areBarsShown);
    return switch (widget.allowed(picture)) {
      (:final url, :final tries) => ZoomablePicture(
        url,
        // One that failed starts over when the reader asks again.
        key: ValueKey((index, url, tries)),
        text: calledIn(picture) ?? L10n.of(context).mediaImage,
        gate: widget.gate,
        onTap: onTap,
        onRetry: (movedTo) => widget.onRetry(context, picture, movedTo),
        onZoom: ({required isZoomed}) {
          if (index != _index || isZoomed == _isZoomed) return;
          setState(() => _isZoomed = isZoomed);
        },
      ),
      null => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(child: Text(L10n.of(context).mediaNotLoaded)),
      ),
    };
  }

  Widget _buildTop(BuildContext context) {
    final l10n = L10n.of(context);
    final count = widget.pictures.length;
    return Row(
      children: [
        IconButton(
          tooltip: l10n.mediaClose,
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        const Spacer(),
        if (count > 1) ...[
          Text(
            '${_index + 1} / $count',
            semanticsLabel: l10n.mediaPosition(_index + 1, count),
          ),
          IconButton(
            tooltip: l10n.mediaPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: _index > 0 ? () => _go(-1) : null,
          ),
          IconButton(
            tooltip: l10n.mediaNext,
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: _index < count - 1 ? () => _go(1) : null,
          ),
        ],
      ],
    );
  }

  Widget _buildBottom(BuildContext context) {
    final l10n = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final LinkedMedia(:file, :fileName, :message) = _picture;
    final ChatMessage(:sender, :key) = message;
    final time = DateTime.fromMillisecondsSinceEpoch(key.timeMs);
    final day = MaterialLocalizations.of(context).formatMediumDate(time);
    final caption = Padding(
      padding: const EdgeInsetsDirectional.only(start: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            shownName(sender),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodyMedium,
          ),
          Text(
            '$day, ${TimeOfDay.fromDateTime(time).format(context)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.bodySmall,
          ),
        ],
      ),
    );
    final buttons = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        // Nobody else can open what is at the address of an encrypted file.
        if (file == null)
          IconButton(
            tooltip: l10n.linkOpen,
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: () => widget.onLink(context, _picture),
          ),
        if (widget.allowed(_picture) case (:final url, :final tries))
          MediaActions(
            url,
            key: ValueKey((_index, url, tries)),
            name: fileName,
            gate: widget.gate,
            isPicture: true,
          ),
      ],
    );
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return isLargeText
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [caption, buttons],
          )
        : Row(
            children: [
              Expanded(child: caption),
              buttons,
            ],
          );
  }
}

/// What can be done, over an edge of the picture.
class _Bar extends StatelessWidget {
  const new({required this.isShown, required this.child});

  final bool isShown;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !isShown,
    child: ExcludeFocus(
      excluding: !isShown,
      child: AnimatedOpacity(
        opacity: isShown ? 1 : 0,
        duration: Duration(milliseconds: reducesMotion(context) ? 0 : 150),
        child: ColoredBox(color: Colors.black87, child: child),
      ),
    ),
  );
}
