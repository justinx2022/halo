// Wake-on-LAN and MAC address discovery.
import 'dart:io';

/// Sends a Wake-on-LAN magic packet for [mac] ("aa-bb-cc-dd-ee-ff" or with colons)
/// as a UDP broadcast on every usable interface.
Future<bool> wakeOnLan(String mac) async {
  final hex = mac.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
  if (hex.length != 12) return false;
  final addr = <int>[];
  for (var i = 0; i < 12; i += 2) {
    addr.add(int.parse(hex.substring(i, i + 2), radix: 16));
  }
  final pkt = <int>[...List.filled(6, 0xFF), ...List.filled(16, addr, growable: false).expand((e) => e)];
  var sent = false;
  RawDatagramSocket? s;
  try {
    s = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    s.broadcastEnabled = true;
    for (final target in ['255.255.255.255', '192.168.255.255', '10.255.255.255']) {
      try {
        sent = s.send(pkt, InternetAddress(target), 9) > 0 || sent;
      } catch (_) {}
    }
    // Also send on each interface's subnet broadcast for reliability.
    try {
      final ifs = await NetworkInterface.list();
      for (final i in ifs) {
        for (final a in i.addresses) {
          if (a.type != InternetAddressType.IPv4 || a.isLoopback) continue;
          final parts = a.address.split('.');
          if (parts.length != 4) continue;
          try {
            sent = s.send(pkt, InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'), 9) > 0 || sent;
          } catch (_) {}
        }
      }
    } catch (_) {}
  } catch (_) {} finally {
    s?.close();
  }
  return sent;
}

/// Best-effort MAC address of the primary network adapter.
/// Windows: parses `getmac`; Android: reads the wlan0 sysfs entry.
Future<String> myMac() async {
  try {
    if (Platform.isWindows) {
      final r = await Process.run('getmac', ['/fo', 'csv', '/nh']).timeout(const Duration(seconds: 5));
      // Lines like: "AA-BB-CC-DD-EE-FF   \Device\Tcpip_{...}"
      for (final line in r.stdout.toString().split('\n')) {
        final m = RegExp(r'"?([0-9A-Fa-f]{2}[-:]){5}[0-9A-Fa-f]{2}').firstMatch(line);
        if (m != null && !line.contains('Disabled') && !line.contains('Disconnected')) return m.group(0)!;
      }
    } else if (Platform.isAndroid) {
      for (final name in ['wlan0', 'eth0']) {
        try {
          final r = await Process.run('cat', ['/sys/class/net/$name/address']).timeout(const Duration(seconds: 2));
          final s = r.stdout.toString().trim();
          if (RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$').hasMatch(s)) return s;
        } catch (_) {}
      }
    }
  } catch (_) {}
  return '';
}
