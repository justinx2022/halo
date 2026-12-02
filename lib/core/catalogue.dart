import 'identity.dart';

/// How a device looks; the avatar painter draws from this.
class Look {
  final String name, cls, screen;
  final int body;
  final double corner;
  final Set<String> details;
  final Map<String, int> colours;
  const Look({required this.name, required this.cls, this.body = 0xFF1C1D20, this.corner = 6, this.screen = 'plain', this.details = const {}, this.colours = const {}});
  Look named(String n) => Look(name: n, cls: cls, body: body, corner: corner, screen: screen, details: details, colours: colours);
}

class _Entry {
  final List<String> match; // normalised; trailing * = prefix
  final Look look;
  const _Entry(this.match, this.look);
}

const _catalogue = [
  _Entry(['20q0*', '20q1*', 'thinkpadx390*'],
      Look(name: 'ThinkPad X390', cls: 'laptop', body: 0xFF1C1D20, corner: 3, details: {'thinkpad', 'reddot', 'trackpoint'})),
  _Entry(['cph2603', 'f25pro*'],
      Look(name: 'OPPO F25 Pro 5G', cls: 'phone', body: 0xFF2C4A7A, corner: 16, screen: 'punch',
          colours: {'Ocean Blue': 0xFF2C4A7A, 'Lava Red': 0xFF8E2A2A, 'Coral Purple': 0xFF7A5C8E})),
];

const _brandLooks = {
  'lenovo:laptop': Look(name: 'Lenovo laptop', cls: 'laptop', corner: 3, details: {'reddot'}),
  'apple:laptop': Look(name: 'MacBook', cls: 'laptop', body: 0xFF9EA3A8, corner: 8),
  'samsung:phone': Look(name: 'Galaxy phone', cls: 'phone', corner: 14, screen: 'punch'),
  'oppo:phone': Look(name: 'OPPO phone', cls: 'phone', corner: 16, screen: 'punch'),
};

const _generic = {
  'laptop': Look(name: 'Laptop', cls: 'laptop'),
  'desktop': Look(name: 'Desktop', cls: 'desktop'),
  'phone': Look(name: 'Phone', cls: 'phone', corner: 14, screen: 'punch'),
  'tablet': Look(name: 'Tablet', cls: 'tablet', corner: 12),
  'tv': Look(name: 'TV', cls: 'tv', corner: 2),
  'earbuds': Look(name: 'Earbuds', cls: 'earbuds', body: 0xFFE8E8E8),
  'watch': Look(name: 'Watch', cls: 'watch', corner: 20),
};

String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
bool _hit(String p, String v) => v.isNotEmpty && (p.endsWith('*') ? v.startsWith(p.substring(0, p.length - 1)) : v == p);

/// Exact model → family → brand + class → class only.
Look resolveLook(Identity id) {
  final keys = [norm(id.model), norm(id.family), norm(id.name)];
  for (final e in _catalogue) {
    if (e.match.any((p) => keys.any((k) => _hit(p, k)))) return e.look;
  }
  final name = id.family.isNotEmpty ? id.family : id.name;
  final brand = _brandLooks['${norm(id.brand)}:${id.cls}'];
  if (brand != null) return brand.named(name);
  return (_generic[id.cls] ?? _generic['desktop']!).named(name);
}
