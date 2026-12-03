import 'package:flutter/material.dart';
import '../core/hub.dart';
import '../theme.dart';

Future<String?> promptText(BuildContext context, String title, String hint, {String initial = ''}) {
  final ctl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: C.panel,
      title: Text(title),
      content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint), onSubmitted: (v) => Navigator.pop(ctx, v)),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Send'))],
    ),
  );
}

/// Phone as a trackpad + keyboard for a Windows device.
class TrackpadPage extends StatelessWidget {
  final Hub hub;
  final Peer peer;
  const TrackpadPage({super.key, required this.hub, required this.peer});

  @override
  Widget build(BuildContext context) {
    final ctl = TextEditingController();
    void send(Map<String, dynamic> m) => hub.send(peer, m);
    return Scaffold(
      appBar: AppBar(backgroundColor: C.bg, title: Text('Trackpad · ${peer.look.name}')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Expanded(
            child: GestureDetector(
              onPanUpdate: (d) => send({'t': 'mouse', 'dx': (d.delta.dx * 2).round(), 'dy': (d.delta.dy * 2).round()}),
              onTap: () => send({'t': 'click'}),
              onLongPress: () => send({'t': 'click', 'right': true}),
              onVerticalDragUpdate: null,
              child: Container(
                decoration: BoxDecoration(color: C.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: C.border)),
                child: const Center(child: Text('Drag to move · tap to click · hold for right-click', style: TextStyle(color: C.dim))),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => send({'t': 'scroll', 'd': 240}), child: const Text('Scroll ▲'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton(onPressed: () => send({'t': 'scroll', 'd': -240}), child: const Text('Scroll ▼'))),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: ctl,
            decoration: const InputDecoration(hintText: 'Type on the laptop…', suffixIcon: Icon(Icons.keyboard_return)),
            onSubmitted: (v) {
              send({'t': 'type', 'text': '$v\n'});
              ctl.clear();
            },
          ),
        ]),
      ),
    );
  }
}

/// Browse a remote device's files and download them.
class BrowserPage extends StatefulWidget {
  final Hub hub;
  final Peer peer;
  const BrowserPage({super.key, required this.hub, required this.peer});
  @override
  State<BrowserPage> createState() => _BrowserPageState();
}

class _BrowserPageState extends State<BrowserPage> {
  @override
  void initState() {
    super.initState();
    widget.hub.listing = null;
    widget.hub.addListener(_r);
    _go('');
  }

  @override
  void dispose() {
    widget.hub.removeListener(_r);
    super.dispose();
  }

  void _r() => mounted ? setState(() {}) : null;
  void _go(String path) => widget.hub.send(widget.peer, {'t': 'ls', 'path': path});

  @override
  Widget build(BuildContext context) {
    final l = widget.hub.listing;
    final entries = List<Map>.from(l?['entries'] ?? const []);
    final path = '${l?['path'] ?? ''}', root = '${l?['root'] ?? ''}', sep = '${l?['sep'] ?? '\\'}';
    return Scaffold(
      appBar: AppBar(backgroundColor: C.bg, title: Text(widget.peer.look.name)),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              ListTile(dense: true, title: Text(path, style: label)),
              if (path.toLowerCase() != root.toLowerCase())
                ListTile(leading: const Icon(Icons.arrow_upward), title: const Text('..'), onTap: () => _go(path.substring(0, path.lastIndexOf(sep)))),
              for (final e in entries)
                ListTile(
                  leading: Icon(e['dir'] == true ? Icons.folder : Icons.insert_drive_file, color: e['dir'] == true ? C.amber : C.dim),
                  title: Text('${e['name']}'),
                  subtitle: e['dir'] == true ? null : Text('${((e['size'] as int) / 1024).round()} KB', style: const TextStyle(color: C.faint)),
                  trailing: e['dir'] == true ? null : const Icon(Icons.download, color: C.green),
                  onTap: () {
                    if (e['dir'] == true) {
                      _go('${e['path']}');
                    } else {
                      widget.hub.send(widget.peer, {'t': 'get', 'path': e['path']});
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Downloading ${e['name']}…')));
                    }
                  },
                ),
            ]),
    );
  }
}

class ActivityPage extends StatelessWidget {
  final Hub hub;
  const ActivityPage({super.key, required this.hub});
  static const _c = {'alert': C.red, 'cmd': C.amber, 'file': C.green, 'clip': C.violet, 'security': C.pink, 'routine': C.indigo};

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(backgroundColor: C.bg, title: const Text('Activity'), actions: [
          IconButton(
              tooltip: 'Export CSV',
              icon: const Icon(Icons.download),
              onPressed: () async {
                final path = await hub.exportActivity();
                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved $path')));
              }),
        ]),
        body: ListView(children: [
          for (final a in hub.activity)
            ListTile(
              dense: true,
              leading: Icon(Icons.circle, size: 10, color: _c[a['kind']] ?? C.cyan),
              title: Text('${a['dev']} · ${a['text']}'),
              subtitle: Text(DateTime.fromMillisecondsSinceEpoch(a['ts'] as int).toString().substring(0, 19), style: const TextStyle(color: C.faint)),
            ),
        ]),
      );
}

/// Tiny line chart for battery / CPU history.
class Spark extends StatelessWidget {
  final List<num> values;
  final Color colour;
  final String title;
  const Spark(this.title, this.values, this.colour, {super.key});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$title  ${values.isEmpty ? '–' : '${values.last}%'}', style: label),
        const SizedBox(height: 4),
        SizedBox(height: 36, width: 150, child: CustomPaint(painter: _SparkPainter(values, colour))),
      ]);
}

class _SparkPainter extends CustomPainter {
  final List<num> v;
  final Color c;
  _SparkPainter(this.v, this.c);
  @override
  void paint(Canvas canvas, Size s) {
    if (v.length < 2) return;
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final x = s.width * i / (v.length - 1), y = s.height * (1 - v[i].clamp(0, 100) / 100);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(path, Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6);
  }

  @override
  bool shouldRepaint(_SparkPainter o) => true;
}
