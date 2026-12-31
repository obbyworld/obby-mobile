import 'dart:math';

import 'package:collection/collection.dart';
import 'package:meta/meta.dart';

/// A stretch of time in milliseconds since the epoch.
typedef TimeSpan = ({int fromMs, int toMs});

/// Messages may be missing after [afterMs] and before [beforeMs].
@immutable
final class HistoryGap {
  const new(this.afterMs, this.beforeMs, {this.isLost = false});

  final int afterMs;
  final int beforeMs;

  /// The server no longer has these messages, so asking again is no use.
  final bool isLost;

  @override
  bool operator ==(Object other) =>
      other is HistoryGap &&
      other.afterMs == afterMs &&
      other.beforeMs == beforeMs &&
      other.isLost == isLost;

  @override
  int get hashCode => Object.hash(afterMs, beforeMs, isLost);

  @override
  String toString() =>
      'HistoryGap($afterMs, $beforeMs${isLost ? ', lost' : ''})';
}

/// The gaps of one chat, in order and never overlapping. Each holds at least a
/// millisecond.
@immutable
final class HistoryGaps {
  new(Iterable<HistoryGap> gaps)
    : all = List.unmodifiable(
        gaps.where(_isStretch).toList()
          ..sort((a, b) => a.afterMs.compareTo(b.afterMs)),
      );

  final List<HistoryGap> all;

  Iterable<HistoryGap> get _open => all.where((gap) => !gap.isLost);
  Iterable<HistoryGap> get _lost => all.where((gap) => gap.isLost);

  /// Adds a missing stretch, except for the parts the server already said it
  /// does not have.
  HistoryGaps recorded(TimeSpan missing) {
    var open = [HistoryGap(missing.fromMs, missing.toMs)];
    for (final lost in _lost) {
      open = [for (final gap in open) ..._without(gap, _spanOf(lost))];
    }
    // The engine first names our own clock as the end, which can be ahead of
    // the server, and then the first message that comes.
    bool isReplaced(HistoryGap known) => open.any(
      (gap) => gap.afterMs == known.afterMs && gap.beforeMs < known.beforeMs,
    );
    for (final known in _open.whereNot(isReplaced).toList()) {
      final touching = open.where(
        (gap) => gap.afterMs < known.beforeMs && gap.beforeMs > known.afterMs,
      );
      final merged = [known, ...touching];
      open = [
        for (final gap in open)
          if (!merged.contains(gap)) gap,
        HistoryGap(
          merged.map((gap) => gap.afterMs).reduce(min),
          merged.map((gap) => gap.beforeMs).reduce(max),
        ),
      ];
    }
    return HistoryGaps([..._lost, ...open]);
  }

  /// Closes what the server just told us about.
  HistoryGaps filled(TimeSpan known) =>
      HistoryGaps([for (final gap in all) ..._without(gap, known)]);

  /// Marks what the server has nothing for.
  HistoryGaps lost(TimeSpan empty) => HistoryGaps([
    ..._lost,
    for (final gap in _open) ...[..._without(gap, empty), ?_within(gap, empty)],
  ]);

  /// How far back messages may be read from [timeMs] without crossing a gap,
  /// and the gap that ends it.
  ({int floorMs, HistoryGap gap})? below(int timeMs) {
    final gap = _open.where((gap) => gap.afterMs < timeMs).lastOrNull;
    if (gap == null) return null;
    final isInside = gap.beforeMs > timeMs;
    return (floorMs: isInside ? gap.afterMs + 1 : gap.beforeMs, gap: gap);
  }

  /// How far on messages may be read from [timeMs] without crossing a gap, and
  /// the gap that ends it.
  ({int ceilingMs, HistoryGap gap})? above(int timeMs) {
    final gap = _open.where((gap) => gap.beforeMs > timeMs).firstOrNull;
    if (gap == null) return null;
    final isInside = gap.afterMs < timeMs;
    return (ceilingMs: isInside ? gap.beforeMs - 1 : gap.afterMs, gap: gap);
  }

  /// The lost gaps next to messages in [span].
  List<HistoryGap> lostIn(TimeSpan span) => [
    for (final gap in _lost)
      if (gap.afterMs <= span.toMs && gap.beforeMs >= span.fromMs) gap,
  ];

  static TimeSpan _spanOf(HistoryGap gap) =>
      (fromMs: gap.afterMs, toMs: gap.beforeMs);

  static bool _isStretch(HistoryGap gap) => gap.beforeMs - gap.afterMs > 1;

  static Iterable<HistoryGap> _without(HistoryGap gap, TimeSpan known) {
    if (known.toMs <= gap.afterMs || known.fromMs >= gap.beforeMs) return [gap];
    return [
      HistoryGap(gap.afterMs, known.fromMs, isLost: gap.isLost),
      HistoryGap(known.toMs, gap.beforeMs, isLost: gap.isLost),
    ].where(_isStretch);
  }

  static HistoryGap? _within(HistoryGap gap, TimeSpan empty) {
    final part = HistoryGap(
      max(gap.afterMs, empty.fromMs),
      min(gap.beforeMs, empty.toMs),
      isLost: true,
    );
    return _isStretch(part) ? part : null;
  }
}
