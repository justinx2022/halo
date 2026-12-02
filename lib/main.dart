import 'package:flutter/material.dart';
import 'core/hub.dart';
import 'theme.dart';
import 'ui/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final hub = Hub();
  runApp(MaterialApp(title: 'HALO', debugShowCheckedModeBanner: false, theme: haloTheme(), home: Home(hub: hub)));
  await hub.start();
}
