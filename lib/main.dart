import 'package:flutter/widgets.dart';
import 'package:obby_mobile/app/obby_app.dart';
import 'package:obby_mobile/data/net/network_guard.dart';

void main() {
  installNetworkGuard();
  runApp(const ObbyApp());
}
