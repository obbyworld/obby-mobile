// Shows the timeline with synthetic history and live traffic:
// flutter run --profile -t tool/demo/timeline_demo.dart

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';
import 'package:obby_mobile/ui/timeline/timeline.dart';
import 'package:obby_mobile/ui/timeline/timeline_controller.dart';
import 'package:obby_mobile/ui/timeline/timeline_edge.dart';
import 'package:obby_mobile/ui/timeline/timeline_jump_buttons.dart';
import 'package:obby_mobile/ui/timeline/timeline_position.dart';
import 'package:obby_mobile/ui/timeline/timeline_range.dart';

void main() => runApp(const TimelineDemo());

enum DemoKind { text, notice, image }

@immutable
class DemoMessage {
  const new({
    required this.id,
    required this.time,
    required this.author,
    required this.text,
    required this.kind,
    required this.startsGroup,
  });

  final int id;
  final DateTime time;
  final String author;
  final String text;
  final DemoKind kind;
  final bool startsGroup;
}

/// A server with a long history and slow, unreliable pages.
class DemoHost extends ChangeNotifier {
  new({required DateTime now, int count = 20000}) {
    var time = now;
    final gaps = [for (var i = 0; i < count; i++) _nextGap()];
    time = now.subtract(gaps.fold(Duration.zero, (sum, gap) => sum + gap));
    for (final gap in gaps) {
      time = time.add(gap);
      _history.add(_write(time));
    }
    _show(count - _page, count);
  }

  static const _page = 100;
  static const _pageTakes = Duration(milliseconds: 500);
  static const _authors = ['ada', 'grace', 'linus', 'margaret', 'dennis'];
  static const _words = [
    'the', 'bridge', 'reconnects', 'after', 'a', 'timeout', 'and', 'then', //
    'history', 'arrives', 'in', 'two', 'batches', 'so', 'check', 'markers',
  ];

  final _random = Random(11);
  final List<DemoMessage> _history = [];
  final Map<int, ValueNotifier<double>> _imageHeights = {};
  int _first = 0;
  int _end = 0;

  List<DemoMessage> items = const [];
  bool pagesFail = false;

  bool get isAtStart => _first == 0;
  bool get isAtPresent => _end == _history.length;
  int get newest => _history.length - 1;

  late final TimelineRange range = _measureDays();

  /// Images are short until their size is known.
  ValueListenable<double> heightOf(int id) => _imageHeights.putIfAbsent(id, () {
    final height = ValueNotifier<double>(80);
    Timer(const Duration(milliseconds: 700), () {
      height.value = 160.0 + id * 37 % 160;
    });
    return height;
  });

  void receive() {
    final wasAtPresent = isAtPresent;
    _history.add(_write(DateTime.now()));
    if (wasAtPresent) _show(_first, _history.length);
  }

  Future<TimelinePage> loadOlder() => _load(() {
    if (isAtStart) return TimelinePage.empty;
    _show(max(0, _first - _page), _end);
    return TimelinePage.loaded;
  });

  Future<TimelinePage> loadNewer() => _load(() {
    if (isAtPresent) return TimelinePage.empty;
    _show(_first, min(_history.length, _end + _page));
    return TimelinePage.loaded;
  });

  Future<bool> loadAround(TimelineTarget target) async {
    await Future<void>.delayed(_pageTakes);
    if (pagesFail) return false;
    final id = switch (target) {
      TimelineItemTarget(:final id) => id as int,
      TimelineTimeTarget(:final time) => max(
        0,
        _history.indexWhere((message) => !message.time.isBefore(time)),
      ),
      TimelineLatestTarget() => newest,
    };
    _show(max(0, id - _page), min(_history.length, id + _page));
    return true;
  }

  Future<TimelinePage> _load(ValueGetter<TimelinePage> page) async {
    await Future<void>.delayed(_pageTakes);
    return pagesFail ? TimelinePage.failed : page();
  }

  void _show(int first, int end) {
    _first = first;
    _end = end;
    items = _history.sublist(first, end);
    notifyListeners();
  }

  Duration _nextGap() => Duration(
    seconds: _random.nextInt(12) == 0
        ? 3600 + _random.nextInt(7 * 3600)
        : 5 + _random.nextInt(240),
  );

  DemoMessage _write(DateTime time) {
    final above = _history.lastOrNull;
    final author = above == null || _random.nextInt(3) == 0
        ? _authors[_random.nextInt(_authors.length)]
        : above.author;
    final kind = switch (_random.nextInt(20)) {
      0 => DemoKind.image,
      1 || 2 => DemoKind.notice,
      _ => DemoKind.text,
    };
    final length = 2 + pow(_random.nextDouble(), 3) * 70;
    return DemoMessage(
      id: _history.length,
      time: time,
      author: author,
      kind: kind,
      text: [
        for (var i = 0; i < length; i++) _words[_random.nextInt(_words.length)],
      ].join(' '),
      startsGroup:
          above == null ||
          above.author != author ||
          above.kind == DemoKind.notice ||
          !DateUtils.isSameDay(above.time, time) ||
          time.difference(above.time) > const Duration(minutes: 5),
    );
  }

  TimelineRange _measureDays() {
    final days = <DateTime, List<DemoMessage>>{};
    for (final message in _history) {
      (days[DateUtils.dateOnly(message.time)] ??= []).add(message);
    }
    return TimelineRange([
      for (final day in days.values)
        (start: day.first.time, end: day.last.time, weight: day.length),
    ]);
  }
}

class TimelineDemo extends StatefulWidget {
  const new({super.key});

  @override
  State<TimelineDemo> createState() => _TimelineDemoState();
}

class _TimelineDemoState extends State<TimelineDemo> {
  final _host = DemoHost(now: DateTime.now());
  final _controller = TimelineController();
  final _random = Random();
  late final int _unread = _host.newest - 12;
  late final Timer _traffic;
  Brightness _brightness = Brightness.dark;
  bool _isBusy = true;

  @override
  void initState() {
    super.initState();
    _traffic = Timer.periodic(const Duration(milliseconds: 1200), (_) {
      if (_isBusy) _host.receive();
    });
  }

  @override
  void dispose() {
    _traffic.cancel();
    _controller.dispose();
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: obbyTheme(_brightness),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: Scaffold(
      appBar: AppBar(title: const Text('Timeline'), actions: _actions),
      body: Column(
        children: [
          Expanded(
            child: DemoChat(
              host: _host,
              controller: _controller,
              unreadId: _unread,
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(8),
            child: SafeArea(
              top: false,
              child: TextField(
                decoration: InputDecoration(hintText: 'Open the keyboard'),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> get _actions => [
    IconButton(
      tooltip: 'Jump to a random message',
      icon: const Icon(Icons.shuffle),
      onPressed: () =>
          unawaited(_controller.jumpTo(_random.nextInt(_host.newest))),
    ),
    IconButton(
      tooltip: _isBusy ? 'Stop the traffic' : 'Start the traffic',
      icon: Icon(_isBusy ? Icons.pause : Icons.play_arrow),
      onPressed: () => setState(() => _isBusy = !_isBusy),
    ),
    IconButton(
      tooltip: _host.pagesFail ? 'Go online' : 'Go offline',
      icon: Icon(_host.pagesFail ? Icons.cloud_off : Icons.cloud),
      onPressed: () => setState(() => _host.pagesFail = !_host.pagesFail),
    ),
    IconButton(
      tooltip: 'Change the theme',
      icon: const Icon(Icons.contrast),
      onPressed: () => setState(
        () => _brightness = _brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
      ),
    ),
  ];
}

class DemoChat extends StatelessWidget {
  const new({
    required this.host,
    required this.controller,
    this.unreadId,
    super.key,
  });

  final DemoHost host;
  final TimelineController controller;
  final int? unreadId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: host,
    builder: (context, _) => Timeline<DemoMessage>(
      controller: controller,
      items: host.items,
      idOf: _idOf,
      timeOf: _timeOf,
      itemBuilder: _buildMessage,
      loadOlder: host.isAtStart ? null : host.loadOlder,
      loadNewer: host.isAtPresent ? null : host.loadNewer,
      loadAround: host.loadAround,
      range: host.range,
      unreadId: unreadId,
      start: const Text('This is the start of the demo'),
      jumpButtons: TimelineJumpButtons(
        unread: _countBelow(),
        mentions: 2,
        onLatest: () => unawaited(controller.jumpToLatest()),
        onNextMention: () => unawaited(controller.jumpTo(host.newest - 40)),
      ),
    ),
  );

  static Object _idOf(DemoMessage message) => message.id;
  static DateTime _timeOf(DemoMessage message) => message.time;

  int _countBelow() {
    final last = controller.visible?.last as int?;
    return last == null ? 0 : max(0, host.newest - last);
  }

  Widget _buildMessage(BuildContext context, DemoMessage message) {
    final colors = ObbyColors.of(context);
    final text = Theme.of(context).textTheme;
    if (message.kind == DemoKind.notice) {
      return Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(68, 6, 16, 2),
        child: Text(
          '${message.author} joined',
          style: text.bodySmall!.copyWith(color: colors.muted),
        ),
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        16,
        message.startsGroup ? 12 : 2,
        16,
        2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          SizedBox(
            width: 40,
            child: message.startsGroup
                ? CircleAvatar(child: Text(message.author[0].toUpperCase()))
                : null,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (message.startsGroup)
                  Text(
                    '${message.author}  '
                    '${TimeOfDay.fromDateTime(message.time).format(context)}',
                    style: text.labelMedium!.copyWith(color: colors.muted),
                  ),
                if (message.kind == DemoKind.image)
                  ValueListenableBuilder(
                    valueListenable: host.heightOf(message.id),
                    builder: (_, height, _) => Container(
                      height: height,
                      width: 260,
                      decoration: BoxDecoration(
                        color: colors.raised,
                        borderRadius: BorderRadius.circular(ObbyRadius.control),
                      ),
                    ),
                  )
                else
                  Text(message.text, style: text.bodyLarge),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
