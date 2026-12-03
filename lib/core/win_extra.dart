// Extra Windows-only native calls: clipboard, audio, screenshot, power, autostart.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';

final _k32 = DynamicLibrary.open('kernel32.dll');
final _u32 = DynamicLibrary.open('user32.dll');
final _adv = DynamicLibrary.open('advapi32.dll');
final _g32 = DynamicLibrary.open('gdi32.dll');
final _ole = DynamicLibrary.open('ole32.dll');

// ---------------------------------------------------------------- clipboard

final _openClip = _u32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('OpenClipboard');
final _closeClip = _u32.lookupFunction<Int32 Function(), int Function()>('CloseClipboard');
final _emptyClip = _u32.lookupFunction<Int32 Function(), int Function()>('EmptyClipboard');
final _getClipData = _u32.lookupFunction<IntPtr Function(Uint32), int Function(int)>('GetClipboardData');
final _setClipData = _u32.lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('SetClipboardData');
final _clipSeq = _u32.lookupFunction<Uint32 Function(), int Function()>('GetClipboardSequenceNumber');
final _gAlloc = _k32.lookupFunction<IntPtr Function(Uint32, UintPtr), int Function(int, int)>('GlobalAlloc');
final _gLock = _k32.lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('GlobalLock');
final _gUnlock = _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('GlobalUnlock');
final _gSize = _k32.lookupFunction<UintPtr Function(IntPtr), int Function(int)>('GlobalSize');
final _gFree = _k32.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GlobalFree');

const _cfUnicodeText = 13;
const _gmemMoveable = 0x0002;

/// Cheap change detection: bumps on every clipboard change.
int clipboardSeq() {
  try {
    return _clipSeq();
  } catch (_) {
    return 0;
  }
}

/// Native clipboard read — more reliable than Clipboard.getData on Windows.
String? readClipboardText() {
  try {
    if (_openClip(0) == 0) return null;
    try {
      final h = _getClipData(_cfUnicodeText);
      if (h == 0) return null;
      final p = _gLock(h);
      if (p == nullptr) return null;
      try {
        final size = _gSize(h);
        if (size < 2) return '';
        final units = p.cast<Uint16>().asTypedList(size ~/ 2);
        var len = 0;
        while (len < units.length && units[len] != 0) {
          len++;
        }
        return String.fromCharCodes(units.sublist(0, len));
      } finally {
        _gUnlock(h);
      }
    } finally {
      _closeClip();
    }
  } catch (_) {
    return null;
  }
}

/// Native clipboard write. Returns false if the clipboard is locked by another app.
bool writeClipboardText(String text) {
  if (_openClip(0) == 0) return false;
  var handle = 0;
  try {
    _emptyClip();
    final units = text.codeUnits;
    handle = _gAlloc(_gmemMoveable, units.length * 2 + 2);
    if (handle == 0) return false;
    final p = _gLock(handle);
    if (p == nullptr) {
      _gFree(handle);
      return false;
    }
    final dst = p.cast<Uint16>().asTypedList(units.length + 1);
    dst.setRange(0, units.length, units);
    dst[units.length] = 0;
    _gUnlock(handle);
    // On success the system owns the allocation; on failure we free it.
    final ok = _setClipData(_cfUnicodeText, handle) != 0;
    if (!ok) _gFree(handle);
    return ok;
  } catch (_) {
    if (handle != 0) _gFree(handle);
    return false;
  } finally {
    _closeClip();
  }
}

// ------------------------------------------------------------------- audio
// COM: MMDeviceEnumerator -> IMMDevice -> IAudioEndpointVolume.

final class _Guid extends Struct {
  @Uint32() external int d1;
  @Uint16() external int d2, d3;
  @Array(8) external Array<Uint8> b;
}

final _coInit = _ole.lookupFunction<Int32 Function(Pointer<Void>, Uint32), int Function(Pointer<Void>, int)>('CoInitializeEx');

Pointer<_Guid> _guid(String g) {
  final p = calloc<_Guid>();
  final h = g.replaceAll('-', '');
  p.ref.d1 = int.parse(h.substring(0, 8), radix: 16);
  p.ref.d2 = int.parse(h.substring(8, 12), radix: 16);
  p.ref.d3 = int.parse(h.substring(12, 16), radix: 16);
  for (var i = 0; i < 8; i++) {
    p.ref.b[i] = int.parse(h.substring(16 + i * 2, 18 + i * 2), radix: 16);
  }
  return p;
}

const _clsidEnumerator = 'BCDE0395-E52F-467C-8E3D-C4579291692E';
const _iidEnumerator = 'A95664D2-9614-4F35-A746-DE8DB63617E6';
const _iidEndpointVolume = '5CDF2C82-841E-4546-9722-0CF74078229A';

final _coCreate = _ole.lookupFunction<
    Int32 Function(Pointer<_Guid>, Pointer<Void>, Uint32, Pointer<_Guid>, Pointer<Pointer<Void>>),
    int Function(Pointer<_Guid>, Pointer<Void>, int, Pointer<_Guid>, Pointer<Pointer<Void>>)>('CoCreateInstance');

var _coReady = false;
void _ensureCom() {
  if (!_coReady) {
    _coInit(nullptr, 0);
    _coReady = true;
  }
}

/// Returns the default output endpoint, or null.
Pointer<Void>? _defaultEndpoint() {
  _ensureCom();
  final clsid = _guid(_clsidEnumerator), iid = _guid(_iidEnumerator);
  final out = calloc<Pointer<Void>>();
  final hr = _coCreate(clsid, nullptr, 1 /* in-proc */, iid, out);
  calloc.free(clsid);
  calloc.free(iid);
  if (hr != 0) {
    calloc.free(out);
    return null;
  }
  final ep = out.value;
  calloc.free(out);
  return ep == nullptr ? null : ep;
}

// COM call: vtable = *itf; function address = vtable[slot].
int _vt(Pointer<Void> itf, int slot) => itf.cast<Pointer<UintPtr>>().value[slot];

void _release(Pointer<Void> itf) {
  Pointer<NativeFunction<Uint32 Function(Pointer<Void>)>>
      .fromAddress(_vt(itf, 2))
      .asFunction<int Function(Pointer<Void>)>()(itf);
}

/// Activates IAudioEndpointVolume on the default endpoint, or null.
Pointer<Void>? _endpointVolume() {
  final dev = _defaultEndpoint();
  if (dev == null) return null;
  final iid = _guid(_iidEndpointVolume);
  final out = calloc<Pointer<Void>>();
  // IMMDevice.Activate (slot 3): (this, REFIID, DWORD, PROPVARIANT*, void**)
  final activate = Pointer<
          NativeFunction<
              Int32 Function(Pointer<Void>, Pointer<_Guid>, Uint32, Pointer<Void>,
                  Pointer<Pointer<Void>>)>>.fromAddress(_vt(dev, 3))
      .asFunction<int Function(Pointer<Void>, Pointer<_Guid>, int, Pointer<Void>, Pointer<Pointer<Void>>)>();
  final hr = activate(dev, iid, 1, nullptr, out);
  calloc.free(iid);
  _release(dev);
  if (hr != 0) {
    calloc.free(out);
    return null;
  }
  final v = out.value;
  calloc.free(out);
  return v == nullptr ? null : v;
}

/// (volume 0..1, muted) of the default output device; ok=false if unavailable.
({double vol, bool mute, bool ok}) audioState() {
  try {
    final v = _endpointVolume();
    if (v == null) return (vol: 0, mute: false, ok: false);
    try {
      final volOut = calloc<Float>(), muteOut = calloc<Int32>();
      // GetMasterVolumeLevelScalar (slot 9)
      Pointer<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Float>)>>
          .fromAddress(_vt(v, 9))
          .asFunction<int Function(Pointer<Void>, Pointer<Float>)>()(v, volOut);
      // GetMute (slot 13)
      Pointer<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Int32>)>>
          .fromAddress(_vt(v, 13))
          .asFunction<int Function(Pointer<Void>, Pointer<Int32>)>()(v, muteOut);
      final r = (vol: volOut.value, mute: muteOut.value != 0, ok: true);
      calloc.free(volOut);
      calloc.free(muteOut);
      return r;
    } finally {
      _release(v);
    }
  } catch (_) {
    return (vol: 0, mute: false, ok: false);
  }
}

bool setVolume(double scalar) {
  try {
    final v = _endpointVolume();
    if (v == null) return false;
    try {
      // SetMasterVolumeLevelScalar (slot 7): (this, float, LPCGUID)
      final hr = Pointer<
              NativeFunction<Int32 Function(Pointer<Void>, Float, Pointer<Void>)>>
          .fromAddress(_vt(v, 7))
          .asFunction<int Function(Pointer<Void>, double, Pointer<Void>)>()(
          v, scalar.clamp(0.0, 1.0), nullptr);
      return hr == 0;
    } finally {
      _release(v);
    }
  } catch (_) {
    return false;
  }
}

bool setMuted(bool mute) {
  try {
    final v = _endpointVolume();
    if (v == null) return false;
    try {
      // SetMute (slot 12): (this, BOOL, LPCGUID)
      final hr = Pointer<
              NativeFunction<Int32 Function(Pointer<Void>, Int32, Pointer<Void>)>>
          .fromAddress(_vt(v, 12))
          .asFunction<int Function(Pointer<Void>, int, Pointer<Void>)>()(
          v, mute ? 1 : 0, nullptr);
      return hr == 0;
    } finally {
      _release(v);
    }
  } catch (_) {
    return false;
  }
}

// ------------------------------------------------------------------- power

final _execState = _k32.lookupFunction<UintPtr Function(UintPtr), int Function(int)>('SetThreadExecutionState');
final _exitWin = _u32.lookupFunction<Int32 Function(Uint32, Uint32), int Function(int, int)>('ExitWindowsEx');

const _esContinuous = 0x80000000;
const _esSystemRequired = 0x00000001;

/// Keeps the PC awake (screen may blank, system stays on). Call again with false to release.
bool setStayAwake(bool on) {
  try {
    final r = _execState(_esContinuous | (on ? _esSystemRequired : 0));
    return r != 0;
  } catch (_) {
    return false;
  }
}

bool shutdownPc() {
  try {
    return _exitWin(0x0001 | 0x0004 /* shutdown | force-if-hung */, 0) != 0;
  } catch (_) {
    return false;
  }
}

bool rebootPc() {
  try {
    return _exitWin(0x0002 | 0x0004 /* reboot | force-if-hung */, 0) != 0;
  } catch (_) {
    return false;
  }
}

// --------------------------------------------------------------- autostart

final _regOpen = _adv.lookupFunction<
    Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>),
    int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>)>('RegOpenKeyExW');
final _regSet = _adv.lookupFunction<
    Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<Utf16>, Uint32),
    int Function(int, Pointer<Utf16>, int, int, Pointer<Utf16>, int)>('RegSetValueExW');
final _regDel = _adv.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>), int Function(int, Pointer<Utf16>)>('RegDeleteValueW');
final _regClose = _adv.lookupFunction<Int32 Function(IntPtr), int Function(int)>('RegCloseKey');

const _hkcu = -0x7FFFFFFD; // (HKEY)0x80000001, sign-extended
const _regSz = 1;
const _keyReadWrite = 0x0001 | 0x0002;

/// Toggles launching HALO at Windows sign-in.
bool setAutostart(bool on) {
  final path = r'Software\Microsoft\Windows\CurrentVersion\Run'.toNativeUtf16();
  final name = 'HALO'.toNativeUtf16();
  final key = calloc<IntPtr>();
  var ok = false;
  if (_regOpen(_hkcu, path, 0, _keyReadWrite, key) == 0) {
    if (on) {
      final quoted = '"${Platform.resolvedExecutable}"';
      final exe = quoted.toNativeUtf16();
      final len = (quoted.length + 1) * 2; // UTF-16 units incl. NUL
      ok = _regSet(key.value, name, 0, _regSz, exe, len) == 0;
      calloc.free(exe);
    } else {
      ok = _regDel(key.value, name) == 0;
    }
    _regClose(key.value);
  }
  calloc.free(path);
  calloc.free(name);
  calloc.free(key);
  return ok;
}

// --------------------------------------------------------------- screenshot

final class _BmiHeader extends Struct {
  @Uint32() external int size;
  @Int32() external int width, height;
  @Uint16() external int planes, bitCount;
  @Uint32() external int compression, sizeImage;
  @Int32() external int xPpm, yPpm;
  @Uint32() external int clrUsed, clrImportant;
}

final _getWindowDC = _u32.lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('GetWindowDC');
final _releaseDC = _u32.lookupFunction<Int32 Function(IntPtr, Pointer<Void>), int Function(int, Pointer<Void>)>('ReleaseDC');
final _createCompatDC = _g32.lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('CreateCompatibleDC');
final _createCompatBmp = _g32.lookupFunction<Pointer<Void> Function(Pointer<Void>, Int32, Int32), Pointer<Void> Function(Pointer<Void>, int, int)>('CreateCompatibleBitmap');
final _selectObject = _g32.lookupFunction<Pointer<Void> Function(Pointer<Void>, Pointer<Void>), Pointer<Void> Function(Pointer<Void>, Pointer<Void>)>('SelectObject');
final _deleteObject = _g32.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('DeleteObject');
final _deleteDC = _g32.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('DeleteDC');
final _bitBlt = _g32.lookupFunction<
    Int32 Function(Pointer<Void>, Int32, Int32, Int32, Int32, Pointer<Void>, Int32, Int32, Uint32),
    int Function(Pointer<Void>, int, int, int, int, Pointer<Void>, int, int, int)>('BitBlt');
final _getDIBits = _g32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<Void>, Uint32, Uint32, Pointer<Void>, Pointer<_BmiHeader>, Uint32),
    int Function(Pointer<Void>, Pointer<Void>, int, int, Pointer<Void>, Pointer<_BmiHeader>, int)>('GetDIBits');
final _sysMetrics = _u32.lookupFunction<Int32 Function(Int32), int Function(int)>('GetSystemMetrics');

/// Captures every monitor as BGRA pixels. Returns (pixels, width, height) or null.
({Uint8List px, int w, int h})? captureScreenBgra() {
  final screen = _getWindowDC(0);
  if (screen == nullptr) return null;
  try {
    // Virtual screen covers all monitors.
    final x = _sysMetrics(76), y = _sysMetrics(77);
    final w = _sysMetrics(78), h = _sysMetrics(79);
    if (w <= 0 || h <= 0 || w * h > 64 * 1024 * 1024) return null;
    final mem = _createCompatDC(screen);
    if (mem == nullptr) return null;
    try {
      final bmp = _createCompatBmp(screen, w, h);
      if (bmp == nullptr) return null;
      try {
        _selectObject(mem, bmp);
        if (_bitBlt(mem, 0, 0, w, h, screen, x, y, 0x00CC0020 /* SRCCOPY */) == 0) return null;
        final bmi = calloc<_BmiHeader>();
        bmi.ref
          ..size = 40
          ..width = w
          ..height = -h // top-down
          ..planes = 1
          ..bitCount = 32
          ..compression = 0;
        final buf = calloc<Uint8>(w * h * 4);
        final ok = _getDIBits(mem, bmp, 0, h, buf.cast(), bmi, 0) != 0;
        calloc.free(bmi);
        if (!ok) {
          calloc.free(buf);
          return null;
        }
        return (px: buf.asTypedList(w * h * 4), w: w, h: h);
      } finally {
        _deleteObject(bmp);
      }
    } finally {
      _deleteDC(mem);
    }
  } finally {
    _releaseDC(0, screen);
  }
}

var _crcTable = <int>[];
int _crc32(List<int> d) {
  if (_crcTable.isEmpty) {
    _crcTable = List<int>.generate(256, (i) {
      var c = i;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      return c;
    });
  }
  var c = 0xFFFFFFFF;
  for (final b in d) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List _chunk(String type, List<int> data) {
  final out = BytesBuilder();
  final t = ascii.encode(type);
  final len = ByteData(4)..setUint32(0, data.length);
  out.add(len.buffer.asUint8List());
  out.add(t);
  out.add(data);
  final crc = ByteData(4)..setUint32(0, _crc32([...t, ...data]));
  out.add(crc.buffer.asUint8List());
  return out.toBytes();
}

/// Encodes raw RGBA pixels as a PNG (color type 6, 8-bit).
Uint8List encodePng(Uint8List rgba, int w, int h) {
  final raw = BytesBuilder();
  for (var y = 0; y < h; y++) {
    raw.add([0]); // filter: none
    raw.add(Uint8List.sublistView(rgba, y * w * 4, (y + 1) * w * 4));
  }
  final ihdr = ByteData(13)
    ..setUint32(0, w)
    ..setUint32(4, h)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6) // RGBA
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final out = BytesBuilder()
    ..add([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    ..add(_chunk('IHDR', ihdr.buffer.asUint8List()))
    ..add(_chunk('IDAT', ZLibEncoder().convert(raw.toBytes())))
    ..add(_chunk('IEND', const []));
  return out.toBytes();
}

/// Full-screen capture as PNG bytes, or null.
Uint8List? captureScreenPng() {
  final shot = captureScreenBgra();
  if (shot == null) return null;
  final px = shot.px;
  for (var i = 0; i < px.length; i += 4) {
    final b = px[i], r = px[i + 2];
    px[i] = r;
    px[i + 2] = b;
    px[i + 3] = 0xFF;
  }
  return encodePng(px, shot.w, shot.h);
}
