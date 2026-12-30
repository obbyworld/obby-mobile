import 'package:flutter/widgets.dart';

/// How to draw the pictures a message names.
///
/// [trust] turns the name or address into something of type [T] that may be
/// loaded, or null. [build] only ever gets the former, so a message cannot
/// make it load an address nobody agreed to.
class TrustedPictures<T extends Object> {
  const new({required this.trust, required this.build});

  final T? Function(String value) trust;
  final Widget Function(BuildContext context, T trusted) build;

  Widget? draw(BuildContext context, String value) {
    final trusted = trust(value);
    return trusted == null ? null : build(context, trusted);
  }
}
