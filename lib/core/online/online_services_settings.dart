import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// User-editable endpoints let the app move away from volunteer-run services
/// without requiring an application update.
class OnlineServicesSettings {
  const OnlineServicesSettings({
    this.tileUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    this.tileAttribution = '© OpenStreetMap contributors · ODbL',
    this.geocoderBaseUrl = 'https://nominatim.openstreetmap.org/',
    this.routingBaseUrl = 'https://valhalla1.openstreetmap.de/',
  });

  static const defaults = OnlineServicesSettings();
  static const _fileName = 'online-services.json';

  final String tileUrlTemplate;
  final String tileAttribution;
  final String geocoderBaseUrl;
  final String routingBaseUrl;

  factory OnlineServicesSettings.fromJson(Map<String, dynamic> json) {
    return OnlineServicesSettings(
      tileUrlTemplate:
          json['tileUrlTemplate'] as String? ?? defaults.tileUrlTemplate,
      tileAttribution:
          json['tileAttribution'] as String? ?? defaults.tileAttribution,
      geocoderBaseUrl:
          json['geocoderBaseUrl'] as String? ?? defaults.geocoderBaseUrl,
      routingBaseUrl:
          json['routingBaseUrl'] as String? ?? defaults.routingBaseUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'tileUrlTemplate': tileUrlTemplate,
    'tileAttribution': tileAttribution,
    'geocoderBaseUrl': geocoderBaseUrl,
    'routingBaseUrl': routingBaseUrl,
  };

  static Future<OnlineServicesSettings> load() async {
    if (kIsWeb) return defaults;
    try {
      final file = await _settingsFile();
      if (!await file.exists()) return defaults;
      final json =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return OnlineServicesSettings.fromJson(json);
    } catch (error) {
      debugPrint('Could not load online service settings: $error');
      return defaults;
    }
  }

  Future<void> save() async {
    if (kIsWeb) return;
    final file = await _settingsFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(toJson()), flush: true);
  }

  static Future<File> _settingsFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}$_fileName');
  }

  static bool isSecureBaseUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        uri.query.isEmpty &&
        uri.fragment.isEmpty;
  }

  static bool isSecureTileTemplate(String value) {
    if (!value.contains('{z}') ||
        !value.contains('{x}') ||
        !value.contains('{y}')) {
      return false;
    }
    final sample = value
        .replaceAll('{z}', '1')
        .replaceAll('{x}', '1')
        .replaceAll('{y}', '1');
    final uri = Uri.tryParse(sample);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }
}
