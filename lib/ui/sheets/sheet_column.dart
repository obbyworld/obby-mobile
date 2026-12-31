import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

/// The column of a sheet: its [children], what went wrong and the button that
/// sends it.
class SheetColumn extends StatelessWidget {
  const new({
    required this.children,
    required this.action,
    required this.isWaiting,
    required this.failure,
    required this.onSubmit,
    this.others = const [],
    this.isDanger = false,
    super.key,
  });

  final List<Widget> children;
  final String action;
  final bool isWaiting;
  final String? failure;

  /// Runs once every field is right.
  final VoidCallback onSubmit;

  /// More buttons, below the main one.
  final List<Widget> others;

  /// Whether it hurts somebody.
  final bool isDanger;

  @override
  Widget build(BuildContext context) => Form(
    child: AutofillGroup(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            ...children,
            if (failure case final failure?) FailureText(failure),
            Builder(
              builder: (context) => FilledButton(
                style: isDanger
                    ? FilledButton.styleFrom(
                        backgroundColor: ObbyColors.of(context).danger,
                        foregroundColor: ObbyColors.of(context).onAccent,
                      )
                    : null,
                onPressed: isWaiting
                    ? null
                    : () {
                        if (Form.of(context).validate()) onSubmit();
                      },
                child: Text(action, textAlign: .center),
              ),
            ),
            ...others,
          ],
        ),
      ),
    ),
  );
}

/// What went wrong, read out at once.
class FailureText extends StatelessWidget {
  const new(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: ObbyColors.of(context).danger),
    ),
  );
}
