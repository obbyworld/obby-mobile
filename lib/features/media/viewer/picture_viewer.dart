import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/chat_link.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/data/media/hand_over.dart';
import 'package:obby_mobile/data/net/gate.dart';
import 'package:obby_mobile/data/net/gate_failure.dart';
import 'package:obby_mobile/data/net/media_cache.dart';
import 'package:obby_mobile/features/media/message_media.dart';
import 'package:obby_mobile/features/media/viewer/zoomable_picture.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/motion.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Shows [pictures] one by one over the whole screen, from the one at [first].
Future<void> showPictureViewer(
  BuildContext context, {
  required List<LinkedPicture> pictures,
  required int first,
  required Gate gate,
  required void Function(BuildContext context, LinkedPicture picture) onLink,
}) => Navigator.of(context, rootNavigator: true).push(
  PageRouteBuilder<void>(
    fullscreenDialog: true,
    transitionsBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (_, _, _) =>
        PictureViewer(pictures, first: first, gate: gate, onLink: onLink),
  ),
);

class PictureViewer extends StatefulWidget {
  const new(
    this.pictures, {
    required this.first,
    required this.gate,
    required this.onLink,
    super.key,
  });

  final List<LinkedPicture> pictures;
  final int first;
  final Gate gate;

  /// Asks what to do with the address of a picture.
  final void Function(BuildContext context, LinkedPicture picture) onLink;

  @override
  State<PictureViewer> createState() => _PictureViewerState();
}

class _PictureViewerState extends State<PictureViewer>
    with SingleTickerProviderStateMixin {
  static const _farEnough = 120.0;
  static const _fastEnough = 800.0;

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
  bool _isBusy = false;
  final _messenger = GlobalKey<ScaffoldMessengerState>();

  LinkedPicture get _picture => widget.pictures[_index];

  @override
  void dispose() {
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

  /// Gives the picture to [action], and says what came of it when [done] has a
  /// text for that.
  Future<void> _handOver(
    Future<HandOver> Function(GatedFile picture, String name) action, {
    required String failed,
    String? done,
  }) async {
    if (_isBusy) return;
    _isBusy = true;
    final LinkedPicture(:link, :allowed) = _picture;
    final l10n = L10n.of(context);
    String? note;
    try {
      final name = link is WebLink ? link.fileName : '';
      note = switch (await action(await widget.gate.fetch(allowed.url), name)) {
        HandOver.done => done,
        HandOver.notAllowed => l10n.mediaNoPhotoAccess,
        HandOver.failed => failed,
      };
    } on GateException {
      note = l10n.mediaNotLoaded;
    } finally {
      _isBusy = false;
    }
    if (note == null || !mounted) return;
    _messenger.currentState!.showSnackBar(
      SnackBar(content: Text(note), duration: const Duration(seconds: 2)),
    );
  }

  void _save() {
    final l10n = L10n.of(context);
    unawaited(
      _handOver(savePicture, done: l10n.mediaSaved, failed: l10n.mediaNotSaved),
    );
  }

  void _share(BuildContext button) {
    final box = button.findRenderObject()! as RenderBox;
    final from = box.localToGlobal(Offset.zero) & box.size;
    unawaited(
      _handOver(
        (picture, name) => sharePicture(picture, name, from: from),
        failed: L10n.of(context).mediaFailed,
      ),
    );
  }

  void _copy() {
    final l10n = L10n.of(context);
    unawaited(
      _handOver(
        (picture, _) => copyPicture(picture, widget.gate.room),
        done: l10n.messageCopied,
        failed: l10n.mediaFailed,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isRightToLeft = Directionality.of(context) == TextDirection.rtl;
    return Theme(
      data: obbyTheme(Brightness.dark),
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
              key: _messenger,
              child: AnimatedBuilder(
                animation: _pull,
                builder: (context, pages) => Scaffold(
                  backgroundColor: Colors.black.withValues(
                    alpha: (1 - _pull.value.abs() / 400).clamp(0, 1),
                  ),
                  body: Stack(
                    fit: StackFit.expand,
                    children: [
                      Transform.translate(
                        offset: Offset(0, _pull.value),
                        child: pages,
                      ),
                      _Bars(
                        isShown: _areBarsShown && _pull.value == 0,
                        top: _buildTop(context),
                        bottom: _buildBottom(context),
                      ),
                    ],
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
          itemBuilder: (context, index) => ZoomablePicture(
            widget.pictures[index],
            gate: widget.gate,
            onTap: () => setState(() => _areBarsShown = !_areBarsShown),
            onZoom: ({required isZoomed}) {
              if (index != _index || isZoomed == _isZoomed) return;
              setState(() => _isZoomed = isZoomed);
            },
          ),
        ),
      ),
    );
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
    final ChatMessage(:sender, :key) = _picture.message;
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
        IconButton(
          tooltip: l10n.linkOpen,
          icon: const Icon(Icons.open_in_new_rounded),
          onPressed: () => widget.onLink(context, _picture),
        ),
        IconButton(
          tooltip: l10n.messageCopy,
          icon: const Icon(Icons.copy_rounded),
          onPressed: _copy,
        ),
        Builder(
          builder: (button) => IconButton(
            tooltip: l10n.mediaShare,
            icon: const Icon(Icons.share_rounded),
            onPressed: () => _share(button),
          ),
        ),
        IconButton(
          tooltip: l10n.mediaSave,
          icon: const Icon(Icons.download_rounded),
          onPressed: _save,
        ),
      ],
    );
    final isLargeText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return isLargeText
        ? Column(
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

/// What can be done, over the edges of the picture.
class _Bars extends StatelessWidget {
  const new({required this.isShown, required this.top, required this.bottom});

  final bool isShown;
  final Widget top;
  final Widget bottom;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !isShown,
    child: ExcludeFocus(
      excluding: !isShown,
      child: AnimatedOpacity(
        opacity: isShown ? 1 : 0,
        duration: Duration(milliseconds: reducesMotion(context) ? 0 : 150),
        child: Column(
          children: [
            ColoredBox(
              color: Colors.black87,
              child: SafeArea(bottom: false, child: top),
            ),
            const Spacer(),
            ColoredBox(
              color: Colors.black87,
              child: SafeArea(top: false, child: bottom),
            ),
          ],
        ),
      ),
    ),
  );
}
