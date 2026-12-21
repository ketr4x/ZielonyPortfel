import 'dart:io';

import 'package:flutter/services.dart';

class PickedSafFolder {
  const PickedSafFolder({required this.uri, required this.name});

  final String uri;
  final String name;
}

class NativeBridge {
  NativeBridge._();

  static const _channel = MethodChannel('dev.ketr4x.zielony_portfel/native');

  static Future<PickedSafFolder?> pickBackupFolder() async {
    if (!Platform.isAndroid) return null;
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'pickBackupFolder',
      );
      if (result == null) return null;
      final uri = result['uri'] as String?;
      if (uri == null || uri.isEmpty) return null;
      return PickedSafFolder(
        uri: uri,
        name: (result['name'] as String?) ?? uri,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> writeBackupToFolder({
    required String treeUri,
    required String fileName,
    required String content,
  }) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('writeBackupToFolder', {
        'treeUri': treeUri,
        'fileName': fileName,
        'content': content,
      });
      return ok == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<String?> pickJsonFileContent() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<String>('pickJsonFile');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static final Map<Object, bool> _activeCheckoutTokens = {};

  /// Reference-counted checkout screen mode so nested/pushed CheckoutScreen routes
  /// never clobber keep-screen-on / max-brightness for an underlying active checkout screen.
  static Future<void> syncCheckoutScreenToken({
    required Object token,
    required bool enabled,
    required bool maxBrightness,
  }) async {
    if (enabled) {
      _activeCheckoutTokens[token] = maxBrightness;
    } else {
      _activeCheckoutTokens.remove(token);
    }

    final anyActive = _activeCheckoutTokens.isNotEmpty;
    final wantsMaxBrightness =
        anyActive && _activeCheckoutTokens.values.any((v) => v);
    await setCheckoutScreenMode(
      enabled: anyActive,
      maxBrightness: wantsMaxBrightness,
    );
  }

  static Future<void> setCheckoutScreenMode({
    required bool enabled,
    required bool maxBrightness,
  }) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setCheckoutScreenMode', {
        'enabled': enabled,
        'maxBrightness': maxBrightness,
      });
    } on PlatformException {
      // Non-fatal UI enhancement
    } on MissingPluginException {
      // Non-fatal UI enhancement (e.g., widget tests)
    }
  }
}
