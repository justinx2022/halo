import 'package:flutter/material.dart';

class C {
  static const bg = Color(0xFF0B0D10), panel = Color(0xFF13161B), raised = Color(0xFF1A1E24);
  static const border = Color(0xFF262B33), text = Color(0xFFE7E9EC), dim = Color(0xFF8A929E), faint = Color(0xFF5A626E);
  static const cyan = Color(0xFF4FD1FF), indigo = Color(0xFF7A8CFF), green = Color(0xFF5EE6A1), amber = Color(0xFFFFB547);
  static const violet = Color(0xFFB18CFF), pink = Color(0xFFFF8AD1), red = Color(0xFFFF5D6C), bt = Color(0xFF5AB0FF);
}

Color typeColour(String t) => switch (t) {
      'cmd' || 'res' => C.amber,
      'clip' => C.violet,
      'ping' || 'pong' => C.faint,
      'notif' => C.pink,
      'file' => C.green,
      _ => C.cyan,
    };

ThemeData haloTheme() => ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: C.bg,
      fontFamily: 'Segoe UI',
      colorScheme: const ColorScheme.dark(primary: C.cyan, surface: C.panel),
    );

const label = TextStyle(color: C.dim, fontSize: 10, letterSpacing: 2);
