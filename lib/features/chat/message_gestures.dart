import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/chat/chat_scope.dart';
import 'package:obby_mobile/features/chat/message_actions.dart';
import 'package:obby_mobile/features/chat/swipe_to_reply.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Recognizes a finger that rests on something. Where two of these overlap, the
/// inner one wins.
Map<Type, GestureRecognizerFactory> holding(VoidCallback onHold) => {
  LongPressGestureRecognizer:
      GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
        () => LongPressGestureRecognizer(
          duration: const Duration(milliseconds: 400),
          supportedDevices: const {
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
          },
        ),
        (recognizer) => recognizer.onLongPress = () {
          unawaited(HapticFeedback.lightImpact());
          onHold();
        },
      ),
};

/// Holding a message opens what can be done with it. A mouse gets a bar on the
/// message under it, and the same list on a right click.
class MessageGestures extends StatefulWidget {
  const new(
    this.message,
    this.scope, {
    required this.label,
    required this.child,
    super.key,
  });

  final ChatMessage message;
  final ChatScope scope;

  /// Tells a screen reader what the row does not show.
  final String? label;
  final Widget child;

  @override
  State<MessageGestures> createState() => _MessageGesturesState();
}

class _MessageGesturesState extends State<MessageGestures> {
  bool _isUnderMouse = false;

  void _open() =>
      unawaited(showMessageSheet(context, widget.message, widget.scope));

  void _reply() => widget.scope.onReply(widget.message);

  @override
  Widget build(BuildContext context) {
    final MessageGestures(:message, :scope) = widget;
    final l10n = L10n.of(context);
    if (message.redacted != null) {
      return Semantics(
        container: true,
        label: widget.label,
        child: widget.child,
      );
    }
    return Semantics(
      container: true,
      label: widget.label,
      customSemanticsActions: {
        if (scope.canReply(message))
          CustomSemanticsAction(label: l10n.chatReply): _reply,
        CustomSemanticsAction(label: l10n.chatMoreActions): _open,
      },
      child: MouseRegion(
        onEnter: (_) => setState(() => _isUnderMouse = true),
        onExit: (_) => setState(() => _isUnderMouse = false),
        child: RawGestureDetector(
          excludeFromSemantics: true,
          gestures: {
            ...holding(_open),
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  () => TapGestureRecognizer(
                    allowedButtonsFilter: (buttons) =>
                        buttons == kSecondaryButton,
                  ),
                  (recognizer) => recognizer.onSecondaryTap = _open,
                ),
          },
          child: Stack(
            children: [
              if (scope.swipesToReply && scope.canReply(message))
                SwipeToReply(onReply: _reply, child: widget.child)
              else
                widget.child,
              if (_isUnderMouse)
                PositionedDirectional(top: 0, end: 8, child: _buildBar(l10n)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBar(L10n l10n) {
    final MessageGestures(:message, :scope) = widget;
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        IconButton(
          tooltip: label,
          iconSize: 18,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 26),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: onPressed,
          icon: Icon(icon),
        );
    return ExcludeSemantics(
      child: Material(
        color: ObbyColors.of(context).raised,
        borderRadius: BorderRadius.circular(ObbyRadius.control),
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            if (scope.canReact(message))
              button(
                Icons.add_reaction_outlined,
                l10n.chatReact,
                () => unawaited(pickReaction(context, message, scope)),
              ),
            if (scope.canReply(message))
              button(Icons.reply_rounded, l10n.chatReply, _reply),
            button(Icons.more_horiz_rounded, l10n.chatMoreActions, _open),
          ],
        ),
      ),
    );
  }
}
