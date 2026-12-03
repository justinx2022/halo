import 'package:flutter/material.dart';
import 'core/hub.dart';
import 'theme.dart';
import 'ui/home.dart';
import 'ui/tray.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Tray.init();
  final hub = Hub();
  runApp(MaterialApp(title: 'HALO', debugShowCheckedModeBanner: false, theme: haloTheme(), home: Home(hub: hub)));
  await hub.start();
}
