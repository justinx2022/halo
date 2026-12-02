import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';
import 'win_native.dart';

class Identity {
  final String brand, model, family, cls, os, name;
  const Identity({this.brand = '', this.model = '', this.family = '', this.cls = 'desktop', this.os = '', this.name = 'This device'});
  Map<String, dynamic> toJson() => {'brand': brand, 'model': model, 'family': family, 'cls': cls, 'os': os, 'name': name};
  factory Identity.fromJson(Map m) => Identity(
      brand: m['brand'] ?? '', model: m['model'] ?? '', family: m['family'] ?? '',
      cls: m['cls'] ?? 'unknown', os: m['os'] ?? '', name: m['name'] ?? 'Device');
}

Future<Identity> detectIdentity() async {
  final info = DeviceInfoPlugin();
  if (Platform.isWindows) {
    final w = await info.windowsInfo;
    final family = biosValue('SystemFamily');
    return Identity(
      brand: biosValue('SystemManufacturer'),
      model: biosValue('SystemProductName'),
      family: family,
      cls: hasBattery() ? 'laptop' : 'desktop',
      os: w.productName,
      name: family.isNotEmpty ? family : w.computerName,
    );
  }
  if (Platform.isAndroid) {
    final a = await info.androidInfo;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final shortest = view.physicalSize.shortestSide / view.devicePixelRatio;
    final cls = a.systemFeatures.contains('android.software.leanback')
        ? 'tv'
        : a.systemFeatures.contains('android.hardware.type.watch')
            ? 'watch'
            : shortest >= 600
                ? 'tablet'
                : 'phone';
    return Identity(brand: a.manufacturer, model: a.model, family: a.product, cls: cls, os: 'Android ${a.version.release}', name: a.model);
  }
  return Identity(os: Platform.operatingSystem, name: Platform.localHostname);
}
