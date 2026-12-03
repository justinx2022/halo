// Uses the stable 0.5.x-compatible tray/window API on purpose.
// ignore_for_file: deprecated_member_use
import 'dart:io';
import 'package:tray_manager/legacy.dart';
import 'package:window_manager/legacy.dart';

/// Windows: closing the window hides HALO to the tray so the PC stays reachable.
class Tray with TrayListener, WindowListener {
  static Future<void> init() async {
    if (!Platform.isWindows) return;
    await windowManager.ensureInitialized();
    await windowManager.setPreventClose(true);
    final t = Tray();
    windowManager.addListener(t);
    trayManager.addListener(t);
    await trayManager.setIcon('assets/tray.ico');
    await trayManager.setToolTip('HALO');
    await trayManager.setContextMenu(Menu(items: [
      MenuItem(key: 'show', label: 'Open HALO'),
      MenuItem.separator(),
      MenuItem(key: 'quit', label: 'Quit HALO'),
    ]));
  }

  static Future<void> _show() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onWindowClose() => windowManager.hide();

  @override
  void onTrayIconMouseDown() => _show();

  @override
  void onTrayIconRightMouseDown() => trayManager.popUpContextMenu();

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    if (menuItem.key == 'show') return _show();
    await trayManager.destroy();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }
}
