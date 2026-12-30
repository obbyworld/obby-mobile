@Tags(['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/servers/facet_border.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';

void main() {
  testWidgets('the stone from square to cut, at every size', (tester) async {
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(1100, 640);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: ObbyColors.dark.rail,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final size in [24.0, 48.0, 100.0])
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final sharpness in [0.0, 0.25, 0.5, 0.75, 1.0])
                      CustomPaint(
                        foregroundPainter: FacetPlanesPainter(
                          sharpness: sharpness,
                        ),
                        child: Container(
                          width: size,
                          height: size,
                          decoration: ShapeDecoration(
                            shape: FacetBorder(sharpness: sharpness),
                            color: Color.lerp(
                              ObbyColors.dark.raised,
                              ObbyColors.dark.accent,
                              sharpness,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    await expectLater(
      find.byType(Column),
      matchesGoldenFile('goldens/facet.png'),
    );
  });
}
