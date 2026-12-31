import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/chat/composer/voice_message.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// Starts and ends a voice message with a tap, or records while it is held.
/// The finger moves up to go on without it.
class VoiceButton extends StatelessWidget {
  const new(this.voice, {super.key});

  final VoiceMessage voice;

  /// How far up the finger moves.
  static const _toLock = 56.0;

  @override
  Widget build(BuildContext context) {
    final texts = L10n.of(context);
    final colors = ObbyColors.of(context);
    final isRecording = voice.recording != null;
    final isOver = voice.recording?.isOver ?? false;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        GestureDetector(
          // Whoever listens to the screen has the tap.
          excludeFromSemantics: true,
          onLongPressStart: (_) {
            unawaited(Feedback.forLongPress(context));
            unawaited(voice.start(isHeld: true));
          },
          onLongPressMoveUpdate: (finger) {
            if (finger.localOffsetFromOrigin.dy < -_toLock) voice.lock();
          },
          onLongPressEnd: (_) => voice.release(),
          onLongPressCancel: voice.release,
          child: TooltipTheme(
            // A long press records.
            data: TooltipTheme.of(context)
                .copyWith(triggerMode: TooltipTriggerMode.manual),
            child: IconButton(
              tooltip: isOver
                  ? texts.chatTryAgain
                  : isRecording
                  ? texts.voiceStop
                  : texts.voiceRecord,
              style: isRecording
                  ? IconButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                    )
                  : IconButton.styleFrom(foregroundColor: colors.muted),
              icon: Icon(
                isOver
                    ? Icons.refresh_rounded
                    : voice.isHeld || !isRecording
                    ? Icons.mic_none_rounded
                    : Icons.stop_rounded,
              ),
              onPressed: () => unawaited(
                isRecording ? voice.finish() : voice.start(isHeld: false),
              ),
            ),
          ),
        ),
        if (isRecording && voice.isHeld)
          Positioned(
            bottom: _toLock,
            child: ExcludeSemantics(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.raised,
                  shape: StadiumBorder(side: BorderSide(color: colors.muted)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      Icon(Icons.lock_outline_rounded, color: colors.text),
                      Icon(
                        Icons.keyboard_arrow_up_rounded,
                        color: colors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
