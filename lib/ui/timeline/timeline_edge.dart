import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';

/// Puts the next page into the items and says whether that worked.
typedef TimelinePageLoader = Future<bool> Function();

enum TimelineEdgeState { idle, loading, failed }

/// Asks for pages at one end of the items, one request at a time.
class TimelineEdge {
  new({required this.older, required this.onChange});

  final bool older;
  final VoidCallback onChange;

  TimelinePageLoader? _loader;
  TimelineEdgeState _state = TimelineEdgeState.idle;
  Object? _outermost;
  Object? _request;

  TimelineEdgeState get state => _state;

  void update(TimelinePageLoader? loader, TimelineRows rows) {
    _loader = loader;
    final settled = _outermost;
    if (settled != null && rows.rowOf(settled) == null) {
      _request = null;
      _state = TimelineEdgeState.idle;
    }
    if (rows.isEmpty) {
      _outermost = null;
    } else if (older) {
      _outermost = rows.keyAt(rows.isItem(0) ? 0 : 1);
    } else {
      _outermost = rows.keyAt(rows.length - 1);
    }
  }

  Future<void> loadIfIdle() async {
    if (_state == TimelineEdgeState.idle) await load();
  }

  Future<void> load() async {
    final loader = _loader;
    if (loader == null || _state == TimelineEdgeState.loading) return;
    final request = _request = Object();
    _become(TimelineEdgeState.loading);
    var loaded = false;
    try {
      loaded = await loader();
    } finally {
      if (identical(request, _request)) {
        _become(loaded ? TimelineEdgeState.idle : TimelineEdgeState.failed);
      }
    }
  }

  void _become(TimelineEdgeState state) {
    _state = state;
    onChange();
  }
}
