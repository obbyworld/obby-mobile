import 'package:material_ui/material_ui.dart';

@immutable
class ObbyColors extends ThemeExtension<ObbyColors> {
  const new({
    required this.rail,
    required this.pane,
    required this.chat,
    required this.raised,
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.mention,
    required this.danger,
    required this.ok,
    required this.link,
  });

  static const dark = ObbyColors(
    rail: Color(0xFF121319),
    pane: Color(0xFF1A1B24),
    chat: Color(0xFF21232E),
    raised: Color(0xFF2C2F3D),
    text: Color(0xFFE6E7F0),
    muted: Color(0xFFA2A5B8),
    accent: Color(0xFF8E98FF),
    onAccent: Color(0xFF12131C),
    mention: Color(0xFFF2B84B),
    danger: Color(0xFFFF7A7D),
    ok: Color(0xFF4CC38A),
    link: Color(0xFF7DB7FF),
  );

  static const light = ObbyColors(
    rail: Color(0xFFE5E7F2),
    pane: Color(0xFFF1F2FA),
    chat: Color(0xFFFCFCFF),
    raised: Color(0xFFD3D7EB),
    text: Color(0xFF1B1D29),
    muted: Color(0xFF53566C),
    accent: Color(0xFF3D48C5),
    onAccent: Color(0xFFFFFFFF),
    mention: Color(0xFF7C4D00),
    danger: Color(0xFFA92027),
    ok: Color(0xFF10643F),
    link: Color(0xFF1B54AD),
  );

  /// Tells channels and people without a picture apart. No amber, since that
  /// belongs to mentions.
  static const identity = [
    Color(0xFF8E98FF),
    Color(0xFF4CC38A),
    Color(0xFFF58AC0),
    Color(0xFF5CC4F5),
    Color(0xFFFF8F8A),
    Color(0xFFC49BFF),
    Color(0xFF4FD1C5),
    Color(0xFFA9D15A),
  ];
  static const onIdentity = Color(0xFF12131C);

  /// The same colour for the same [name], in any case.
  static Color identityOf(String name) {
    final sum = name.toLowerCase().codeUnits.fold(
      0,
      (sum, unit) => (sum * 31 + unit) & 0xFFFF,
    );
    return identity[sum % identity.length];
  }

  static ObbyColors of(BuildContext context) =>
      Theme.of(context).extension<ObbyColors>()!;

  final Color rail;
  final Color pane;
  final Color chat;
  final Color raised;
  final Color text;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final Color mention;
  final Color danger;
  final Color ok;
  final Color link;

  List<Color> get surfaces => [rail, pane, chat, raised];
  List<Color> get inks => [text, muted, accent, mention, danger, ok, link];

  @override
  ObbyColors copyWith() => this;

  @override
  ObbyColors lerp(ObbyColors? other, double t) {
    if (other == null) return this;
    Color mix(Color from, Color to) => Color.lerp(from, to, t)!;
    return ObbyColors(
      rail: mix(rail, other.rail),
      pane: mix(pane, other.pane),
      chat: mix(chat, other.chat),
      raised: mix(raised, other.raised),
      text: mix(text, other.text),
      muted: mix(muted, other.muted),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      mention: mix(mention, other.mention),
      danger: mix(danger, other.danger),
      ok: mix(ok, other.ok),
      link: mix(link, other.link),
    );
  }
}
