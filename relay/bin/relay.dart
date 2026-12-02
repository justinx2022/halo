// HALO relay: forwards end-to-end-encrypted frames between your devices.
// It never sees keys or plaintext. Run: dart run bin/relay.dart  (env PORT, HALO_IDS=id1,id2)
// Put it behind HTTPS (e.g. Caddy) so devices connect with wss://.
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final allowed = (Platform.environment['HALO_IDS'] ?? '').split(',').where((s) => s.isNotEmpty).toSet();
  final clients = <String, WebSocket>{};
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('HALO relay on :$port, ${allowed.isEmpty ? 'open to any device id' : '${allowed.length} allowed ids'}');
  await for (final req in server) {
    final id = req.uri.queryParameters['id'];
    final ok = req.uri.path == '/ws' && id != null && id.length == 16 && (allowed.isEmpty || allowed.contains(id));
    if (!ok || !WebSocketTransformer.isUpgradeRequest(req)) {
      req.response
        ..statusCode = 404
        ..close();
      continue;
    }
    final ws = await WebSocketTransformer.upgrade(req);
    ws.pingInterval = const Duration(seconds: 25);
    clients[id]?.close();
    clients[id] = ws;
    ws.listen((d) {
      if (d is! String || d.length > 1 << 20) return;
      try {
        final m = jsonDecode(d) as Map;
        clients[m['to']]?.add(jsonEncode({'from': id, 'd': m['d']}));
      } catch (_) {}
    }, onDone: () {
      if (clients[id] == ws) clients.remove(id);
    });
  }
}
