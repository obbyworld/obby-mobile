import 'package:flutter/foundation.dart';
import 'package:obby_mobile/ui/timeline/timeline_rows.dart';

/// How a request for a page ended.
enum TimelinePage {
  /// The page had items, even if none of them is shown.
  loaded,

  /// The page was empty, so nothing lies beyond this edge.
  empty,

  failed,
}

/// Puts the next page into the items, then says how the request ended.
typedef TimelinePageLoader = Future<TimelinePage> Function();

enum TimelineEdgeState { idle, loading, ended, failed }

/// Asks for pages at one end of the items, one request at a time.
class TimelineEdge extends ChangeNotifier {
  new({required this.older});

  final bool older;

  TimelinePageLoader? _loader;
  TimelineEdgeState _state = TimelineEdgeState.idle;
  Object? _outermost;
  Object? _request;
  bool _disposed = false;

  TimelineEdgeState get state => _state;
  bool get ended => _loader == null || _state == TimelineEdgeState.ended;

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
    var page = TimelinePage.failed;
    try {
      page = await loader();
    } finally {
      if (identical(request, _request)) {
        _become(switch (page) {
          TimelinePage.loaded => TimelineEdgeState.idle,
          TimelinePage.empty => TimelineEdgeState.ended,
          TimelinePage.failed => TimelineEdgeState.failed,
        });
      }
    }
  }

  void _become(TimelineEdgeState state) {
    if (_disposed) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
