import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/engine/calls/own_track.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The buttons of a call, in a row under it or in a column beside it.
class CallControls extends StatelessWidget {
  const new({
    required this.axis,
    required this.sound,
    required this.picture,
    required this.isHandUp,
    required this.onRaiseHand,
    required this.onReact,
    required this.onLeave,
    super.key,
  });

  final Axis axis;

  /// Null for who may not talk.
  final OwnTrack? sound;
  final OwnTrack? picture;
  final bool isHandUp;

  /// These are null while the call does not run.
  final VoidCallback? onRaiseHand;
  final VoidCallback? onReact;
  final VoidCallback onLeave;

  static const _length = 440.0;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final colors = ObbyColors.of(context);
    return ConstrainedBox(
      constraints: axis == Axis.horizontal
          ? const BoxConstraints(maxWidth: _length)
          : const BoxConstraints(maxHeight: _length),
      child: Flex(
        direction: axis,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final button in [
            if (sound case final sound?) MicrophoneButton(sound),
            if (picture case final picture?) CameraButton(picture),
            _RoundButton(
              label: isHandUp ? l10n.callsLowerHand : l10n.callsRaiseHand,
              icon: Icons.back_hand_rounded,
              isOn: isHandUp,
              onPressed: onRaiseHand,
            ),
            _RoundButton(
              label: l10n.callsReact,
              icon: Icons.add_reaction_outlined,
              onPressed: onReact,
            ),
            _RoundButton(
              label: l10n.callsLeave,
              icon: Icons.call_end_rounded,
              color: colors.danger,
              onPressed: onLeave,
            ),
          ])
            Flexible(child: button),
        ],
      ),
    );
  }
}

class MicrophoneButton extends StatelessWidget {
  const new(this.sound, {super.key});

  final OwnTrack sound;

  @override
  Widget build(BuildContext context) => _TrackButton(
    sound,
    source: .microphone,
    label: L10n.of(context).callsMicrophone,
    icon: Icons.mic_rounded,
    offIcon: Icons.mic_off_rounded,
  );
}

class CameraButton extends StatelessWidget {
  const new(this.picture, {super.key});

  final OwnTrack picture;

  @override
  Widget build(BuildContext context) => _TrackButton(
    picture,
    source: .camera,
    label: L10n.of(context).callsCamera,
    icon: Icons.videocam_rounded,
    offIcon: Icons.videocam_off_rounded,
  );
}

/// Turns [track] on and off. It only looks on while it leaves the phone.
class _TrackButton extends StatefulWidget {
  const new(
    this.track, {
    required this.source,
    required this.label,
    required this.icon,
    required this.offIcon,
  });

  final OwnTrack track;
  final CaptureSource source;
  final String label;
  final IconData icon;
  final IconData offIcon;

  @override
  State<_TrackButton> createState() => _TrackButtonState();
}

class _TrackButtonState extends State<_TrackButton> {
  void _toggle(bool isWanted) =>
      setState(() => widget.track.wish = isWanted ? null : widget.source);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.track.now,
    builder: (context, now, _) {
      final isWanted = widget.track.wish == widget.source;
      final isOn = now.source == widget.source && now.state == .on;
      return _RoundButton(
        label: widget.label,
        icon: isWanted ? widget.icon : widget.offIcon,
        isOn: isOn,
        isWaiting: isWanted && !isOn,
        onPressed: () => _toggle(isWanted),
      );
    },
  );
}

class _RoundButton extends StatelessWidget {
  const new({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isOn,
    this.isWaiting = false,
    this.color,
  });

  static const _size = 56.0;

  final String label;
  final IconData icon;

  /// Null for what is not turned on and off.
  final bool? isOn;
  final bool isWaiting;
  final Color? color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ObbyColors.of(context);
    final isFilled = color != null || (isOn ?? false);
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: kMinInteractiveDimension,
        minHeight: kMinInteractiveDimension,
        maxWidth: _size,
        maxHeight: _size,
      ),
      child: AspectRatio(
        aspectRatio: 1,
        child: MergeSemantics(
          child: Semantics(
            toggled: isOn,
            child: IconButton.filled(
              tooltip: label,
              style: IconButton.styleFrom(
                backgroundColor:
                    color ?? (isFilled ? colors.accent : colors.raised),
                foregroundColor: isFilled
                    ? colors.onAccent
                    : isWaiting
                    ? colors.muted
                    : colors.text,
              ),
              iconSize: 26,
              onPressed: onPressed,
              icon: Icon(icon),
            ),
          ),
        ),
      ),
    );
  }
}
