import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../core/catalogue.dart';
import '../core/hub.dart';
import '../core/keys.dart';
import '../theme.dart';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'avatar.dart';
import 'extra.dart';
import '../core/island.dart';
import 'link.dart';

class Home extends StatefulWidget {
  final Hub hub;
  const Home({super.key, required this.hub});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  Hub get hub => widget.hub;
  final pulses = <String, List<Pulse>>{};
  StreamSubscription? _sub;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    hub.addListener(_changed);
    _sub = hub.events.stream.listen((e) => (pulses[e.peer] ??= []).add(Pulse(typeColour(e.type), e.out)));
  }

  @override
  void dispose() {
    hub.removeListener(_changed);
    _sub?.cancel();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final r = hub.pairRequest;
    if (r != null && !_asking) _askPair(r);
    final pop = hub.popup;
    if (pop != null) {
      hub.popup = null;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: C.panel,
          content: Text(pop, style: const TextStyle(fontSize: 20)),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
    }
    if (hub.toast != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hub.toast!), backgroundColor: C.raised));
      hub.toast = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final trusted = hub.peers.values.where((p) => p.trusted).toList();
    final nearby = hub.peers.values.where((p) => !p.trusted && DateTime.now().difference(p.seen).inSeconds < 15).toList();
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            _header(trusted),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final s in ['Pause all', 'Quiet', 'Lock all', 'Find phone'])
                  Padding(padding: const EdgeInsets.only(right: 6), child: ActionChip(label: Text(s, style: const TextStyle(fontSize: 11)), onPressed: () => hub.scene(s))),
                for (final t in hub.transfers.entries)
                  Padding(padding: const EdgeInsets.only(left: 6), child: Chip(label: Text('${t.key} ${(t.value * 100).round()}%', style: const TextStyle(fontSize: 11, color: C.green)))),
              ]),
            ),
            Expanded(child: LayoutBuilder(builder: (_, box) => _canvas(box.biggest, trusted))),
            if (nearby.isNotEmpty) _nearby(nearby),
          ]),
        ),
      ),
    );
  }

  Widget _header(List<Peer> trusted) {
    final online = trusted.where((p) => p.best != null).length;
    return Row(children: [
      const Expanded(child: Text('MY DEVICES / LIVE', style: label)),
      const Text('H A L O', style: TextStyle(fontSize: 22, letterSpacing: 6, fontWeight: FontWeight.w300)),
      Expanded(
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Flexible(child: Text('$online/${trusted.length} ONLINE · RELAY ${hub.relayState.toUpperCase()}', style: label, overflow: TextOverflow.ellipsis)),
          IconButton(
              icon: const Icon(Icons.history, size: 18, color: C.dim),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ActivityPage(hub: hub)))),
          IconButton(icon: const Icon(Icons.tune, size: 18, color: C.dim), onPressed: _settings),
        ]),
      ),
    ]);
  }

  Widget _canvas(Size s, List<Peer> peers) {
    final wide = s.width > s.height;
    final scale = min(1.0, s.shortestSide / 420);
    final self = wide ? Offset(s.width * .27, s.height * .5) : Offset(s.width * .5, s.height * .24);
    final pos = [
      for (var i = 0; i < peers.length; i++)
        wide ? Offset(s.width * .74, s.height * (i + 1) / (peers.length + 1)) : Offset(s.width * (i + 1) / (peers.length + 1), s.height * .7)
    ];
    final myLook = resolveLook(hub.me);
    return Stack(clipBehavior: Clip.none, children: [
      for (var i = 0; i < peers.length; i++)
        Positioned.fill(child: LinkView(from: self, to: pos[i], route: peers[i].route, pulses: pulses[peers[i].id] ??= [], latency: peers[i].latency)),
      _device(self, myLook, Color(hub.myColour ?? myLook.body), hub.myStatus, 'THIS DEVICE', true, scale, () => _sheet(null)),
      for (var i = 0; i < peers.length; i++)
        _device(pos[i], peers[i].look, Color(peers[i].colour ?? peers[i].look.body), peers[i].status,
            peers[i].route == 'offline' ? 'OFFLINE' : '${peers[i].route.toUpperCase()}${peers[i].latency != null ? ' · ${peers[i].latency} MS' : ''}',
            peers[i].best != null, scale, () => _sheet(peers[i])),
      if (peers.isEmpty)
        const Align(
          alignment: Alignment(0, .75),
          child: Text('Open HALO on another device on the same Wi-Fi, then tap it under NEARBY to pair.', style: TextStyle(color: C.dim), textAlign: TextAlign.center),
        ),
    ]);
  }

  Widget _device(Offset at, Look look, Color body, Map<String, dynamic> st, String tag, bool on, double scale, VoidCallback tap) {
    final sz = avatarSize(look.cls) * scale;
    final chips = <String>[
      if (st['battery'] != null) '${st['battery']}%${st['charging'] == true ? ' ⚡' : ''}',
      if (st['cpu'] != null) 'CPU ${st['cpu']}%',
      if (st['ram'] != null) 'RAM ${st['ram']}%',
      if ((st['net'] ?? '') != '') '${st['net']}'.toUpperCase(),
    ];
    return Positioned(
      left: at.dx - 120,
      top: at.dy - sz.height / 2,
      width: 240,
      child: GestureDetector(
        onTap: tap,
        child: Column(children: [
          SizedBox.fromSize(size: sz, child: CustomPaint(painter: AvatarPainter(look, body, on))),
          const SizedBox(height: 8),
          Text(look.name, style: const TextStyle(fontSize: 13, letterSpacing: 1)),
          Text(tag, style: label.copyWith(color: on ? C.green : C.red, fontSize: 9)),
          const SizedBox(height: 4),
          Wrap(spacing: 4, runSpacing: 4, alignment: WrapAlignment.center, children: [
            for (final c in chips)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: C.raised, borderRadius: BorderRadius.circular(4), border: Border.all(color: C.border)),
                child: Text(c, style: const TextStyle(fontSize: 10)),
              ),
          ]),
        ]),
      ),
    );
  }

  Widget _nearby(List<Peer> l) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
        child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          const Text('NEARBY', style: label),
          for (final p in l) OutlinedButton(onPressed: () => _confirmPair(p), child: Text('Pair ${p.look.name}')),
        ]),
      );

  Widget _btn(String t, Color c, VoidCallback f) =>
      OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: c, side: BorderSide(color: c.withValues(alpha: .5))), onPressed: f, child: Text(t));

  void _sheet(Peer? p) {
    final look = p?.look ?? resolveLook(hub.me);
    final idn = p?.identity ?? hub.me;
    showModalBottomSheet(
      context: context,
      backgroundColor: C.panel,
      isScrollControlled: true,
      builder: (ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(look.name, style: const TextStyle(fontSize: 18)),
          Text([idn.brand, idn.model, idn.os, if (p != null) p.route].where((s) => s.isNotEmpty).join(' · '), style: const TextStyle(color: C.dim)),
          const SizedBox(height: 14),
          if (p != null)
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in p.commands)
                _btn('${c['label'] ?? c['id']}', const {'shutdown', 'reboot'}.contains(c['id']) ? C.red : C.amber, () async {
                  // Destructive commands need a second tap.
                  if (const {'shutdown', 'reboot'}.contains(c['id'])) {
                    final what = c['id'] == 'shutdown' ? 'Shut down' : 'Restart';
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (d) => AlertDialog(
                        backgroundColor: C.panel,
                        title: Text('$what ${p.look.name}?'),
                        content: const Text('Unsaved work on that device will be lost.', style: TextStyle(color: C.dim)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                          FilledButton(style: FilledButton.styleFrom(backgroundColor: C.red), onPressed: () => Navigator.pop(d, true), child: Text(what)),
                        ],
                      ),
                    );
                    if (ok != true) return;
                  }
                  hub.command(p, '${c['id']}');
                }),
              _btn('Send clipboard', C.violet, () => hub.sendClipboard(p)),
              _btn('Send link', C.violet, () async {
                final u = await promptText(context, 'Open link on ${p.look.name}', 'https://…');
                if (u != null && u.isNotEmpty) hub.send(p, {'t': 'url', 'url': u.startsWith('http') ? u : 'https://$u'});
              }),
              _btn('Send file', C.green, () async {
                final r = await FilePicker.pickFiles();
                final path = r.isEmpty ? null : r.first.path;
                if (path != null) hub.sendFile(p, File(path));
              }),
              _btn('Browse files', C.green, () => Navigator.push(context, MaterialPageRoute(builder: (_) => BrowserPage(hub: hub, peer: p)))),
              if (p.isWindows) _btn('Trackpad', C.cyan, () => Navigator.push(context, MaterialPageRoute(builder: (_) => TrackpadPage(hub: hub, peer: p)))),
              _btn('Message', C.cyan, () async {
                final t = await promptText(context, 'Show a message on ${p.look.name}', 'Message');
                if (t != null && t.isNotEmpty) hub.send(p, {'t': 'msg', 'text': t});
              }),
              _btn('Lost mode', C.pink, () async {
                final t = await promptText(context, 'Lost mode: lock, ring and show', 'Message on screen', initial: 'This device is lost. Call the owner.');
                if (t != null) hub.send(p, {'t': 'lost', 'text': t});
              }),
              if (p.best == null && p.mac != null) _btn('Wake up', C.green, () => hub.wake(p)),
              if (p.status['vol'] != null)
                SizedBox(
                  width: 220,
                  child: Row(children: [
                    const Icon(Icons.volume_up, size: 16, color: C.dim),
                    Expanded(
                      child: StatefulBuilder(builder: (_, set) {
                        var v = (p.status['vol'] as num).toDouble();
                        return Slider(value: v.clamp(0, 100), max: 100, onChanged: (x) => set(() {
                                  v = x;
                                  p.status['vol'] = x.round();
                                }), onChangeEnd: (x) => hub.send(p, {'t': 'vol', 'v': x.round()}));
                      }),
                    ),
                  ]),
                ),
              _btn('Unpair', C.red, () {
                hub.unpair(p);
                Navigator.pop(ctx);
              }),
            ]),
          if (p != null) ...[
            const SizedBox(height: 10),
            const Text('WHAT IT MAY DO ON THIS DEVICE', style: label),
            StatefulBuilder(
              builder: (_, set) => Wrap(spacing: 6, children: [
                for (final k in const {'cmd': 'Commands', 'files': 'Files', 'clip': 'Clipboard & links', 'input': 'Mouse & keyboard'}.entries)
                  FilterChip(
                    label: Text(k.value, style: const TextStyle(fontSize: 11)),
                    selected: p.perms[k.key]!,
                    onSelected: (v) => set(() => hub.setPerm(p, k.key, v)),
                  ),
              ]),
            ),
          ],
          if (p == null) ...[
            const SizedBox(height: 6),
            _btn('Open received files', C.green, hub.openInbox),
          ],
          Builder(builder: (_) {
            final h = hub.history.map[p?.id ?? 'me'] ?? const [];
            List<num> pick(String k) => [for (final s in h) if (s[k] != null) s[k] as num];
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(spacing: 16, runSpacing: 8, children: [
                Spark('BATTERY', pick('bat'), C.green),
                if (pick('cpu').isNotEmpty) Spark('CPU', pick('cpu'), C.amber),
                if (pick('ram').isNotEmpty) Spark('MEMORY', pick('ram'), C.violet),
              ]),
            );
          }),
          if (look.colours.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('WHICH ONE IS YOURS?', style: label),
            const SizedBox(height: 8),
            Wrap(spacing: 10, children: [
              for (final e in look.colours.entries)
                Tooltip(
                  message: e.key,
                  child: InkWell(
                    onTap: () {
                      hub.setColour(p, e.value);
                      Navigator.pop(ctx);
                    },
                    child: CircleAvatar(radius: 14, backgroundColor: Color(e.value)),
                  ),
                ),
            ]),
          ],
        ]),
      ),
    );
  }

  Future<void> _confirmPair(Peer p) async {
    final code = await pairCode(hub.keys.pub, p.pub);
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: Text('Pair ${p.look.name}?'),
        content: Text('Check that ${p.look.name} shows this code:\n\n${code.substring(0, 3)} ${code.substring(3)}',
            style: const TextStyle(fontSize: 16)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Pair')),
        ],
      ),
    );
    if (ok == true) hub.pair(p);
  }

  Future<void> _askPair(PairRequest r) async {
    _asking = true;
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: Text('${r.peer.look.name} wants to pair'),
        content: Text('Accept only if it shows the same code:\n\n${r.code.substring(0, 3)} ${r.code.substring(3)}', style: const TextStyle(fontSize: 16)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Decline')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Accept')),
        ],
      ),
    );
    if (!r.answer.isCompleted) r.answer.complete(ok == true);
    _asking = false;
  }

  void _settings() {
    final ctl = TextEditingController(text: hub.relayUrl);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.panel,
        title: const Text('Relay server'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Lets your devices reach each other on different networks. Leave empty for Wi-Fi only.', style: TextStyle(color: C.dim)),
          TextField(controller: ctl, decoration: const InputDecoration(hintText: 'wss://your-relay.example.com')),
          const SizedBox(height: 10),
          StatefulBuilder(
            builder: (_, set) => Column(children: [
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Lock this PC when my phone leaves'),
                  value: hub.autoLock,
                  onChanged: (v) => set(() => hub.setOption('autolock', v))),
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Battery, CPU and memory alerts'),
                  value: hub.alerts,
                  onChanged: (v) => set(() => hub.setOption('alerts', v))),
              if (Platform.isWindows)
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Sync clipboard automatically'),
                    value: hub.option('autosync'),
                    onChanged: (v) => set(() => hub.setOption('autosync', v))),
              if (Platform.isAndroid)
                ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Island pill around the camera'),
                    subtitle: const Text('Allow "display over other apps"', style: TextStyle(color: C.dim)),
                    trailing: const Icon(Icons.open_in_new, size: 18),
                    onTap: Island.askOverlay),
              if (Platform.isWindows) ...[
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Keep this PC awake'),
                    value: hub.option('stayawake'),
                    onChanged: (v) => set(() => hub.setOption('stayawake', v))),
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Start HALO with Windows'),
                    value: hub.option('autostart'),
                    onChanged: (v) => set(() => hub.setOption('autostart', v))),
              ],
            ]),
          ),
          Row(children: [
            TextButton(
                onPressed: () async {
                  final r = await hub.backup();
                  if (r != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Backup saved: $r')));
                },
                child: const Text('Back up')),
            TextButton(
                onPressed: () async {
                  final r = await hub.restore();
                  if (r != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$r. Restart HALO to apply.')));
                },
                child: const Text('Restore')),
          ]),
          Text('Relay data used: ${(hub.relayBytes / 1048576).toStringAsFixed(1)} MB', style: label),
          SelectableText('Device ID: ${hub.ready ? hub.keys.id : '…'}', style: label),
        ]),
        actions: [
          FilledButton(
              onPressed: () {
                hub.setRelay(ctl.text);
                Navigator.pop(ctx);
              },
              child: const Text('Save')),
        ],
      ),
    );
  }
}
