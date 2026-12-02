import 'dart:io';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'win_native.dart';

/// Reads this device's status and runs allow-listed commands.
class Agent {
  final _bat = Battery();
  static const _ch = MethodChannel('halo/native');

  Future<Map<String, dynamic>> status() async {
    final m = <String, dynamic>{};
    try {
      m['battery'] = await _bat.batteryLevel;
      m['charging'] = await _bat.batteryState == BatteryState.charging;
    } catch (_) {}
    try {
      m['net'] = (await Connectivity().checkConnectivity()).map((e) => e.name).where((n) => n != 'none').join('+');
    } catch (_) {}
    if (Platform.isWindows) {
      m['cpu'] = cpuLoad();
      m['ram'] = memLoad();
    }
    return m;
  }

  List<Map<String, String>> get commands => Platform.isWindows
      ? const [
          {'id': 'lock', 'label': 'Lock'},
          {'id': 'sleep', 'label': 'Sleep'},
          {'id': 'voldown', 'label': 'Vol −'},
          {'id': 'volup', 'label': 'Vol +'},
          {'id': 'mute', 'label': 'Mute'},
          {'id': 'prev', 'label': '⏮'},
          {'id': 'playpause', 'label': '⏯'},
          {'id': 'next', 'label': '⏭'},
        ]
      : Platform.isAndroid
          ? const [
              {'id': 'ring', 'label': 'Ring'},
              {'id': 'stopring', 'label': 'Stop ring'},
              {'id': 'prev', 'label': '⏮'},
              {'id': 'playpause', 'label': '⏯'},
              {'id': 'next', 'label': '⏭'},
            ]
          : const [];

  Future<bool> run(String id) async {
    if (!commands.any((c) => c['id'] == id)) return false; // allow-list only
    try {
      switch (id) {
        case 'lock':
          return lockPc();
        case 'sleep':
          Future.delayed(const Duration(seconds: 1), sleepPc); // let the reply go out first
        case 'volup':
          key(0xAF);
        case 'voldown':
          key(0xAE);
        case 'mute':
          key(0xAD);
        case 'playpause' || 'next' || 'prev':
          final vk = {'playpause': 0xB3, 'next': 0xB0, 'prev': 0xB1}[id]!;
          if (Platform.isWindows) {
            key(vk);
          } else {
            await _ch.invokeMethod('media', id);
          }
        case 'ring':
          await _ch.invokeMethod('ring');
        case 'stopring':
          await _ch.invokeMethod('stopRing');
      }
      return true;
    } catch (_) {
      return false;
    }
  }
}
