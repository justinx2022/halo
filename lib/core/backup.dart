// Backup & restore of HALO settings, and activity export.
// The device's private key (seed) is never exported — identities stay on their device.
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Backup {
  static Map<String, dynamic> export(SharedPreferences p) => {
        'halo': 1,
        'trusted': p.getString('trusted') ?? '{}',
        'scenes': p.getString('scenes') ?? '[]',
        'relay': p.getString('relay') ?? '',
        'relaypin': p.getString('relaypin') ?? '',
        'mycolour': p.getInt('mycolour'),
        'autolock': p.getBool('autolock'),
        'alerts': p.getBool('alerts'),
        'autosync': p.getBool('autosync'),
        'mirror': p.getBool('mirror'),
        'stayawake': p.getBool('stayawake'),
        'autostart': p.getBool('autostart'),
      };

  /// Saves settings to a .halo.json file. Returns the chosen path, or null if cancelled.
  static Future<String?> save(SharedPreferences p) async {
    final bytes = utf8.encode(jsonEncode(export(p)));
    final uri = await FilePicker.saveFile(fileName: 'halo-backup.halo.json', bytes: bytes, dialogTitle: 'Save HALO backup');
    return uri?.toFilePath();
  }

  /// Applies a backup file. Returns a summary line, or null if cancelled/invalid.
  static Future<String?> restore(SharedPreferences p, Future<void> Function() reload) async {
    final f = await FilePicker.pickFile(dialogTitle: 'Choose a HALO backup', type: FileType.custom, allowedExtensions: ['json', 'halo']);
    if (f == null) return null;
    try {
      final m = jsonDecode(utf8.decode(await File(f.path!).readAsBytes())) as Map;
      if (m['halo'] != 1) return 'Not a HALO backup file';
      if (m['trusted'] != null) await p.setString('trusted', '${m['trusted']}');
      if (m['scenes'] != null) await p.setString('scenes', '${m['scenes']}');
      if (m['relay'] != null) await p.setString('relay', '${m['relay']}');
      if (m['relaypin'] != null) await p.setString('relaypin', '${m['relaypin']}');
      if (m['mycolour'] != null) await p.setInt('mycolour', m['mycolour'] as int);
      for (final k in ['autolock', 'alerts', 'autosync', 'mirror', 'stayawake', 'autostart']) {
        if (m[k] != null) await p.setBool(k, m[k] == true);
      }
      await reload();
      return 'Backup restored';
    } catch (e) {
      return 'Could not read that file';
    }
  }
}
