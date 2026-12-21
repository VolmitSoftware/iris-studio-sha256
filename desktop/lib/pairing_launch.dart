import 'dart:io';

import 'package:flutter/services.dart';

/// macOS can open a .pair file before the shared editor is mounted.
class PairingLaunch {
  static const _channel = MethodChannel('iris.studio/pairing');
  int _generation = 0;

  Future<void> watch(void Function(String code)? show) async {
    if (!Platform.isMacOS) return;
    final generation = ++_generation;
    if (show == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'review' && call.arguments is String) {
        show(call.arguments as String);
      }
    });
    try {
      final pending = await _channel.invokeMethod<String>('ready');
      if (pending != null && generation == _generation) show(pending);
    } on MissingPluginException {
      // A debug app built before URL handling still supports manual pairing.
    }
  }
}
