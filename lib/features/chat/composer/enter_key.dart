import 'package:flutter/services.dart';

/// Some keyboards on the screen of Android report their Enter as a key event
/// too, and only one on real keys names the physical key.
bool isEnter(KeyEvent event) =>
    event.physicalKey == PhysicalKeyboardKey.enter ||
    event.physicalKey == PhysicalKeyboardKey.numpadEnter;
