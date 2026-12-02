import 'dart:convert';
import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _x = X25519();

/// This device's long-term X25519 identity. The private seed never leaves the device.
class Keys {
  late SimpleKeyPair kp;
  late List<int> pub;
  late String id;
  Future<void> load(SharedPreferences p) async {
    var seed = p.getString('seed');
    if (seed == null) {
      seed = base64Encode(SecretKeyData.random(length: 32).bytes);
      await p.setString('seed', seed);
    }
    kp = await _x.newKeyPairFromSeed(base64Decode(seed));
    pub = (await kp.extractPublicKey()).bytes;
    id = await fingerprint(pub);
  }
}

Future<String> fingerprint(List<int> pub) async => base64Url.encode((await Sha256().hash(pub)).bytes).substring(0, 16);

List<List<int>> _sorted(List<int> a, List<int> b) => base64Encode(a).compareTo(base64Encode(b)) < 0 ? [a, b] : [b, a];

/// 6-digit code both screens must show before pairing (stops man-in-the-middle).
Future<String> pairCode(List<int> a, List<int> b) async {
  final s = _sorted(a, b);
  final h = (await Sha256().hash([...s[0], ...s[1]])).bytes;
  return (((h[0] << 16) | (h[1] << 8) | h[2]) % 1000000).toString().padLeft(6, '0');
}

/// Session encryption: key = HKDF(DH(eph,eph) || DH(static,static)).
/// Only holders of the paired static keys can derive it; ephemeral keys give forward secrecy.
class Seal {
  static final _aead = Chacha20.poly1305Aead();
  final SecretKey _key;
  int _tx = 0, _rx = -1;
  Seal(this._key);

  static Future<Seal> derive(SimpleKeyPair myStatic, List<int> peerStatic, SimpleKeyPair myEph, List<int> myEphPub, List<int> peerEph) async {
    Future<List<int>> dh(SimpleKeyPair k, List<int> p) async =>
        (await _x.sharedSecretKey(keyPair: k, remotePublicKey: SimplePublicKey(p, type: KeyPairType.x25519))).extractBytes();
    final ikm = [...await dh(myEph, peerEph), ...await dh(myStatic, peerStatic)];
    final salt = _sorted(myEphPub, peerEph);
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32)
        .deriveKey(secretKey: SecretKey(ikm), nonce: [...salt[0], ...salt[1]], info: utf8.encode('halo-v1'));
    return Seal(key);
  }

  Future<String> seal(Map<String, dynamic> m) async {
    final plain = utf8.encode(jsonEncode({...m, 'seq': _tx++}));
    final box = await _aead.encrypt(plain, secretKey: _key, nonce: _aead.newNonce());
    return base64Encode(box.concatenation());
  }

  /// Returns null for tampered, foreign or replayed messages.
  Future<Map?> open(String s) async {
    try {
      final box = SecretBox.fromConcatenation(base64Decode(s), nonceLength: 12, macLength: 16);
      final m = jsonDecode(utf8.decode(await _aead.decrypt(box, secretKey: _key))) as Map;
      final q = m['seq'] as int;
      if (q <= _rx) return null;
      _rx = q;
      return m;
    } catch (_) {
      return null;
    }
  }
}
