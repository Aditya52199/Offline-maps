import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../online/online_services_settings.dart';
import 'offline_road_router.dart';

/// Routes with native Valhalla tiles first, then a Valhalla-compatible web
/// service, with the local road graph as the final fallback.
class RoutingFfi {
  RoutingFfi({http.Client? client}) : _client = client ?? http.Client();

  static const MethodChannel _offlineValhalla =
      MethodChannel('com.example.my_offline_gps/offline_valhalla');

  final OfflineRoadRouter _router = OfflineRoadRouter();
  final http.Client _client;
  Future<OnlineServicesSettings>? _settingsFuture;

  Future<void> initialize() => _router.loadRoadNetwork();

  /// Calculates a road route using installed native Valhalla tiles when
  /// available, then the configured online Valhalla service, then local data.
  Future<Map<String, dynamic>> calculateRoute(
    LatLng start,
    LatLng end, {
    String? routingDataPath,
    String? valhallaTilesPath,
    String? onlineValhallaUrl,
  }) async {
    if (valhallaTilesPath != null && valhallaTilesPath.isNotEmpty) {
      try {
        final response = await _offlineValhalla.invokeMethod<String>(
          'routeOffline',
          {
            'tilePath': valhallaTilesPath,
            'startLat': start.latitude,
            'startLon': start.longitude,
            'endLat': end.latitude,
            'endLon': end.longitude,
          },
        );
        final route = response == null ? null : _parseValhallaResponse(response);
        if (route != null) return route;
      } on PlatformException catch (error) {
        debugPrint('Offline Valhalla route unavailable: ${error.message}');
      } on MissingPluginException catch (error) {
        debugPrint('Native Valhalla is unavailable on this platform: $error');
      } catch (error) {
        debugPrint('Offline Valhalla response could not be parsed: $error');
      }
    }

    try {
      final serviceUrl = onlineValhallaUrl ??
          (await _settings()).routingBaseUrl;
      final route = await _calculateWithValhalla(start, end, serviceUrl);
      if (route != null) return route;
    } catch (error) {
      debugPrint('Online Valhalla route unavailable; using local graph: $error');
    }

    final localRoute = await _router.calculateRoute(
      start,
      end,
      networkPath: routingDataPath,
    );
    return <String, dynamic>{...localRoute, 'routingSource': 'offline'};
  }

  Future<OnlineServicesSettings> _settings() =>
      _settingsFuture ??= OnlineServicesSettings.load();

  Future<Map<String, dynamic>?> _calculateWithValhalla(
    LatLng start,
    LatLng end,
    String baseUrl,
  ) async {
    final base = Uri.parse(baseUrl.trim());
    final normalized = base.path.endsWith('/')
        ? base
        : base.replace(path: '${base.path}/');
    final endpoint = normalized.resolve('route');
    final response = await _client
        .post(
          endpoint,
          headers: const {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          body: jsonEncode({
            'locations': [
              {'lat': start.latitude, 'lon': start.longitude, 'type': 'break'},
              {'lat': end.latitude, 'lon': end.longitude, 'type': 'break'},
            ],
            'costing': 'auto',
            'units': 'kilometers',
            'shape_format': 'polyline6',
            'directions_options': {'units': 'kilometers'},
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw http.ClientException('Valhalla returned HTTP ${response.statusCode}.');
    }
    return _parseValhallaResponse(response.body);
  }

  Map<String, dynamic>? _parseValhallaResponse(String body) {
    final payload = jsonDecode(body) as Map<String, dynamic>;
    final trip = payload['trip'];
    if (trip is! Map<String, dynamic>) return null;
    final legs = trip['legs'];
    if (legs is! List || legs.isEmpty || legs.first is! Map<String, dynamic>) {
      return null;
    }

    final leg = legs.first as Map<String, dynamic>;
    final shape = leg['shape'];
    if (shape is! String || shape.isEmpty) return null;
    final waypoints = OfflineRoadRouter.decodePolyline6(shape);
    if (waypoints.length < 2) return null;

    final summary = trip['summary'] is Map<String, dynamic>
        ? trip['summary'] as Map<String, dynamic>
        : <String, dynamic>{};
    final distanceKm = _number(summary['length']);
    final durationSeconds = _number(summary['time']);
    if (distanceKm == null || durationSeconds == null) return null;
    final maneuvers = (leg['maneuvers'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) => <String, dynamic>{
              'instruction': item['instruction'] as String? ?? '',
              'length': _number(item['length']) ?? 0.0,
            })
        .toList(growable: false);

    return <String, dynamic>{
      'routeFound': true,
      'routingSource': 'valhalla',
      'distanceKm': distanceKm,
      'durationMins': (durationSeconds / 60).round(),
      'waypoints': waypoints,
      'maneuvers': maneuvers,
    };
  }

  static double? _number(dynamic value) {
    if (value is num && value.isFinite && value >= 0) return value.toDouble();
    return null;
  }
}
