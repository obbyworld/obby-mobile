import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';

/// Picks the colour behind a bouncer and its networks on the rail, or 0 for
/// none.
class GroupColour extends StatelessWidget {
  const new(this.colour, {super.key});

  final ValueNotifier<int> colour;

  static Color _ofHue(double hue) =>
      HSLColor.fromAHSL(1, hue, 0.8, 0.6).toColor();

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: colour,
    builder: (context, value, _) {
      final hue = HSLColor.fromColor(Color(value)).hue;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: 12,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.centerStart,
                      end: AlignmentDirectional.centerEnd,
                      colors: [
                        for (var hue = 0.0; hue < 360; hue += 30) _ofHue(hue),
                      ],
                    ),
                  ),
                ),
                Slider(
                  max: 359,
                  value: hue.clamp(0, 359),
                  activeColor: Colors.transparent,
                  inactiveColor: Colors.transparent,
                  thumbColor: value == 0 ? null : Color(value),
                  onChanged: (hue) => colour.value = _ofHue(hue).toARGB32(),
                ),
              ],
            ),
            TextButton(
              onPressed: value == 0 ? null : () => colour.value = 0,
              child: Text(L10n.of(context).bouncerNoColour),
            ),
          ],
        ),
      );
    },
  );
}
