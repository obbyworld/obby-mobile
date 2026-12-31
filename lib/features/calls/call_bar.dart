import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/calls/call.dart';
import 'package:obby_mobile/engine/calls/calls.dart';
import 'package:obby_mobile/features/calls/call_controls.dart';
import 'package:obby_mobile/features/calls/call_texts.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/message_text/one_line.dart';
import 'package:obby_mobile/ui/strips/action_strip.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Puts the call the reader is in above everything else they open.
class CallFrame extends StatefulWidget {
  const new(this.calls, {required this.onOpen, required this.child, super.key});

  final Calls calls;

  /// Shows the call in full.
  final VoidCallback onOpen;
  final Widget child;

  @override
  State<CallFrame> createState() => _CallFrameState();
}

class _CallFrameState extends State<CallFrame> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = L10n.of(context);
    widget.calls.phone.words = (
      title: l10n.callsVoiceCall,
      leave: l10n.callsLeave,
      camera: l10n.callsCameraOn,
      screen: l10n.callsScreenOn,
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.calls.current,
    builder: (context, call, _) => Material(
      child: Column(
        children: [
          if (call != null)
            ColoredBox(
              color: ObbyColors.of(context).raised,
              child: SafeArea(
                bottom: false,
                child: _CallBar(widget.calls, call, widget.onOpen),
              ),
            ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: call != null,
              child: widget.child,
            ),
          ),
        ],
      ),
    ),
  );
}

class _CallBar extends StatelessWidget {
  const new(this.calls, this.call, this.onOpen);

  final Calls calls;
  final Call call;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      call.phase,
      call.isPublisher,
      call.picture.now,
    ]),
    builder: (context, _) {
      final l10n = L10n.of(context);
      final channel = shownName(call.channel);
      if (call.phase.value case CallOver(:final reason)) {
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: ActionStrip(
            '$channel: ${whyOver(l10n, reason) ?? ''}',
            action: l10n.callsJoinAgain,
            onAction: calls.rejoin,
            onDismiss: calls.leave,
          ),
        );
      }
      final text = Theme.of(context).textTheme;
      final colors = ObbyColors.of(context);
      return Row(
        spacing: 4,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: l10n.callsOpen,
              child: InkWell(
                onTap: onOpen,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OneLine(channel, style: text.labelLarge!.mono),
                        ListenableBuilder(
                          listenable: call.session.state,
                          builder: (_, _) => OneLine(
                            statusOf(l10n, call),
                            style: text.bodySmall!.copyWith(color: colors.ok),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          for (final button in [
            if (call.picture.wish == .camera) CameraButton(call.picture),
            if (call.picture.wish == .screen) ScreenButton(call.picture),
            if (call.isPublisher.value) MicrophoneButton(call.sound),
          ])
            SizedBox.square(dimension: kMinInteractiveDimension, child: button),
          IconButton(
            tooltip: l10n.callsLeave,
            color: colors.danger,
            onPressed: calls.leave,
            icon: const Icon(Icons.call_end_rounded),
          ),
        ],
      );
    },
  );
}
