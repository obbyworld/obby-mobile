import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/features/chat/chat_line.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge_row.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';

/// Stands where messages are missing, and gets them once the reader comes near.
class GapRow extends StatefulWidget {
  const new(this.gap, {required this.fill, required this.isOnline, super.key});

  final ChatGap gap;
  final TimelinePageLoader fill;
  final bool isOnline;

  @override
  State<GapRow> createState() => _GapRowState();
}

class _GapRowState extends State<GapRow> {
  late final _edge = TimelineEdge(
    older: true,
    onChange: () {
      if (mounted) setState(() {});
    },
  )..update(() => widget.fill(), TimelineRows.empty);

  bool get _isLost => widget.gap.fillable == null;

  @override
  void initState() {
    super.initState();
    if (!_isLost) unawaited(_edge.load());
  }

  @override
  void didUpdateWidget(GapRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isOnline && !oldWidget.isOnline && !_isLost) {
      unawaited(_edge.load());
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Text(
          L10n.of(context).chatMayBeMissing,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      if (!_isLost) TimelineEdgeRow(_edge),
    ],
  );
}
