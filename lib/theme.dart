import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

/// HALO palette — dark, calm, one accent.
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
      'notif' || 'sms' || 'call' => C.pink,
      'file' => C.green,
      'security' => C.pink,
      _ => C.cyan,
    };

// ---- Apple-like type scale (SF feel: tight tracking on big text) ----
const tLarge = TextStyle(fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.8, color: C.text, height: 1.1);
const tTitle = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: C.text);
const tHead = TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: C.text, letterSpacing: -0.2);
const tBody = TextStyle(fontSize: 16, color: C.text, letterSpacing: -0.1);
const tCall = TextStyle(fontSize: 15, color: C.dim);
const tFoot = TextStyle(fontSize: 13, color: C.dim);
const tCap = TextStyle(fontSize: 11, color: C.faint);
const label = TextStyle(color: C.dim, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 1.2);

const rMed = BorderRadius.all(Radius.circular(12));
const rBig = BorderRadius.all(Radius.circular(16));
const hair = BorderSide(color: C.border, width: 0.7);

/// Frosted glass surface — the signature Apple material.
class Glass extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius radius;
  final Color tint;
  const Glass({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.radius = rBig, this.tint = C.panel});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.82),
              borderRadius: radius,
              border: Border.all(color: Colors.white.withValues(alpha: 0.06), width: 0.7),
            ),
            child: child,
          ),
        ),
      );
}

/// Grouped inset card, iOS Settings style.
class Group extends StatelessWidget {
  final List<Widget> children;
  final Widget? header;
  final Widget? footer;
  const Group({super.key, required this.children, this.header, this.footer});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (header != null) Padding(padding: const EdgeInsets.only(left: 16, bottom: 7), child: header!),
        Container(
          decoration: BoxDecoration(color: C.panel.withValues(alpha: 0.92), borderRadius: rBig, border: Border.all(color: Colors.white.withValues(alpha: 0.05), width: 0.7)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [for (var i = 0; i < children.length; i++) ...[if (i > 0) const Divider(height: 0.7, thickness: 0.7, color: C.border, indent: 16), children[i]]]),
        ),
        if (footer != null) Padding(padding: const EdgeInsets.only(left: 16, top: 7, right: 8), child: footer!),
      ]);
}

/// One row of an iOS-style grouped list.
class TileRow extends StatelessWidget {
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? titleColor;
  const TileRow({super.key, this.icon, this.iconColor, required this.title, this.value, this.trailing, this.onTap, this.titleColor});

  @override
  Widget build(BuildContext context) {
    final row = Row(children: [
      if (icon != null) ...[
        Container(
          width: 29,
          height: 29,
          decoration: BoxDecoration(color: (iconColor ?? C.cyan).withValues(alpha: 0.16), borderRadius: BorderRadius.circular(7)),
          child: Icon(icon, size: 16, color: iconColor ?? C.cyan),
        ),
        const SizedBox(width: 12),
      ],
      Expanded(child: Text(title, style: tBody.copyWith(color: titleColor ?? C.text))),
      if (value != null) ...[const SizedBox(width: 8), Flexible(child: Text(value!, style: tBody.copyWith(color: C.faint), overflow: TextOverflow.ellipsis))],
      ?trailing,
      if (onTap != null && trailing == null) const Icon(CupertinoIcons.chevron_forward, size: 15, color: C.faint),
    ]);
    return InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12), child: row));
  }
}

/// Grabber handle for bottom sheets.
class Grabber extends StatelessWidget {
  const Grabber({super.key});
  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 38,
          height: 5,
          margin: const EdgeInsets.only(top: 8, bottom: 6),
          decoration: BoxDecoration(color: C.faint.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(3)),
        ),
      );
}

/// Big filled pill button (primary action).
class Pill extends StatelessWidget {
  final String text;
  final Color color;
  final VoidCallback? onTap;
  final bool filled;
  const Pill(this.text, {super.key, this.color = C.cyan, this.onTap, this.filled = true});

  @override
  Widget build(BuildContext context) => Material(
        color: filled ? color.withValues(alpha: 0.16) : Colors.transparent,
        borderRadius: rMed,
        child: InkWell(
          onTap: onTap,
          borderRadius: rMed,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(borderRadius: rMed, border: Border.all(color: color.withValues(alpha: filled ? 0.35 : 0.4), width: 0.8)),
            child: Text(text, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: color, letterSpacing: -0.1)),
          ),
        ),
      );
}

/// Small status dot with glow.
class Dot extends StatelessWidget {
  final Color color;
  final double size;
  const Dot(this.color, {super.key, this.size = 8});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size),
          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 7, spreadRadius: 0.5)],
        ),
      );
}

/// iOS-style nav bar: translucent, hairline bottom border.
PreferredSizeWidget appBar(String title, {List<Widget> actions = const []}) => AppBar(
      backgroundColor: C.bg.withValues(alpha: 0.85),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      title: Text(title, style: tHead),
      actions: actions,
      bottom: const PreferredSize(preferredSize: Size.fromHeight(0.7), child: Divider(height: 0.7, thickness: 0.7, color: C.border)),
    );

ThemeData haloTheme() => ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      scaffoldBackgroundColor: C.bg,
      fontFamily: 'Segoe UI',
      splashFactory: InkSparkle.splashFactory,
      colorScheme: const ColorScheme.dark(primary: C.cyan, surface: C.panel, secondary: C.indigo, error: C.red),
      dialogTheme: const DialogThemeData(backgroundColor: C.panel, shape: RoundedRectangleBorder(borderRadius: rBig)),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: C.raised.withValues(alpha: 0.97),
        contentTextStyle: tBody.copyWith(fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: rMed),
        elevation: 8,
      ),
      dividerTheme: const DividerThemeData(color: C.border, thickness: 0.7, space: 0.7),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: C.raised.withValues(alpha: 0.7),
        hintStyle: tBody.copyWith(color: C.faint, fontSize: 15),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(borderRadius: rMed, borderSide: const BorderSide(color: C.border, width: 0.7)),
        enabledBorder: OutlineInputBorder(borderRadius: rMed, borderSide: const BorderSide(color: C.border, width: 0.7)),
        focusedBorder: OutlineInputBorder(borderRadius: rMed, borderSide: BorderSide(color: C.cyan.withValues(alpha: 0.6), width: 1)),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: C.cyan, textStyle: const TextStyle(fontWeight: FontWeight.w600))),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(backgroundColor: C.cyan.withValues(alpha: 0.16), foregroundColor: C.cyan, textStyle: const TextStyle(fontWeight: FontWeight.w600), shape: const RoundedRectangleBorder(borderRadius: rMed), padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(foregroundColor: C.text, side: const BorderSide(color: C.border), shape: const RoundedRectangleBorder(borderRadius: rMed), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12)),
      ),
      switchTheme: SwitchThemeData(trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.green.withValues(alpha: 0.85) : C.faint.withValues(alpha: 0.35)), thumbColor: const WidgetStatePropertyAll(Colors.white)),
      chipTheme: const ChipThemeData(backgroundColor: C.raised, side: BorderSide(color: C.border, width: 0.7), shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(9))), labelStyle: TextStyle(fontSize: 12, color: C.text)),
      listTileTheme: const ListTileThemeData(iconColor: C.dim, titleTextStyle: tBody, subtitleTextStyle: tFoot),
      appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, surfaceTintColor: Colors.transparent, elevation: 0, centerTitle: true, titleTextStyle: tHead),
    );

/// Cupertino alert with HALO styling.
Future<bool?> appleConfirm(BuildContext context, String title, String message, {String confirm = 'Continue', String cancel = 'Cancel', bool destructive = false}) =>
    showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        content: Padding(padding: const EdgeInsets.only(top: 6), child: Text(message, style: const TextStyle(fontSize: 13, color: C.dim))),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel)),
          CupertinoDialogAction(
            isDestructiveAction: destructive,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirm, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
