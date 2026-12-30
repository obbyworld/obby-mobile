import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge.dart';

/// The room beyond the outermost item. It has one height while it waits, loads
/// and fails, so none of these moves a row.
class TimelineEdgeRow extends StatelessWidget {
  const new(this.edge, {this.end, super.key});

  static const _height = 56.0;

  final TimelineEdge edge;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final words = L10n.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _height),
      child: Center(
        child: switch (edge.state) {
          _ when edge.ended => end,
          TimelineEdgeState.loading => SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              semanticsLabel: words.timelineLoading,
            ),
          ),
          TimelineEdgeState.failed => TextButton.icon(
            onPressed: () => unawaited(edge.load()),
            icon: const Icon(Icons.refresh),
            label: Text(words.timelineRetry),
          ),
          _ => null,
        },
      ),
    );
  }
}
