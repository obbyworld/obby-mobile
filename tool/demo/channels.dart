import 'package:material_ui/material_ui.dart';
import 'package:obby_client/types.dart';
import 'package:obby_mobile/features/channels/channel_list_model.dart';
import 'package:obby_mobile/features/channels/channel_list_pane.dart';
import 'package:obby_mobile/features/servers/server_rail.dart';
import 'package:obby_mobile/features/servers/server_rail_model.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/order_tree.dart';
import 'package:obby_mobile/ui/reorder/reorder_row.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';
import 'package:obby_mobile/ui/theme/obby_colors.dart';
import 'package:obby_mobile/ui/theme/obby_theme.dart';

/// Run with `flutter run -t tool/demo/channels.dart`. Pick the big server to
/// drag through 300 channels in 20 folders.
void main() => runApp(
  MaterialApp(
    theme: obbyTheme(Brightness.light),
    darkTheme: obbyTheme(Brightness.dark),
    localizationsDelegates: L10n.localizationsDelegates,
    supportedLocales: L10n.supportedLocales,
    home: const ChannelsDemo(),
  ),
);

class ChannelsDemo extends StatefulWidget {
  const new({
    this.selectedServer = 'fernwood',
    this.selectedChat = '#general',
    this.phase = ConnectionPhase.registered,
    this.longNames = false,
    super.key,
  });

  final String selectedServer;
  final String selectedChat;
  final ConnectionPhase phase;
  final bool longNames;

  @override
  State<ChannelsDemo> createState() => _ChannelsDemoState();
}

class _ChannelsDemoState extends State<ChannelsDemo> {
  late String? _server = widget.selectedServer;
  late String _chat = widget.selectedChat;
  var _railOrder = const OrderTree();
  OrderTree _smallOrder = _smallTree;
  OrderTree _bigOrder = _bigTree();
  var _showsDirects = true;

  bool get _isBig => _server == 'big';

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          ServerRail(
            entries: _servers,
            order: _railOrder,
            selectedId: _server,
            onHome: () => setState(() => _server = null),
            onSelect: (id) => setState(() => _server = id),
            onAdd: () {},
            pictureBuilder: (context, id, fallback) => fallback,
            onReconnect: (_) {},
            onOrderChanged: (order) => setState(() => _railOrder = order),
          ),
          if (constraints.maxWidth < 600)
            Expanded(child: _pane())
          else ...[
            SizedBox(width: 300, child: _pane()),
            Expanded(child: ColoredBox(color: ObbyColors.of(context).chat)),
          ],
        ],
      ),
    ),
  );

  List<TargetSummary> get _targets => [
    ..._isBig
        ? _bigChannels
        : widget.longNames
        ? _longChannels
        : _smallChannels,
    ..._directs,
  ];

  Widget _pane() => ChannelListPane(
    key: ValueKey(_server),
    model: ChannelListModel(
      networkId: _server ?? '',
      networkName: _isBig ? 'Big network' : 'Fernwood',
      host: 'irc.fernwood.chat',
      phase: widget.phase,
      state: sampleState(widget.phase),
      targets: _targets,
      unread: sampleUnread(_targets),
      fold: _fold,
      order: _isBig ? _bigOrder : _smallOrder,
      muted: const {'#rust', '#averyveryverylongchannelnamewithoutanybreaks'},
      drafts: const {'#design', '#help', '#meetups'},
      showsDirects: _showsDirects,
      hasNewNotices: true,
      mentions: 3,
      selectedId: _chat,
    ),
    pictureBuilder: (context, metadata, fallback) => fallback,
    onOpen: (id) => setState(() => _chat = id),
    onOrderChanged: (order) =>
        setState(() => _isBig ? _bigOrder = order : _smallOrder = order),
    onShowDirects: (shows) => setState(() => _showsDirects = shows),
    onAddChannel: () {},
    onAddDirect: () {},
    onOpenNetworkMenu: () {},
    onOpenOwnMenu: () {},
    onSearch: () {},
    onMentions: () {},
    actionsFor: (id) => [
      RowAction(
        label: 'Mark as read',
        icon: Icons.done_all_rounded,
        onPressed: () {},
      ),
    ],
  );
}

Map<CaseFolded, Unread> sampleUnread(List<TargetSummary> targets) => {
  for (final TargetSummary(:name, :unread, :mentions) in targets)
    _fold(name): (unread: unread, mentions: mentions),
};

CaseFolded _fold(String name) => name.toLowerCase();

const ConnectionPhase _ready = ConnectionPhase.registered;

const _servers = <RailEntry>[
  ServerEntry(id: 'fernwood', name: 'Fernwood', phase: _ready, unread: 4),
  ServerEntry(id: 'big', name: 'Big network', phase: _ready, mentions: 12),
  ServerEntry(id: 'dunes', name: 'Dunes', phase: _ready, unread: 1),
  BouncerEntry(
    control: ServerEntry(id: 'soju', name: 'soju', phase: _ready),
    networks: [
      ServerEntry(id: 'libera', name: 'Libera', phase: _ready, mentions: 2),
      ServerEntry(id: 'oftc', name: 'OFTC', phase: ConnectionPhase.negotiating),
    ],
  ),
  ServerEntry(id: 'river', name: 'River', phase: ConnectionPhase.disconnected),
  ServerEntry(id: 'moss', name: 'Moss', phase: _ready, hasAlert: true),
  ServerEntry(
    id: 'old',
    name: 'Old',
    phase: ConnectionPhase.disconnected,
    isOff: true,
  ),
];

ClientState sampleState(ConnectionPhase phase) => ClientState(
  phase: phase,
  me: const LocalUser(nick: 'maya', modes: '', metadata: {'status': 'she/her'}),
  caps: const [],
  confirmsCommands: false,
  extendedBans: const ExtendedBans(),
  isupport: const {},
  bouncerNetworks: const [],
  offeredModes: const [],
  commands: const [],
  bots: const [],
  can: const Abilities(reply: true, react: true, unreact: true, delete: true),
  services: const Services(openFileHosts: [], tokenServices: {}),
  watched: const [
    Watched(nick: 'theo', online: true),
    Watched(nick: 'kasper', online: true),
    Watched(nick: 'ines', online: false),
  ],
  call: VoiceRoom(
    channel: '^lounge',
    kind: VoiceRoomKind.publish,
    joined: true,
    participants: {
      for (final nick in ['theo', 'kasper', 'ines', 'bo']) nick: _caller(nick),
    },
    tracks: const [],
  ),
);

VoiceParticipant _caller(String nick) => VoiceParticipant(
  nick: nick,
  role: VoiceRole.publisher,
  mic: OnOff.on,
  video: OnOff.off,
  speaking: OnOff.off,
  deaf: OnOff.off,
  screen: OnOff.off,
  hand: OnOff.off,
);

TargetSummary sampleTarget(
  String name, {
  String? topic,
  int unread = 0,
  int mentions = 0,
  Map<String, String?> modes = const {},
  Map<String, String> metadata = const {},
  String? away,
  bool? online,
  int memberCount = 0,
  List<String> typing = const [],
  EncryptionState encryption = const EncryptionStateNone(),
  Allowed mayDeleteOthers = .no,
}) => TargetSummary(
  name: name,
  mayWrite: true,
  maySetTopic: .unknown,
  mayChangeModes: .no,
  mayInvite: .unknown,
  mayDeleteOthers: mayDeleteOthers,
  isChannel: '#^'.contains(name[0]),
  callKind: name.startsWith('^') ? VoiceRoomKind.publish : null,
  topic: topic,
  modes: modes,
  namedModes: const {},
  channelMetadata: '#^'.contains(name[0]) ? metadata : const {},
  person: '#^'.contains(name[0])
      ? null
      : Person(
          nick: name,
          bot: false,
          operator: false,
          metadata: metadata,
          away: away,
        ),
  online: online,
  memberCount: memberCount,
  unread: unread,
  mentions: mentions,
  readMarker: const ReadMarkerNeverRead(),
  typing: typing,
  encryption: encryption,
);

final List<TargetSummary> _smallChannels = [
  sampleTarget(
    '#general',
    topic: 'Fernwood · be kind, ask anything · rules at the top',
  ),
  sampleTarget(
    '#help',
    topic: 'Stuck? Paste the error, not a screenshot',
    unread: 5,
    mentions: 2,
  ),
  sampleTarget(
    '#meetups',
    topic: 'Thursday 7pm · Fernwood space, 2nd floor',
    unread: 3,
  ),
  sampleTarget('#design', topic: 'Icons, type, colour'),
  sampleTarget('#web', topic: 'frontend, css crimes', unread: 1),
  sampleTarget('#rust', topic: 'cargo build'),
  sampleTarget('#random', unread: 8, mentions: 1),
  sampleTarget('#music', topic: 'what are you listening to'),
  sampleTarget('^lounge'),
  sampleTarget('#staff', modes: {'k': null}),
];

final List<TargetSummary> _longChannels = [
  sampleTarget(
    '#general-discussion-about-everything-and-nothing',
    topic:
        'A topic that goes on far longer than the pane is wide, with a host '
        'name like irc.a-very-long-host-name.example.org at the end',
  ),
  sampleTarget(
    '#averyveryverylongchannelnamewithoutanybreaks',
    topic: 'Stuck?',
    modes: {'k': null},
    unread: 200,
    mentions: 120,
  ),
  sampleTarget('#عام', topic: 'قناة للنقاش العام'),
  sampleTarget('#雑談', topic: '自由に話しましょう'),
  sampleTarget(
    '#fw-announce',
    topic: 'News from the team',
    metadata: {'display-name': 'Announcements'},
  ),
];

final OrderTree _smallTree = const OrderTree()
    .including(_smallChannels.map((channel) => channel.name))
    .createFolder('Projects', holding: '#design')
    .place('#web', const Placement(group: 'folder 1'))
    .place('#rust', const Placement(group: 'folder 1'))
    .createFolder('Hangout', holding: '#random')
    .place('#music', const Placement(group: 'folder 2'))
    .setFolderOpen('folder 2', open: false);

final List<TargetSummary> _directs = [
  sampleTarget(
    'theo',
    unread: 2,
    mentions: 2,
    metadata: {'display-name': 'Theo'},
  ),
  sampleTarget('kasper', away: 'Lunch'),
  sampleTarget('ines', metadata: {'status': 'Back on Monday'}),
];

final List<TargetSummary> _bigChannels = [
  for (var folder = 0; folder < 20; folder++)
    for (var i = 0; i < 15; i++)
      sampleTarget(
        '#$folder-$i',
        topic: i.isEven ? 'Topic of channel $i in folder $folder' : null,
        unread: i % 5 == 0 ? 1 : 0,
        mentions: i % 7 == 0 ? 1 : 0,
      ),
];

OrderTree _bigTree() {
  var tree = const OrderTree().including(_bigChannels.map((c) => c.name));
  for (var folder = 0; folder < 20; folder++) {
    tree = tree.createFolder('Folder $folder', holding: '#$folder-1');
    for (var i = 2; i < 15; i++) {
      tree = tree.place(
        '#$folder-$i',
        Placement(group: 'folder ${folder + 1}'),
      );
    }
    tree = tree.setFolderOpen('folder ${folder + 1}', open: folder % 3 != 1);
  }
  return tree;
}
