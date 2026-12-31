import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:obby_mobile/data/links/hidden_characters.dart';
import 'package:obby_mobile/engine/calls/call_phone.dart';
import 'package:obby_mobile/features/calls/round_button.dart';
import 'package:obby_mobile/l10n/app_localizations.dart';
import 'package:obby_mobile/ui/reorder/row_sheet.dart';

/// Shows where the sound comes out, and lets the reader change it.
class SoundButton extends StatelessWidget {
  const new(this.phone, {super.key});

  final CallPhone phone;

  @override
  Widget build(BuildContext context) => RoundButton(
    label: L10n.of(context).callsSoundOutput,
    icon: switch (phone.devices.value.where((it) => it.isUsed).firstOrNull) {
      final used? => _iconOf(used),
      null => Icons.volume_up_rounded,
    },
    onPressed: () => _choose(context),
  );

  void _choose(BuildContext context) {
    final devices = phone.devices.value;
    if (devices case [final one, final other]) {
      return phone.playThrough((one.isUsed ? other : one).route);
    }
    final l10n = L10n.of(context);
    unawaited(
      showRowSheet(
        context,
        title: l10n.callsSoundOutput,
        actions: [
          for (final device in devices)
            RowAction(
              label: _nameOf(l10n, device),
              icon: _iconOf(device),
              isChecked: device.isUsed,
              onPressed: () => phone.playThrough(device.route),
            ),
        ],
      ),
    );
  }

  String _nameOf(L10n l10n, SoundDevice device) => switch (device.route) {
    .earpiece => l10n.callsEarpiece,
    .speaker => l10n.callsSpeaker,
    .wired => l10n.callsHeadphones,
    .bluetooth => shownName(device.name),
  };

  IconData _iconOf(SoundDevice device) => switch (device.route) {
    .earpiece => Icons.phone_in_talk_rounded,
    .speaker => Icons.volume_up_rounded,
    .wired => Icons.headphones_rounded,
    .bluetooth => Icons.bluetooth_audio_rounded,
  };
}
