import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Downloadable map data plus routing graphs for one offline region.
class OfflineRegion {
  const OfflineRegion({
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    required this.bounds,
    required this.mapUrl,
    required this.routingUrl,
    required this.mapBytes,
    required this.routingBytes,
    this.valhallaTilesUrl,
    this.valhallaTilesBytes,
  });

  final String id;
  final String name;
  final String version;
  final String description;
  final List<double> bounds;
  final Uri mapUrl;
  final Uri routingUrl;
  final int mapBytes;
  final int routingBytes;
  final Uri? valhallaTilesUrl;
  final int? valhallaTilesBytes;

  int get totalBytes => mapBytes + routingBytes + (valhallaTilesBytes ?? 0);

  factory OfflineRegion.fromJson(Map<String, dynamic> json, Uri catalogUri) {
    final id = json['id'] as String;
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(id)) {
      throw FormatException('Invalid region id: $id');
    }

    Uri resolveAsset(String key) {
      final value = json[key];
      if (value is! String || value.isEmpty) {
        throw FormatException('Region $id is missing $key.');
      }
      final uri = catalogUri.resolve(value);
      if (uri.scheme != 'https') {
        throw FormatException('Region $id download URLs must use HTTPS.');
      }
      return uri;
    }

    int size(String key) {
      final value = json[key];
      if (value is! num || value <= 0) {
        throw FormatException('Region $id has an invalid $key.');
      }
      return value.toInt();
    }

    final tileUrlValue = json['valhallaTilesUrl'];
    final tileBytesValue = json['valhallaTilesBytes'];
    if ((tileUrlValue == null) != (tileBytesValue == null)) {
      throw FormatException('Region $id must provide both Valhalla tile URL and size.');
    }
    Uri? tileUrl;
    int? tileBytes;
    if (tileUrlValue != null) {
      if (tileUrlValue is! String || tileUrlValue.isEmpty ||
          tileBytesValue is! num || tileBytesValue <= 0) {
        throw FormatException('Region $id has invalid Valhalla tile metadata.');
      }
      tileUrl = catalogUri.resolve(tileUrlValue);
      if (tileUrl.scheme != 'https') {
        throw FormatException('Region $id Valhalla tile URL must use HTTPS.');
      }
      tileBytes = tileBytesValue.toInt();
    }

    final rawBounds = json['bounds'];
    if (rawBounds is! List || rawBounds.length != 4 ||
        rawBounds.any((value) => value is! num)) {
      throw FormatException('Region $id must have [west, south, east, north] bounds.');
    }

    return OfflineRegion(
      id: id,
      name: json['name'] as String? ?? id,
      version: json['version'] as String? ?? '1',
      description: json['description'] as String? ?? '',
      bounds: rawBounds.map((value) => (value as num).toDouble()).toList(),
      mapUrl: resolveAsset('mapUrl'),
      routingUrl: resolveAsset('routingUrl'),
      mapBytes: size('mapBytes'),
      routingBytes: size('routingBytes'),
      valhallaTilesUrl: tileUrl,
      valhallaTilesBytes: tileBytes,
    );
  }
}

class InstalledRegion {
  const InstalledRegion({
    required this.id,
    required this.name,
    required this.version,
    required this.mapPath,
    required this.routingPath,
    this.valhallaTilesPath,
    required this.bounds,
    required this.isBundled,
  });

  final String id;
  final String name;
  final String version;
  final String mapPath;
  final String routingPath;
  final String? valhallaTilesPath;
  final List<double> bounds;
  final bool isBundled;
}

typedef RegionDownloadProgress = void Function(int received, int? total);

/// Installs a region's map and routing files as one selectable package.
///
/// The catalog is a JSON document configured at build time with
/// `--dart-define=OFFLINE_REGION_CATALOG_URL=https://.../regions.json`.
class OfflineRegionManager {
  OfflineRegionManager({http.Client? client}) : _client = client ?? http.Client();

  static const catalogUrl = String.fromEnvironment('OFFLINE_REGION_CATALOG_URL');
  static const bundledRegionId = 'central-india';
  static const _bundledMap = 'assets/maps/region_map.mbtiles';
  static const _bundledRouting = 'assets/routing/road_network.json';

  final http.Client _client;
  List<OfflineRegion>? _catalog;

  Future<List<OfflineRegion>> loadCatalog({bool refresh = false}) async {
    if (_catalog != null && !refresh) return _catalog!;
    if (catalogUrl.isEmpty) {
      _catalog = const [];
      return _catalog!;
    }

    final uri = Uri.tryParse(catalogUrl);
    if (uri == null || !uri.hasScheme || !{'http', 'https'}.contains(uri.scheme)) {
      throw const FormatException('The offline region catalog URL is invalid.');
    }
    final response = await _client.get(uri).timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw HttpException('Region catalog returned HTTP ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final items = decoded['regions'];
    if (items is! List) throw const FormatException('Catalog has no regions list.');
    _catalog = items
        .map((item) => OfflineRegion.fromJson(
              Map<String, dynamic>.from(item as Map),
              uri,
            ))
        .toList(growable: false);
    return _catalog!;
  }

  Future<List<InstalledRegion>> listInstalled() async {
    final root = await _regionsDirectory();
    final installed = <InstalledRegion>[
      const InstalledRegion(
        id: bundledRegionId,
        name: 'Central India arterial corridors',
        version: 'bundled',
        mapPath: _bundledMap,
        routingPath: _bundledRouting,
        bounds: [74.014891, 17.770921, 84.646568, 31.728176],
        isBundled: true,
      ),
    ];
    if (!await root.exists()) return installed;

    await for (final regionDirectory in root.list(followLinks: false)) {
      if (regionDirectory is! Directory || p.basename(regionDirectory.path).startsWith('.')) continue;
      await for (final versionDirectory in regionDirectory.list(followLinks: false)) {
        if (versionDirectory is! Directory) continue;
        final metadataFile = File(p.join(versionDirectory.path, 'region.json'));
        final mapFile = File(p.join(versionDirectory.path, 'map.mbtiles'));
        final routingFile = File(p.join(versionDirectory.path, 'road_network.json'));
        final valhallaTilesFile = File(p.join(versionDirectory.path, 'valhalla_tiles.tar'));
        if (!await metadataFile.exists() || !await mapFile.exists() ||
            !await routingFile.exists()) {
          continue;
        }
        try {
          final metadata = jsonDecode(await metadataFile.readAsString()) as Map<String, dynamic>;
          installed.add(InstalledRegion(
            id: metadata['id'] as String,
            name: metadata['name'] as String,
            version: metadata['version'] as String,
            mapPath: mapFile.path,
            routingPath: routingFile.path,
            valhallaTilesPath: await valhallaTilesFile.exists() &&
                    await valhallaTilesFile.length() > 0
                ? valhallaTilesFile.path
                : null,
            bounds: (metadata['bounds'] as List).map((v) => (v as num).toDouble()).toList(),
            isBundled: false,
          ));
        } catch (error) {
          debugPrint('Ignoring incomplete offline region at ${versionDirectory.path}: $error');
        }
      }
    }
    return installed;
  }

  Future<InstalledRegion?> activeRegion() async {
    final root = await _regionsDirectory();
    final activeFile = File(p.join(root.path, 'active-region.txt'));
    final activeKey = await activeFile.exists()
        ? (await activeFile.readAsString()).trim()
        : '$bundledRegionId@bundled';
    for (final region in await listInstalled()) {
      if ('${region.id}@${region.version}' == activeKey) return region;
    }
    return (await listInstalled()).first;
  }

  Future<void> activate(InstalledRegion region) async {
    final root = await _regionsDirectory();
    await root.create(recursive: true);
    await File(p.join(root.path, 'active-region.txt'))
        .writeAsString('${region.id}@${region.version}', flush: true);
  }

  Future<InstalledRegion> download(
    OfflineRegion region, {
    RegionDownloadProgress? onProgress,
  }) async {
    final root = await _regionsDirectory();
    final version = region.version.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final staging = Directory(p.join(root.path, '.${region.id}-$version.download'));
    final destination = Directory(p.join(root.path, region.id, version));
    await staging.create(recursive: true);

    try {
      await _downloadFile(
        region.mapUrl,
        File(p.join(staging.path, 'map.mbtiles')),
        expectedBytes: region.mapBytes,
        onProgress: onProgress,
        progressOffset: 0,
        totalBytes: region.totalBytes,
      );
      await _downloadFile(
        region.routingUrl,
        File(p.join(staging.path, 'road_network.json')),
        expectedBytes: region.routingBytes,
        onProgress: onProgress,
        progressOffset: region.mapBytes,
        totalBytes: region.totalBytes,
      );

      if (region.valhallaTilesUrl != null && region.valhallaTilesBytes != null) {
        await _downloadFile(
          region.valhallaTilesUrl!,
          File(p.join(staging.path, 'valhalla_tiles.tar')),
          expectedBytes: region.valhallaTilesBytes,
          onProgress: onProgress,
          progressOffset: region.mapBytes + region.routingBytes,
          totalBytes: region.totalBytes,
        );
      }

      final graph = jsonDecode(
        await File(p.join(staging.path, 'road_network.json')).readAsString(),
      ) as Map<String, dynamic>;
      if (graph['nodes'] is! List || graph['edges'] is! List ||
          (graph['nodes'] as List).isEmpty) {
        throw const FormatException('The downloaded routing data is invalid.');
      }
      final mapFile = File(p.join(staging.path, 'map.mbtiles'));
      final mapHeader = await mapFile.open();
      final signature = await mapHeader.read(16);
      await mapHeader.close();
      if (ascii.decode(signature, allowInvalid: true) != 'SQLite format 3\u0000') {
        throw const FormatException('The downloaded map is not an MBTiles SQLite file.');
      }
      final metadata = {
        'id': region.id,
        'name': region.name,
        'version': region.version,
        'bounds': region.bounds,
      };
      await File(p.join(staging.path, 'region.json'))
          .writeAsString(jsonEncode(metadata), flush: true);

      if (await destination.exists()) await destination.delete(recursive: true);
      await destination.parent.create(recursive: true);
      await staging.rename(destination.path);
      return (await listInstalled()).firstWhere(
        (item) => item.id == region.id && item.version == region.version,
      );
    } catch (_) {
      if (await staging.exists()) await staging.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> remove(InstalledRegion region) async {
    if (region.isBundled) throw StateError('The bundled region cannot be removed.');
    final active = await activeRegion();
    if (active?.id == region.id && active?.version == region.version) {
      await activate((await listInstalled()).firstWhere((item) => item.isBundled));
    }
    final directory = Directory(p.dirname(region.mapPath));
    if (await directory.exists()) await directory.delete(recursive: true);
  }

  Future<void> _downloadFile(
    Uri uri,
    File target, {
    int? expectedBytes,
    RegionDownloadProgress? onProgress,
    required int progressOffset,
    int? totalBytes,
  }) async {
    final request = http.Request('GET', uri);
    final response = await _client.send(request).timeout(const Duration(minutes: 2));
    if (response.statusCode != 200) {
      throw HttpException('Download failed with HTTP ${response.statusCode}: $uri');
    }
    final streamTotal = expectedBytes ?? response.contentLength;
    if (expectedBytes != null && response.contentLength != null &&
        expectedBytes != response.contentLength) {
      throw HttpException('Package size does not match catalog for $uri.');
    }
    var received = 0;
    await target.parent.create(recursive: true);
    final sink = target.openWrite();
    try {
      await for (final chunk in response.stream.timeout(const Duration(minutes: 5))) {
        received += chunk.length;
        sink.add(chunk);
        onProgress?.call(progressOffset + received, totalBytes ??
            (streamTotal == null ? null : progressOffset + streamTotal));
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (expectedBytes != null && received != expectedBytes) {
      throw HttpException('Downloaded file size does not match catalog for $uri.');
    }
  }

  Future<Directory> _regionsDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'offline_regions'));
  }

  void dispose() => _client.close();
}
