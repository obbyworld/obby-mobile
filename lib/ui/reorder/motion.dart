import 'package:flutter/widgets.dart';

bool reducesMotion(BuildContext context) {
  final media = MediaQuery.of(context);
  return media.disableAnimations || media.reduceMotion;
}
