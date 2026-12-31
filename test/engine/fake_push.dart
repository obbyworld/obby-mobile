import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:unifiedpush_platform_interface/data/failed_reason.dart';
import 'package:unifiedpush_platform_interface/data/public_key_set.dart';
import 'package:unifiedpush_platform_interface/data/push_endpoint.dart';
import 'package:unifiedpush_platform_interface/data/push_message.dart';
import 'package:unifiedpush_platform_interface/unifiedpush_platform_interface.dart';

/// The apps of a phone that bring a push.
final class FakePush extends UnifiedPushPlatform {
  /// Until the test ends. With [carrier], an earlier run chose that app.
  new install({this.carriers = const [], this.carrier}) {
    final before = UnifiedPushPlatform.instance;
    UnifiedPushPlatform.instance = this;
    addTearDown(() => UnifiedPushPlatform.instance = before);
  }

  final List<String> carriers;

  /// The app that the plugin saved, which it forgets with the last address.
  String? carrier;

  /// The key of each server that has an address.
  final Map<String, String?> registered = {};

  /// What each app heard, in order.
  final List<String> heard = [];

  late void Function(PushEndpoint endpoint, String instance) _onAddress;
  int listeners = 0;
  late void Function(FailedReason reason, String instance) _onFailure;

  void give(String address, String server) => _onAddress(
    PushEndpoint(address, PublicKeySet('public', 'secret')),
    server,
  );

  /// Brings a line of [server], which the phone can only open with our keys.
  /// Ends when the phone may sleep again.
  Future<void> bring(String server, String line, {bool opens = true}) async {
    final push = {
      'server': server,
      'content': utf8.encode(line),
      'isDecrypted': opens,
    };
    final done = Completer<ByteData?>();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          'world.obby.mobile/push',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('push', push),
          ),
          done.complete,
        );
    await done.future;
  }

  late void Function(String instance) _onEnd;

  /// The app that brings the push forgets [server] by itself.
  void end(String server) => _onEnd(server);

  void fail(FailedReason reason, String server) => _onFailure(reason, server);

  @override
  Future<List<String>> getDistributors(List<String> features) async => carriers;

  @override
  Future<String?> getDistributor() async => carrier;

  @override
  Future<void> saveDistributor(String distributor) async =>
      carrier = distributor;

  @override
  Future<bool> tryUseCurrentOrDefaultDistributor() async => carrier != null;

  @override
  Future<void> register(
    String instance,
    List<String> features,
    String? messageForDistributor,
    String? vapid,
  ) async {
    registered[instance] = vapid;
    heard.add('$carrier: +$instance');
  }

  @override
  Future<void> unregister(String instance) async {
    if (registered.remove(instance) == null) return;
    heard.add('$carrier: -$instance');
    if (registered.isEmpty) carrier = null;
  }

  @override
  Future<void> initializeCallback({
    void Function(PushEndpoint endpoint, String instance)? onNewEndpoint,
    void Function(FailedReason reason, String instance)? onRegistrationFailed,
    void Function(String instance)? onUnregistered,
    void Function(PushMessage message, String instance)? onMessage,
  }) async {
    listeners++;
    _onAddress = onNewEndpoint!;
    _onFailure = onRegistrationFailed!;
    _onEnd = onUnregistered!;
  }

  @override
  Future<void> initializeOnTempUnavailable(
    void Function(String instance)? onTempUnavailable,
  ) async {}

  @override
  void setLinuxOptions(LinuxOptions options) {}
}
