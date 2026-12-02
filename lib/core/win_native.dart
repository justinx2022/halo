// Windows-only native calls (no child processes, so no console flashes).
import 'dart:ffi';
import 'package:ffi/ffi.dart';

final _k32 = DynamicLibrary.open('kernel32.dll');
final _u32 = DynamicLibrary.open('user32.dll');
final _adv = DynamicLibrary.open('advapi32.dll');
final _pow = DynamicLibrary.open('powrprof.dll');

final class _Mem extends Struct {
  @Uint32() external int len;
  @Uint32() external int load;
  @Uint64() external int a, b, c, d, e, f, g;
}

final class _Power extends Struct {
  @Uint8() external int ac, flag, percent, saver;
  @Uint32() external int life, full;
}

final _gms = _k32.lookupFunction<Int32 Function(Pointer<_Mem>), int Function(Pointer<_Mem>)>('GlobalMemoryStatusEx');
final _gst = _k32.lookupFunction<Int32 Function(Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>),
    int Function(Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)>('GetSystemTimes');
final _gps = _k32.lookupFunction<Int32 Function(Pointer<_Power>), int Function(Pointer<_Power>)>('GetSystemPowerStatus');
final _lock = _u32.lookupFunction<Int32 Function(), int Function()>('LockWorkStation');
final _kbd = _u32.lookupFunction<Void Function(Uint8, Uint8, Uint32, UintPtr), void Function(int, int, int, int)>('keybd_event');
final _suspend = _pow.lookupFunction<Uint8 Function(Uint8, Uint8, Uint8), int Function(int, int, int)>('SetSuspendState');
final _rgv = _adv.lookupFunction<
    Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Void>, Pointer<Uint32>),
    int Function(int, Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Void>, Pointer<Uint32>)>('RegGetValueW');

int memLoad() {
  final p = calloc<_Mem>()..ref.len = sizeOf<_Mem>();
  _gms(p);
  final r = p.ref.load;
  calloc.free(p);
  return r;
}

var _last = [0, 0];
int cpuLoad() {
  final t = calloc<Uint64>(3);
  _gst(t, t + 1, t + 2);
  final idle = t[0], total = t[1] + t[2]; // kernel time includes idle
  calloc.free(t);
  final di = idle - _last[0], dt = total - _last[1];
  _last = [idle, total];
  return dt <= 0 ? 0 : ((dt - di) * 100 ~/ dt).clamp(0, 100);
}

bool hasBattery() {
  final p = calloc<_Power>();
  _gps(p);
  final f = p.ref.flag;
  calloc.free(p);
  return f != 128 && f != 255;
}

/// Reads HKLM\HARDWARE\DESCRIPTION\System\BIOS\<value> (manufacturer, model, family).
String biosValue(String value) {
  const hklm = -0x7FFFFFFE; // (HKEY)0x80000002, sign-extended
  final sub = r'HARDWARE\DESCRIPTION\System\BIOS'.toNativeUtf16(), v = value.toNativeUtf16();
  final size = calloc<Uint32>()..value = 512;
  final buf = calloc<Uint16>(256);
  final ok = _rgv(hklm, sub, v, 0x2, nullptr, buf.cast(), size) == 0;
  final s = ok ? buf.cast<Utf16>().toDartString() : '';
  for (final p in [sub, v, size, buf]) {
    calloc.free(p);
  }
  return s.trim();
}

bool lockPc() => _lock() != 0;
bool sleepPc() => _suspend(0, 0, 0) != 0;
void key(int vk) {
  _kbd(vk, 0, 0, 0);
  _kbd(vk, 0, 2, 0);
}

// ---- remote input (trackpad / keyboard from the phone) ----
final class _Input extends Struct {
  @Uint32() external int type, pad;
  @Uint16() external int vk, scan;
  @Uint32() external int flags, time, pad2;
  @Uint64() external int extra, pad3;
}

final _mouse = _u32.lookupFunction<Void Function(Uint32, Int32, Int32, Int32, UintPtr), void Function(int, int, int, int, int)>('mouse_event');
final _send = _u32.lookupFunction<Uint32 Function(Uint32, Pointer<_Input>, Int32), int Function(int, Pointer<_Input>, int)>('SendInput');

void mouseMove(int dx, int dy) => _mouse(0x1, dx, dy, 0, 0);
void mouseClick(bool right) {
  _mouse(right ? 0x8 : 0x2, 0, 0, 0, 0);
  _mouse(right ? 0x10 : 0x4, 0, 0, 0, 0);
}
void mouseScroll(int delta) => _mouse(0x800, 0, 0, delta, 0);

/// Types any text (Unicode) as keyboard input.
void typeText(String s) {
  final units = s.codeUnits;
  final p = calloc<_Input>(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    for (final up in [0, 1]) {
      (p + i * 2 + up).ref
        ..type = 1
        ..scan = units[i]
        ..flags = 0x4 | (up == 1 ? 0x2 : 0);
    }
  }
  _send(units.length * 2, p, sizeOf<_Input>());
  calloc.free(p);
}
