import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/calls/media_link.dart' show Picture;
import 'package:obby_mobile/features/calls/caller.dart';
import 'package:obby_mobile/features/calls/picture_view.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/avatar/avatar.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// One person in a call, with their picture when they send one.
class CallTile extends StatelessWidget {
  const new(
    this.caller, {
    required this.person,
    required this.pictures,
    this.reaction,
    this.isMirrored = false,
    this.isAlone = false,
    this.onTap,
    this.onSwitchCamera,
    super.key,
  });

  final Caller caller;
  final ValueListenable<Person?> person;
  final AvatarBuilder pictures;

  /// The emoji they reacted with just now.
  final String? reaction;
  final bool isMirrored;

  /// It has the screen for itself, so nothing of its picture is cut.
  final bool isAlone;
  final VoidCallback? onTap;
  final VoidCallback? onSwitchCamera;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    final Caller(:picture, :isSpeaking) = caller;
    final avatar = Padding(
      padding: EdgeInsets.only(top: 8, bottom: _Plate.heightIn(context) + 12),
      child: Center(child: _buildAvatar()),
    );
    final shape = BorderRadius.circular(ObbyRadius.panel);
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          label: [
            shownName(caller.nick),
            ?_spokenMic(l10n),
            if (isSpeaking) l10n.callsSpeaking,
            if (caller.isHandUp) l10n.callsHandUp,
            if (caller.isScreen) l10n.callsShareScreen,
            ?reaction,
          ].join(', '),
          button: onTap != null,
          excludeSemantics: true,
          onTap: onTap,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              foregroundDecoration: BoxDecoration(
                borderRadius: shape,
                border: isSpeaking
                    ? Border.all(color: colors.ok, width: 3)
                    : null,
              ),
              decoration: BoxDecoration(
                color: colors.raised,
                borderRadius: shape,
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (picture == null)
                    avatar
                  else
                    _buildPicture(picture, avatar),
                  PositionedDirectional(
                    start: 8,
                    end: 8,
                    bottom: 8,
                    child: Align(
                      alignment: AlignmentDirectional.bottomStart,
                      child: _Plate(caller),
                    ),
                  ),
                  if (reaction case final reaction?)
                    PositionedDirectional(
                      start: 12,
                      top: 8,
                      child: Text(
                        reaction,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(fontSize: 32),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (onSwitchCamera != null)
          PositionedDirectional(
            end: 4,
            top: 4,
            child: IconButton.filledTonal(
              tooltip: l10n.callsSwitchCamera,
              onPressed: onSwitchCamera,
              icon: const Icon(Icons.cameraswitch_rounded),
            ),
          ),
      ],
    );
  }

  String? _spokenMic(L10n l10n) => switch (caller.mic) {
    _ when !caller.isPublisher => null,
    OnOff.on => l10n.callsMicrophoneOn,
    OnOff.off => l10n.callsMicrophoneOff,
    null => null,
  };

  Widget _buildPicture(Picture picture, Widget waiting) {
    final view = PictureView(
      key: ValueKey(picture),
      picture,
      waiting: waiting,
      isWhole: isAlone || caller.isScreen,
      isMirrored: isMirrored,
    );
    return isAlone ? InteractiveViewer(maxScale: 6, child: view) : view;
  }

  Widget _buildAvatar() => LayoutBuilder(
    builder: (_, room) => ValueListenableBuilder(
      valueListenable: person,
      builder: (_, person, _) => CirclePicture(
        builder: pictures,
        metadata: person?.metadata ?? const {},
        fallback: IdentityCircle(
          id: caller.id,
          name: caller.nick,
          size: (room.biggest.shortestSide * 0.6).clamp(0, 128),
        ),
      ),
    ),
  );
}

/// Their name and what we know of them, readable on any picture.
class _Plate extends StatelessWidget {
  const new(this.caller);

  final Caller caller;

  static double heightIn(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium!;
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return size * style.height! + 8;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.chat.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(ObbyRadius.control),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (caller.isHandUp)
              Icon(Icons.back_hand_rounded, size: 16, color: colors.accent),
            if (caller.isScreen)
              Icon(Icons.screen_share_rounded, size: 16, color: colors.ok),
            if (caller.isPublisher)
              ?switch (caller.mic) {
                OnOff.on => Icon(Icons.mic_rounded, size: 16, color: colors.ok),
                OnOff.off => Icon(
                  Icons.mic_off_rounded,
                  size: 16,
                  color: colors.danger,
                ),
                null => null,
              },
            Flexible(
              child: OneLine(
                shownName(caller.nick),
                style: Theme.of(context).textTheme.labelMedium!.mono
                    .copyWith(color: colors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
