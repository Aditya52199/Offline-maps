import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Performs one user-submitted place search at a time and caches results so
/// repeated queries do not keep hitting the shared geocoding service.
class OnlinePlaceSearch {
  static const _cacheFileName = 'place-search-cache.json';
  static const _cacheLifetime = Duration(days: 30);
  static const _minimumRequestGap = Duration(milliseconds: 1100);
  static final http.Client _client = http.Client();
  static final Map<String, Map<String, dynamic>> _cache = {};
  static Future<void> _requestQueue = Future<void>.value();
  static Future<void>? _cacheLoad;
  static DateTime _lastRequestAt = DateTime.fromMillisecondsSinceEpoch(0);

  Future<List<Map<String, dynamic>>> search({
    required String query,
    required String baseUrl,
  }) async {
    await _ensureCacheLoaded();
    final cacheKey =
        '${baseUrl.trim().toLowerCase()}|${query.trim().toLowerCase()}';
    final cached = _cache[cacheKey];
    final cachedResults = cached == null
        ? null
        : (cached['results'] as List<dynamic>)
              .map((result) => Map<String, dynamic>.from(result as Map))
              .toList(growable: false);
    final fetchedAt = cached == null
        ? null
        : DateTime.tryParse(cached['fetchedAt'] as String? ?? '');
    if (cachedResults != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < _cacheLifetime) {
      return cachedResults;
    }

    try {
      await _waitForRequestTurn();
      final serviceBase = Uri.parse(baseUrl.trim());
      final normalizedBase = serviceBase.path.endsWith('/')
          ? serviceBase
          : serviceBase.replace(path: '${serviceBase.path}/');
      final endpoint = normalizedBase.resolve('search');
      final uri = endpoint.replace(
        queryParameters: {'q': query.trim(), 'format': 'jsonv2', 'limit': '6'},
      );
      final response = await _client
          .get(
            uri,
            headers: {
              'User-Agent': 'MyOfflineGPS/1.0 (offline maps and navigation)',
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw HttpException(
          'Place search returned HTTP ${response.statusCode}.',
        );
      }

      final results = (jsonDecode(response.body) as List<dynamic>)
          .map((item) {
            final place = item as Map<String, dynamic>;
            return <String, dynamic>{
              'name':
                  place['name'] as String? ??
                  (place['display_name'] as String? ?? query).split(',').first,
              'display_name': place['display_name'] as String? ?? '',
              'latitude': double.parse(place['lat'] as String),
              'longitude': double.parse(place['lon'] as String),
            };
          })
          .toList(growable: false);
      _cache[cacheKey] = {
        'fetchedAt': DateTime.now().toUtc().toIso8601String(),
        'results': results,
      };
      await _saveCache();
      return results;
    } catch (_) {
      if (cachedResults != null) return cachedResults;
      rethrow;
    }
  }

  static Future<void> _waitForRequestTurn() async {
    final previousRequest = _requestQueue;
    final turn = Completer<void>();
    _requestQueue = turn.future;
    await previousRequest;
    try {
      final remaining =
          _minimumRequestGap - DateTime.now().difference(_lastRequestAt);
      if (remaining > Duration.zero) await Future<void>.delayed(remaining);
      _lastRequestAt = DateTime.now();
    } finally {
      turn.complete();
    }
  }

  static Future<void> _ensureCacheLoaded() async {
    if (kIsWeb) return;
    _cacheLoad ??= _loadCache();
    await _cacheLoad;
  }

  static Future<void> _loadCache() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return;
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      for (final entry in decoded.entries) {
        if (entry.value is Map<String, dynamic>) {
          _cache[entry.key] = Map<String, dynamic>.from(entry.value as Map);
        }
      }
    } catch (error) {
      debugPrint('Could not read saved place-search cache: $error');
    }
  }

  static Future<void> _saveCache() async {
    if (kIsWeb) return;
    try {
      final file = await _cacheFile();
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(_cache), flush: true);
    } catch (error) {
      debugPrint('Could not save place-search cache: $error');
    }
  }

  static Future<File> _cacheFile() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}$_cacheFileName');
  }
}
