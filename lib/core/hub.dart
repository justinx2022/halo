import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'win_native.dart';
import 'win_extra.dart';
import 'wol.dart';
import 'backup.dart';
import 'history.dart';
import 'island.dart';
import '../theme.dart';
import 'agent.dart';
import 'catalogue.dart';
import 'identity.dart';
import 'keys.dart';

const discoPort = 47110, wsPort = 47111;

class LinkEvent {
  final String peer, type;
  final bool out;
  LinkEvent(this.peer, this.type, this.out);
}

/// One pipe to a peer (local WebSocket or via the relay), with its own encrypted session.
class Conn {
  final String route;
  final void Function(String) tx;
  final void Function() kill;
  SimpleKeyPair? eph;
  List<int>? ephPub;
  Seal? seal;
  Peer? peer;
  DateTime rx = DateTime.now();
  Conn(this.route, this.tx, this.kill);
  Future<void> send(Map<String, dynamic> m) async {
    if (seal != null) tx(jsonEncode({'t': 'e', 'd': await seal!.seal(m)}));
  }
}

class Peer {
  final String id;
  List<int> pub;
  Identity identity;
  bool trusted;
  String? ip;
  int port = wsPort;
  Conn? local, relay;
  bool connecting = false;
  Map<String, dynamic> status = {};
  List<Map> commands = [];
  int? latency, colour;
  String? mac;
  DateTime seen = DateTime.now();
  /// What this peer may do on this device.
  Map<String, bool> perms = {'cmd': true, 'files': true, 'clip': true, 'input': true};
  Peer(this.id, this.pub, this.identity, {this.trusted = false});
  Conn? get best => local ?? relay;
  String get route => local != null ? 'local' : relay != null ? 'relay' : 'offline';
  Look get look => resolveLook(identity);
  bool get isWindows => identity.os.toLowerCase().contains('windows');
  Map toJson() => {'pub': base64Encode(pub), 'idn': identity.toJson(), 'ip': ip, 'colour': colour, 'perms': perms, 'mac': mac};
}

class PairRequest {
  final Peer peer;
  final String code;
  final answer = Completer<bool>();
  PairRequest(this.peer, this.code);
}

class Hub extends ChangeNotifier {
  final keys = Keys();
  final agent = Agent();
  final peers = <String, Peer>{};
  final events = StreamController<LinkEvent>.broadcast();
  late SharedPreferences prefs;
  Identity me = const Identity();
  Map<String, dynamic> myStatus = {};
  int? myColour;
  bool ready = false;
  PairRequest? pairRequest;
  String? toast;
  String relayUrl = '', relayState = 'off';
  WebSocket? _relay;
  bool _relayBusy = false;
  final _relayConns = <String, Conn>{};
  RawDatagramSocket? _udp;
  // features
  List<Map> activity = [];
  bool autoLock = false, alerts = true;
  int relayBytes = 0;
  String? popup; // message to show full-screen
  Map? listing; // remote file browser result
  final _alerted = <String>{};
  final _incoming = <String, IOSink>{};
  final transfers = <String, double>{}; // name -> progress 0..1
  final history = HistoryStore();
  int _clipSeq = 0;

  Future<void> start() async {
    prefs = await SharedPreferences.getInstance();
    await keys.load(prefs);
    me = await detectIdentity();
    relayUrl = prefs.getString('relay') ?? '';
    myColour = prefs.getInt('mycolour');
    autoLock = prefs.getBool('autolock') ?? false;
    alerts = prefs.getBool('alerts') ?? true;
    if (Platform.isWindows && (prefs.getBool('stayawake') ?? false)) setStayAwake(true);
    activity = List<Map>.from(jsonDecode(prefs.getString('activity') ?? '[]') as List);
    (jsonDecode(prefs.getString('trusted') ?? '{}') as Map).forEach((id, v) {
      peers[id] = Peer(id, base64Decode(v['pub']), Identity.fromJson(v['idn']), trusted: true)
        ..ip = v['ip']
        ..colour = v['colour']
        ..mac = v['mac']
        ..perms = Map<String, bool>.from(v['perms'] ?? const {'cmd': true, 'files': true, 'clip': true, 'input': true});
    });
    await _server();
    await _discovery();
    if (Platform.isWindows) {
      _clipSeq = clipboardSeq();
      Timer.periodic(const Duration(seconds: 1), (_) => _watchClipboard());
    }
    _connectRelay();
    Timer.periodic(const Duration(seconds: 10), (_) => _tick());
    ready = true;
    _tick();
  }

  void _save() => prefs.setString('trusted', jsonEncode({for (final p in peers.values.where((p) => p.trusted)) p.id: p.toJson()}));

  // ---------- local network ----------
  Future<void> _server() async {
    try {
      final s = await HttpServer.bind(InternetAddress.anyIPv4, wsPort);
      s.listen((req) async {
        if (!WebSocketTransformer.isUpgradeRequest(req)) {
          req.response
            ..statusCode = 404
            ..close();
          return;
        }
        _attach(await WebSocketTransformer.upgrade(req), req.connectionInfo?.remoteAddress.address, initiate: false);
      });
    } catch (e) {
      debugPrint('server: $e');
    }
  }

  void _attach(WebSocket ws, String? ip, {required bool initiate, bool pair = false}) {
    late final Conn c;
    c = Conn('local', ws.add, () => ws.close());
    ws.listen((d) => _onRaw(c, d as String, ip: ip), onDone: () => _drop(c), onError: (_) => _drop(c));
    if (initiate) _hello(c, pair: pair);
  }

  Future<void> _discovery() async {
    try {
      final u = await RawDatagramSocket.bind(InternetAddress.anyIPv4, discoPort, reuseAddress: true);
      u.broadcastEnabled = true;
      u.listen((e) {
        final g = e == RawSocketEvent.read ? u.receive() : null;
        if (g == null) return;
        try {
          _onBeacon(jsonDecode(utf8.decode(g.data)) as Map, g.address.address);
        } catch (_) {}
      });
      _udp = u;
      Timer.periodic(const Duration(seconds: 3), (_) => _beacon());
      _beacon();
    } catch (e) {
      debugPrint('udp: $e');
    }
  }

  void _beacon() {
    final b = utf8.encode(jsonEncode({'halo': 1, 'pub': base64Encode(keys.pub), 'idn': me.toJson(), 'port': wsPort}));
    try {
      _udp?.send(b, InternetAddress('255.255.255.255'), discoPort);
    } catch (_) {}
  }

  Future<void> _onBeacon(Map m, String ip) async {
    if (m['halo'] != 1) return;
    final pub = base64Decode(m['pub']);
    final id = await fingerprint(pub);
    if (id == keys.id) return;
    final p = peers.putIfAbsent(id, () => Peer(id, pub, Identity.fromJson(m['idn'])))
      ..ip = ip
      ..port = m['port'] ?? wsPort
      ..seen = DateTime.now()
      ..identity = Identity.fromJson(m['idn']);
    if (p.trusted && p.local == null && keys.id.compareTo(id) < 0) _dial(p); // lower id dials, avoids duplicates
    notifyListeners();
  }

  Future<void> _dial(Peer p, {bool pair = false}) async {
    if (p.connecting || p.ip == null) return;
    p.connecting = true;
    try {
      final ws = await WebSocket.connect('ws://${p.ip}:${p.port}/').timeout(const Duration(seconds: 4));
      _attach(ws, p.ip, initiate: true, pair: pair);
    } catch (_) {
    } finally {
      p.connecting = false;
    }
  }

  // ---------- relay (reach devices on other networks) ----------
  Future<void> _connectRelay() async {
    if (relayUrl.isEmpty || _relayBusy || _relay != null) {
      relayState = relayUrl.isEmpty ? 'off' : relayState;
      return;
    }
    _relayBusy = true;
    relayState = 'connecting';
    notifyListeners();
    try {
      final ws = await WebSocket.connect('$relayUrl/ws?id=${keys.id}').timeout(const Duration(seconds: 8));
      ws.pingInterval = const Duration(seconds: 25);
      _relay = ws;
      relayState = 'online';
      ws.listen((d) {
        try {
          relayBytes += (d as String).length;
          final m = jsonDecode(d) as Map;
          _onRaw(_relayConn(m['from'] as String), m['d'] as String);
        } catch (_) {}
      }, onDone: _relayLost, onError: (_) => _relayLost());
    } catch (_) {
      _relayBusy = false;
      _relayLost();
      return;
    }
    _relayBusy = false;
    notifyListeners();
  }

  void _relayLost() {
    _relay = null;
    for (final c in _relayConns.values.toList()) {
      _drop(c);
    }
    _relayConns.clear();
    relayState = relayUrl.isEmpty ? 'off' : 'retrying';
    notifyListeners();
    if (relayUrl.isNotEmpty) Future.delayed(const Duration(seconds: 5), _connectRelay);
  }

  Conn _relayConn(String id) => _relayConns.putIfAbsent(id, () {
        late final Conn c;
        c = Conn('relay', (s) {
          relayBytes += s.length;
          _relay?.add(jsonEncode({'to': id, 'd': s}));
        }, () {
          if (_relayConns[id] == c) _relayConns.remove(id);
          _drop(c);
        });
        return c;
      });

  // ---------- handshake + messages ----------
  Future<void> _hello(Conn c, {bool pair = false, bool reply = false}) async {
    c.eph = await X25519().newKeyPair();
    c.ephPub = (await c.eph!.extractPublicKey()).bytes;
    c.tx(jsonEncode({'t': 'hi', 'pub': base64Encode(keys.pub), 'eph': base64Encode(c.ephPub!), 'idn': me.toJson(), 'pair': pair, 'r': reply}));
  }

  Future<void> _onRaw(Conn c, String raw, {String? ip}) async {
    c.rx = DateTime.now();
    final Map m;
    try {
      m = jsonDecode(raw) as Map;
    } catch (_) {
      return;
    }
    if (m['t'] == 'e') {
      final msg = c.seal == null ? null : await c.seal!.open(m['d'] as String);
      if (msg != null && c.peer != null) _handle(c.peer!, msg);
      return;
    }
    if (m['t'] != 'hi') return;
    final pub = base64Decode(m['pub'] as String);
    final id = await fingerprint(pub);
    if (id == keys.id) return;
    final p = peers.putIfAbsent(id, () => Peer(id, pub, Identity.fromJson(m['idn'])));
    p.identity = Identity.fromJson(m['idn']);
    if (ip != null) p.ip = ip;
    if (!p.trusted) {
      // Pairing only happens on the local network, never through the relay.
      if (m['pair'] != true || c.route != 'local') return c.kill();
      final req = PairRequest(p, await pairCode(keys.pub, pub));
      pairRequest = req;
      notifyListeners();
      final ok = await req.answer.future.timeout(const Duration(seconds: 60), onTimeout: () => false);
      pairRequest = null;
      notifyListeners();
      if (!ok) return c.kill();
      p.trusted = true;
      _save();
    }
    if (m['r'] != true) await _hello(c, reply: true);
    c.seal = await Seal.derive(keys.kp, pub, c.eph!, c.ephPub!, base64Decode(m['eph'] as String));
    c.peer = p;
    final old = c.route == 'local' ? p.local : p.relay;
    if (c.route == 'local') {
      p.local = c;
    } else {
      p.relay = c;
    }
    if (old != null && old != c) old.kill();
    if (old == null) log(p.look.name, 'connected (${c.route})', 'link');
    _save();
    await _sendTo(p, {'t': 'cmds', 'b': agent.commands});
    await _sendTo(p, {'t': 'status', 'b': myStatus});
    notifyListeners();
  }

  void _drop(Conn c) {
    final p = c.peer;
    if (p == null) return;
    if (p.local == c) {
      p.local = null;
      log(p.look.name, 'left the local network', 'link');
      // Routine: phone leaves home Wi-Fi -> lock this PC.
      if (autoLock && Platform.isWindows && p.identity.cls == 'phone' && p.trusted) {
        lockPc();
        log('This PC', 'locked because ${p.look.name} left', 'routine');
      }
    }
    if (p.relay == c) p.relay = null;
    notifyListeners();
  }

  Future<void> _sendTo(Peer p, Map<String, dynamic> m) async {
    final c = p.best;
    if (c == null) return;
    await c.send(m);
    events.add(LinkEvent(p.id, m['t'] as String, true));
  }

  Future<void> _handle(Peer p, Map m) async {
    events.add(LinkEvent(p.id, '${m['t']}', false));
    p.seen = DateTime.now();
    switch (m['t']) {
      case 'status':
        p.status = Map<String, dynamic>.from(m['b'] as Map);
        final mac = '${p.status['mac'] ?? ''}';
        if (mac.isNotEmpty && mac != p.mac) {
          p.mac = mac; // remembered for Wake-on-LAN
          _save();
        }
      case 'cmds':
        p.commands = List<Map>.from(m['b'] as List);
      case 'cmd' when p.perms['cmd']! && m['id'] == 'screenshot' && Platform.isWindows:
        final png = captureScreenPng();
        if (png != null) {
          final f = File('${Directory.systemTemp.path}${Platform.pathSeparator}screenshot-${DateTime.now().millisecondsSinceEpoch}.png');
          await f.writeAsBytes(png);
          await sendFile(p, f);
          await f.delete();
        }
        log(p.look.name, 'took a screenshot here', 'cmd');
      case 'vol' when p.perms['cmd']! && Platform.isWindows:
        setVolume(((m['v'] as num) / 100).clamp(0, 1).toDouble());
      case 'cmd' when p.perms['cmd']!:
        final ok = await agent.run('${m['id']}');
        log(p.look.name, 'ran ${m['id']} here (${p.route})', 'cmd');
        await _sendTo(p, {'t': 'res', 'id': m['id'], 'ok': ok});
      case 'res':
        _say('${p.look.name}: ${m['id']} ${m['ok'] == true ? 'done' : 'failed'}');
      case 'clip' when p.perms['clip']!:
        final text = '${m['text'] ?? ''}';
        if (!(Platform.isWindows && writeClipboardText(text))) await Clipboard.setData(ClipboardData(text: text));
        if (Platform.isWindows) _clipSeq = clipboardSeq();
        _say('Clipboard received from ${p.look.name}');
      case 'url' when p.perms['clip']!:
        final u = Uri.tryParse('${m['url']}');
        if (u != null && (u.scheme == 'http' || u.scheme == 'https')) await launchUrl(u, mode: LaunchMode.externalApplication);
        log(p.look.name, 'opened ${m['url']}', 'clip');
      case 'msg' when p.perms['cmd']!:
        popup = '${p.look.name}: ${m['text']}';
      case 'lost' when p.perms['cmd']!:
        // Lost mode: lock, ring, and show a message.
        popup = '${m['text'] ?? 'This device is lost. Please contact the owner.'}';
        for (final id in ['lock', 'ring']) {
          await agent.run(id);
        }
        log(p.look.name, 'turned on lost mode', 'security');
      case 'mouse' when p.perms['input']! && Platform.isWindows:
        mouseMove(m['dx'] as int, m['dy'] as int);
      case 'click' when p.perms['input']! && Platform.isWindows:
        mouseClick(m['right'] == true);
      case 'scroll' when p.perms['input']! && Platform.isWindows:
        mouseScroll(m['d'] as int);
      case 'type' when p.perms['input']! && Platform.isWindows:
        typeText('${m['text']}');
      case 'ls' when p.perms['files']!:
        await _sendTo(p, {'t': 'lsr', ...await _list('${m['path'] ?? ''}')});
      case 'lsr':
        listing = Map.from(m);
      case 'get' when p.perms['files']!:
        final path = await _safePath('${m['path']}');
        if (path != null) await sendFile(p, File(path));
      case 'file' when p.perms['files']!:
        await _receiveChunk(p, m);
      case 'ping':
        await _sendTo(p, {'t': 'pong', 'ts': m['ts']});
      case 'pong':
        p.latency = DateTime.now().millisecondsSinceEpoch - (m['ts'] as int);
    }
    notifyListeners();
  }

  void log(String dev, String text, String kind) {
    activity.insert(0, {'ts': DateTime.now().millisecondsSinceEpoch, 'dev': dev, 'text': text, 'kind': kind});
    if (activity.length > 300) activity.removeLast();
    prefs.setString('activity', jsonEncode(activity));
  }

  /// Low battery, charged, CPU/RAM high — once per condition until it clears.
  void _checkAlerts(String name, Map<String, dynamic> s) {
    if (!alerts) return;
    final b = s['battery'] as int?, ch = s['charging'] == true;
    final conds = {
      'low': b != null && b <= 15 && !ch,
      'full': b == 100 && ch,
      'cpu': (s['cpu'] as int? ?? 0) >= 90,
      'ram': (s['ram'] as int? ?? 0) >= 92,
    };
    const text = {'low': 'battery low', 'full': 'fully charged', 'cpu': 'CPU above 90%', 'ram': 'memory almost full'};
    conds.forEach((k, on) {
      final key = '$name:$k';
      if (on && _alerted.add(key)) {
        _say('$name: ${text[k]}${k == 'low' ? ' ($b%)' : ''}');
        log(name, text[k]!, 'alert');
      } else if (!on) {
        _alerted.remove(key);
      }
    });
  }

  Future<void> _tick() async {
    myStatus = await agent.status();
    history.add('me', myStatus);
    for (final p in peers.values.where((p) => p.best != null)) {
      history.add(p.id, p.status);
    }
    if (transfers.isEmpty) _islandStatus();
    _checkAlerts(resolveLook(me).name, myStatus);
    for (final p in peers.values.where((p) => p.trusted && p.best != null)) {
      _checkAlerts(p.look.name, p.status);
    }
    final now = DateTime.now();
    for (final p in peers.values.where((p) => p.trusted).toList()) {
      for (final c in [p.local, p.relay]) {
        if (c != null && now.difference(c.rx).inSeconds > 35) {
          c.kill();
          _drop(c);
        }
      }
      if (p.best != null) {
        await _sendTo(p, {'t': 'status', 'b': myStatus});
        await _sendTo(p, {'t': 'ping', 'ts': now.millisecondsSinceEpoch});
      } else if (keys.id.compareTo(p.id) < 0) {
        if (p.ip != null) _dial(p);
        if (_relay != null) {
          _relayConns.remove(p.id);
          _hello(_relayConn(p.id));
        }
      }
    }
    notifyListeners();
  }

  // ---------- actions from the UI ----------
  Future<void> pair(Peer p) async {
    p.trusted = true;
    _save();
    await _dial(p, pair: true);
  }

  void unpair(Peer p) {
    p.trusted = false;
    p.local?.kill();
    p.relay?.kill();
    _save();
    notifyListeners();
  }

  Future<void> command(Peer p, String id) => _sendTo(p, {'t': 'cmd', 'id': id});

  Future<void> sendClipboard(Peer p) async {
    final text = Platform.isWindows ? readClipboardText() : (await Clipboard.getData('text/plain'))?.text;
    if (text != null) await _sendTo(p, {'t': 'clip', 'text': text});
  }

  Future<void> send(Peer p, Map<String, dynamic> m) => _sendTo(p, m);

  bool option(String k) => prefs.getBool(k) ?? false;

  Future<void> wake(Peer p) async {
    final ok = p.mac != null && await wakeOnLan(p.mac!);
    _say(ok ? 'Wake signal sent to ${p.look.name}' : 'No network address known for ${p.look.name} yet');
    if (ok) log(p.look.name, 'wake signal sent', 'cmd');
    notifyListeners();
  }

  Future<String?> backup() => Backup.save(prefs);
  Future<String?> restore() => Backup.restore(prefs, () async {});

  void setPerm(Peer p, String k, bool v) {
    p.perms[k] = v;
    _save();
    notifyListeners();
  }

  void setOption(String k, bool v) {
    if (k == 'autolock') autoLock = v;
    if (k == 'alerts') alerts = v;
    if (k == 'stayawake' && Platform.isWindows) setStayAwake(v);
    if (k == 'autostart' && Platform.isWindows) setAutostart(v);
    prefs.setBool(k, v);
    notifyListeners();
  }

  /// Scenes: one tap, several devices.
  Future<void> scene(String name) async {
    final ids = switch (name) {
      'Pause all' => ['playpause'],
      'Quiet' => ['mute'],
      'Lock all' => ['lock'],
      'Find phone' => ['ring'],
      _ => <String>[],
    };
    for (final id in ids) {
      if (agent.commands.any((c) => c['id'] == id) && id != 'ring') await agent.run(id);
      for (final p in peers.values.where((p) => p.best != null && p.commands.any((c) => c['id'] == id))) {
        await command(p, id);
      }
    }
    log('Scene', name, 'cmd');
    notifyListeners();
  }

  // ---------- files ----------
  Future<Directory> _inbox() async {
    final base = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    return Directory('${base.path}${Platform.pathSeparator}HALO').create(recursive: true);
  }

  Future<String> _root() async =>
      Platform.isWindows ? Platform.environment['USERPROFILE'] ?? 'C:\\' : (await _inbox()).path;

  /// Only paths inside the user's home folder (Windows) or the HALO folder (Android) can be browsed.
  Future<String?> _safePath(String path) async {
    final root = await _root();
    final full = File(path.isEmpty ? root : path).absolute.path;
    final f = full.toLowerCase(), r = root.toLowerCase();
    return (f == r || f.startsWith(r.endsWith(Platform.pathSeparator) ? r : r + Platform.pathSeparator)) && !full.contains('..') ? full : null;
  }

  Future<Map<String, dynamic>> _list(String path) async {
    final dir = await _safePath(path);
    if (dir == null || !Directory(dir).existsSync()) return {'path': path, 'entries': [], 'error': 'not allowed'};
    final entries = <Map>[];
    try {
      for (final e in Directory(dir).listSync().take(500)) {
        final isDir = e is Directory;
        entries.add({'name': e.uri.pathSegments.where((s) => s.isNotEmpty).last, 'path': e.path, 'dir': isDir, 'size': isDir ? 0 : (e as File).lengthSync()});
      }
    } catch (_) {}
    entries.sort((a, b) => a['dir'] == b['dir'] ? '${a['name']}'.toLowerCase().compareTo('${b['name']}'.toLowerCase()) : (a['dir'] == true ? -1 : 1));
    return {'path': dir, 'root': await _root(), 'sep': Platform.pathSeparator, 'entries': entries};
  }

  Future<void> sendFile(Peer p, File f) async {
    const chunk = 48 * 1024;
    final name = f.uri.pathSegments.last, size = await f.length(), id = '${DateTime.now().microsecondsSinceEpoch}';
    final n = max(1, (size / chunk).ceil());
    var i = 0;
    await for (final part in _chunks(f, chunk)) {
      await _sendTo(p, {'t': 'file', 'id': id, 'name': name, 'size': size, 'i': i, 'n': n, 'data': base64Encode(part)});
      transfers['↑ $name'] = ++i / n;
      Island.live('Sending $name', 'to ${p.look.name}', progress: (i * 100 ~/ n), chip: '${i * 100 ~/ n}%');
      notifyListeners();
    }
    transfers.remove('↑ $name');
    log(p.look.name, 'sent $name (${(size / 1024).round()} KB)', 'file');
    notifyListeners();
  }

  Stream<List<int>> _chunks(File f, int size) async* {
    final buf = <int>[];
    await for (final b in f.openRead()) {
      buf.addAll(b);
      while (buf.length >= size) {
        yield buf.sublist(0, size);
        buf.removeRange(0, size);
      }
    }
    if (buf.isNotEmpty || await f.length() == 0) yield buf;
  }

  Future<void> _receiveChunk(Peer p, Map m) async {
    final id = '${m['id']}', name = '${m['name']}'.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final i = m['i'] as int, n = m['n'] as int;
    if (i == 0) _incoming[id] = File('${(await _inbox()).path}${Platform.pathSeparator}$name').openWrite();
    final sink = _incoming[id];
    if (sink == null) return;
    sink.add(base64Decode(m['data'] as String));
    transfers['↓ $name'] = (i + 1) / n;
    Island.live('Receiving $name', 'from ${p.look.name}', progress: ((i + 1) * 100 ~/ n), chip: '${(i + 1) * 100 ~/ n}%');
    if (i == n - 1) {
      await sink.close();
      _incoming.remove(id);
      transfers.remove('↓ $name');
      _say('Received $name from ${p.look.name} (saved in Downloads/HALO)');
      log(p.look.name, 'received $name', 'file');
    }
  }

  /// One place for user-facing events: in-app toast + island pill on Android.
  void _say(String s, {Color colour = C.cyan}) {
    toast = s;
    final i = s.indexOf(': ');
    Island.pill(i > 0 ? s.substring(0, i) : 'HALO', i > 0 ? s.substring(i + 2) : s, colour);
  }

  void _islandStatus() {
    final on = peers.values.where((p) => p.trusted && p.best != null).toList();
    Island.live(on.isEmpty ? 'HALO' : on.map((p) => p.look.name).join(' · '),
        on.isEmpty ? 'Waiting for your devices' : '${on.length} connected · ${on.first.route}', chip: on.isEmpty ? null : '${on.length} on');
  }

  /// Windows: when "Sync clipboard automatically" is on, send every copy to connected devices.
  void _watchClipboard() {
    final s = clipboardSeq();
    if (s == _clipSeq) return;
    _clipSeq = s;
    if (!option('autosync')) return;
    final text = readClipboardText();
    if (text == null || text.isEmpty || text.length > 100000) return;
    for (final p in peers.values.where((p) => p.trusted && p.best != null)) {
      _sendTo(p, {'t': 'clip', 'text': text});
    }
  }

  /// Writes the activity log as CSV into Downloads/HALO and returns the path.
  Future<String> exportActivity() async {
    String q(Object? v) => '"${'$v'.replaceAll('"', '""')}"';
    final rows = ['time,device,event,kind', for (final a in activity) [DateTime.fromMillisecondsSinceEpoch(a['ts'] as int).toIso8601String(), a['dev'], a['text'], a['kind']].map(q).join(',')];
    final f = File('${(await _inbox()).path}${Platform.pathSeparator}halo-activity-${DateTime.now().millisecondsSinceEpoch}.csv');
    await f.writeAsString(rows.join('\n'));
    return f.path;
  }

  Future<void> openInbox() async => launchUrl(Uri.file((await _inbox()).path));

  void setRelay(String url) {
    relayUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    prefs.setString('relay', relayUrl);
    final r = _relay;
    _relay = null;
    r?.close();
    _connectRelay();
  }

  void setColour(Peer? p, int c) {
    if (p == null) {
      myColour = c;
      prefs.setInt('mycolour', c);
    } else {
      p.colour = c;
      _save();
    }
    notifyListeners();
  }
}
