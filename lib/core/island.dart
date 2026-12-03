import 'dart:io';
import 'package:flutter/services.dart';

/// Android "dynamic island" support:
/// - live(): the ongoing notification, promoted to an Android 16 Live Update
///   (ColorOS 16 Fluid Cloud / status-bar chip where the system allows it).
/// - pill(): HALO's own island-style pill around the front camera (needs "display over other apps").
class Island {
  static const _ch = MethodChannel('halo/native');
  static String _last = '';

  static Future<void> live(String title, String text, {int progress = -1, String? chip}) async {
    if (!Platform.isAndroid) return;
    final key = '$title|$text|$progress|$chip';
    if (key == _last) return; // skip identical updates
    _last = key;
    try {
      await _ch.invokeMethod('live', {'title': title, 'text': text, 'progress': progress, 'chip': chip});
    } catch (_) {}
  }

  static Future<void> pill(String left, String right, Color colour) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('pill', {'left': left, 'right': right, 'color': colour.toARGB32()});
    } catch (_) {}
  }

  static Future<bool> canOverlay() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _ch.invokeMethod<bool>('canOverlay') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> askOverlay() async {
    try {
      await _ch.invokeMethod('askOverlay');
    } catch (_) {}
  }
}
