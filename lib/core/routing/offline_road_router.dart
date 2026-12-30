// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Data model
// ─────────────────────────────────────────────────────────────────────────────

class RoadNode {
  const RoadNode({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
  });

  final String id;
  final String name;
  final double lat;
  final double lon;

  LatLng get toLatLng => LatLng(lat, lon);
}

class RoadEdge {
  const RoadEdge({
    required this.from,
    required this.to,
    required this.distanceKm,
    required this.durationMins,
    required this.shape,
    required this.shapePoints,
    required this.maneuvers,
  });

  final String from;
  final String to;
  final double distanceKm;
  final double durationMins;

  /// Raw Polyline-6 encoded string.
  final String shape;

  /// Pre-decoded shape points (populated lazily on first route calculation).
  final List<LatLng> shapePoints;

  final List<Map<String, dynamic>> maneuvers;
}

// ─────────────────────────────────────────────────────────────────────────────
// Router
// ─────────────────────────────────────────────────────────────────────────────

/// 100 % on-device offline road routing engine for Central India.
///
/// Algorithm
/// ---------
///  1. Snap [start] and [end] to their nearest graph node (up to
///     [_snapCandidateCount] candidates each, within [_maxSnapKm]).
///  2. Run bidirectional Dijkstra over the pre-built road graph.
///  3. Decode Polyline-6 road geometries and stitch them together.
///  4. Prepend / append straight "last-mile" connectors from the actual
///     coordinates to the snapped road nodes.
///
/// The graph is loaded once from `assets/routing/road_network.json`.
class OfflineRoadRouter {
  // ── Singleton ──────────────────────────────────────────────────────────────
  static final OfflineRoadRouter _instance = OfflineRoadRouter._internal();
  factory OfflineRoadRouter() => _instance;
  OfflineRoadRouter._internal();

  // ── Tuning constants ───────────────────────────────────────────────────────
  /// Maximum straight-line distance (km) from a user coordinate to the nearest
  /// graph node. Points further away are rejected instead of drawing a
  /// straight line that could be mistaken for a road route.
  static const double _maxSnapKm = 5.0;

  /// How many candidate start / end nodes to try.  Larger values find better
  /// routes when the nearest node happens to be in an isolated subgraph.
  static const int _snapCandidateCount = 6;

  // ── State ──────────────────────────────────────────────────────────────────
  bool _isLoaded = false;
  String? _loadedPath;
  final Map<String, RoadNode> _nodes = {};
  final Map<String, List<RoadEdge>> _adjacency = {};

  // ─────────────────────────────────────────────────────────────────────────
  // Public API
  // ─────────────────────────────────────────────────────────────────────────

  /// Load the road network from the bundled JSON asset (or a custom [path]).
  /// Call this once; subsequent calls are no-ops unless [path] changes.
  Future<void> loadRoadNetwork({String? path, String? networkPath}) async {
    final effectivePath = path ?? networkPath;
    if (_isLoaded && _loadedPath == effectivePath) return;
    path = effectivePath;

    try {
      final jsonString = path == null
          ? await rootBundle.loadString('assets/routing/road_network.json')
          : await _readFile(path);

      final data = jsonDecode(jsonString) as Map<String, dynamic>;
      _nodes.clear();
      _adjacency.clear();

      // ── Nodes ──────────────────────────────────────────────────────────────
      final rawNodes = data['nodes'] as List<dynamic>;
      for (final n in rawNodes) {
        final node = RoadNode(
          id: n['id'] as String,
          name: n['name'] as String,
          lat: (n['lat'] as num).toDouble(),
          lon: (n['lon'] as num).toDouble(),
        );
        _nodes[node.id] = node;
        _adjacency[node.id] = [];
      }

      // ── Edges ──────────────────────────────────────────────────────────────
      final rawEdges = data['edges'] as List<dynamic>;
      for (final e in rawEdges) {
        final from = e['from'] as String;
        final to = e['to'] as String;
        if (!_nodes.containsKey(from) || !_nodes.containsKey(to)) continue;

        final dist = (e['distanceKm'] as num).toDouble();
        final dur = (e['durationMins'] as num).toDouble();
        final shape = e['shape'] as String? ?? '';
        final rawManeuvers = (e['maneuvers'] as List<dynamic>?) ?? [];
        final maneuvers = rawManeuvers.map((m) => {
              'instruction': m['instruction'] as String? ?? '',
              'length': (m['length'] as num?)?.toDouble() ?? 0.0,
            }).toList();

        // Eagerly decode shape so we never re-decode the same string per route.
        final shapePoints = shape.isNotEmpty ? decodePolyline6(shape) : <LatLng>[];

        final edge = RoadEdge(
          from: from,
          to: to,
          distanceKm: dist.isFinite && dist >= 0 ? dist : 0.0,
          durationMins: dur.isFinite && dur >= 0 ? dur : 0.0,
          shape: shape,
          shapePoints: shapePoints,
          maneuvers: maneuvers,
        );
        _adjacency.putIfAbsent(from, () => []).add(edge);
      }

      _isLoaded = true;
      _loadedPath = path;
      debugPrint(
        'OfflineRoadRouter: loaded ${_nodes.length} nodes, '
        '${rawEdges.length} edges (v${data['version'] ?? '?'}).',
      );
    } catch (e, st) {
      _nodes.clear();
      _adjacency.clear();
      _isLoaded = false;
      _loadedPath = null;
      debugPrint('OfflineRoadRouter load error: $e\n$st');
    }
  }

  /// Calculate a road-following route from [start] to [end].
  ///
  /// Returns a map with keys:
  /// * `routeFound`  – bool
  /// * `distanceKm`  – double
  /// * `durationMins`– int
  /// * `waypoints`   – List<LatLng>
  /// * `maneuvers`   – List<Map<String,dynamic>>
  /// * `message`     – String (only when routeFound == false)
  Future<Map<String, dynamic>> calculateRoute(
    LatLng start,
    LatLng end, {
    String? networkPath,
    String? path,
  }) async {
    await loadRoadNetwork(path: path, networkPath: networkPath);

    if (_nodes.isEmpty) {
      return _noRoute('No offline road graph loaded.');
    }

    // ── 1. Snap start / end to road graph ────────────────────────────────────
    final startCandidates = _nearestNodes(start).take(_snapCandidateCount).toList();
    final endCandidates   = _nearestNodes(end).take(_snapCandidateCount).toList();

    // Filter: reject candidates that are too far away
    final reachableStarts = startCandidates.where((c) => c.distKm <= _maxSnapKm).toList();
    final reachableEnds   = endCandidates.where((c) => c.distKm <= _maxSnapKm).toList();

    if (reachableStarts.isEmpty || reachableEnds.isEmpty) {
      return _noRoute('Location is outside the offline road network coverage area.');
    }

    // ── 2. Try all candidate combinations, pick shortest ─────────────────────
    _AssembledRoute? best;

    for (final sc in reachableStarts) {
      for (final ec in reachableEnds) {
        // Same node → trivially connected
        final edges = sc.node.id == ec.node.id
            ? <RoadEdge>[]
            : _dijkstra(sc.node.id, ec.node.id);

        if (edges == null) continue; // no path in graph

        final graphDist = edges.fold<double>(0, (s, e) => s + e.distanceKm);
        final graphDur  = edges.fold<double>(0, (s, e) => s + e.durationMins);
        final connDist  = sc.distKm + ec.distKm;
        final total     = graphDist + connDist;

        if (best == null || total < best.totalDistKm) {
          best = _AssembledRoute(
            startSnap: sc,
            endSnap: ec,
            edges: edges,
            totalDistKm: total,
            graphDurMins: graphDur,
            connDistKm: connDist,
          );
        }
      }
    }

    if (best == null) {
      return _noRoute('No connected offline road route was found between these points.');
    }

    // ── 3. Build the waypoint list ────────────────────────────────────────────
    final waypoints = <LatLng>[start, best.startSnap.node.toLatLng];
    final allManeuvers = <Map<String, dynamic>>[];

    for (final edge in best.edges) {
      allManeuvers.addAll(edge.maneuvers);

      final pts = edge.shapePoints;
      if (pts.isEmpty) {
        waypoints.add(_nodes[edge.to]!.toLatLng);
      } else {
        // Orient the shape in the correct travel direction
        final srcNode = _nodes[edge.from]!.toLatLng;
        final distToFirst = _distKm(srcNode, pts.first);
        final distToLast  = _distKm(srcNode, pts.last);
        if (distToFirst <= distToLast) {
          waypoints.addAll(pts);
        } else {
          waypoints.addAll(pts.reversed);
        }
      }
    }

    if (waypoints.isEmpty || waypoints.last != best.endSnap.node.toLatLng) {
      waypoints.add(best.endSnap.node.toLatLng);
    }
    waypoints.add(end);

    // ── 4. Duration estimate ──────────────────────────────────────────────────
    // Add connector time assuming 30 km/h urban access speed
    final connDurMins = best.connDistKm / 30.0 * 60.0;
    final totalDurMins = max((best.graphDurMins + connDurMins).round(), 1);

    return {
      'routeFound': true,
      'distanceKm': double.parse(best.totalDistKm.toStringAsFixed(1)),
      'durationMins': totalDurMins,
      'waypoints': waypoints,
      'maneuvers': allManeuvers,
    };
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Internal helpers
  // ─────────────────────────────────────────────────────────────────────────

  /// Dijkstra's algorithm.  Returns the edge path from [startId] to [goalId],
  /// or `null` if no path exists.
  List<RoadEdge>? _dijkstra(String startId, String goalId) {
    final dist     = <String, double>{startId: 0.0};
    final cameFrom = <String, RoadEdge>{};
    final pq       = _MinHeap();
    pq.add(_Entry(startId, 0.0));

    while (pq.isNotEmpty) {
      final curr = pq.removeMin();
      final best = dist[curr.id];
      if (best == null || curr.cost > best) continue; // stale entry
      if (curr.id == goalId) break;

      for (final edge in (_adjacency[curr.id] ?? [])) {
        if (!edge.distanceKm.isFinite || edge.distanceKm < 0) continue;
        final newDist = best + edge.distanceKm;
        if (newDist < (dist[edge.to] ?? double.infinity)) {
          dist[edge.to] = newDist;
          cameFrom[edge.to] = edge;
          pq.add(_Entry(edge.to, newDist));
        }
      }
    }

    if (!cameFrom.containsKey(goalId) && startId != goalId) return null;

    // Reconstruct path
    final path = <RoadEdge>[];
    var cur = goalId;
    while (cameFrom.containsKey(cur)) {
      final e = cameFrom[cur]!;
      path.add(e);
      cur = e.from;
    }
    return path.reversed.toList(growable: false);
  }

  /// Returns all nodes sorted by distance from [point], closest first.
  List<_NodeSnap> _nearestNodes(LatLng point) {
    final snaps = _nodes.values
        .map((n) => _NodeSnap(n, _distKm(point, n.toLatLng)))
        .toList()
      ..sort((a, b) => a.distKm.compareTo(b.distKm));
    return snaps;
  }

  /// Haversine distance in km.
  static double _distKm(LatLng a, LatLng b) {
    const r = 6371.0;
    final dLat = _deg2rad(b.latitude  - a.latitude);
    final dLon = _deg2rad(b.longitude - a.longitude);
    final sinLat = sin(dLat / 2);
    final sinLon = sin(dLon / 2);
    final x = sinLat * sinLat +
        cos(_deg2rad(a.latitude)) * cos(_deg2rad(b.latitude)) * sinLon * sinLon;
    return r * 2 * atan2(sqrt(x), sqrt(1 - x));
  }

  static double _deg2rad(double d) => d * pi / 180.0;

  /// Decode a Valhalla / Google Polyline-6 encoded string.
  static List<LatLng> decodePolyline6(String encoded) {
    final pts = <LatLng>[];
    var idx = 0;
    final len = encoded.length;
    var lat = 0;
    var lng = 0;

    while (idx < len) {
      // Latitude
      var shift = 0, result = 0, b = 0;
      do {
        b = encoded.codeUnitAt(idx++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && idx < len);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      // Longitude
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(idx++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && idx < len);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      pts.add(LatLng(lat / 1e6, lng / 1e6));
    }
    return pts;
  }

  static Future<String> _readFile(String path) async {
    // For absolute filesystem paths (custom regions on device storage)
    // we cannot use rootBundle — use dart:io File instead.
    return File(path).readAsString();
  }

  // ── Route result helpers ──────────────────────────────────────────────────

  Map<String, dynamic> _noRoute(String msg) => {
    'routeFound': false,
    'message': msg,
    'distanceKm': 0.0,
    'durationMins': 0,
    'waypoints': <LatLng>[],
    'maneuvers': <Map<String, dynamic>>[],
  };

}

// ─────────────────────────────────────────────────────────────────────────────
// Private data types
// ─────────────────────────────────────────────────────────────────────────────

class _NodeSnap {
  const _NodeSnap(this.node, this.distKm);
  final RoadNode node;
  final double distKm;
}

class _AssembledRoute {
  const _AssembledRoute({
    required this.startSnap,
    required this.endSnap,
    required this.edges,
    required this.totalDistKm,
    required this.graphDurMins,
    required this.connDistKm,
  });
  final _NodeSnap startSnap;
  final _NodeSnap endSnap;
  final List<RoadEdge> edges;
  final double totalDistKm;
  final double graphDurMins;
  final double connDistKm;
}

class _Entry {
  const _Entry(this.id, this.cost);
  final String id;
  final double cost;
}

/// Binary min-heap for Dijkstra's priority queue.
class _MinHeap {
  final _data = <_Entry>[];

  bool get isNotEmpty => _data.isNotEmpty;

  void add(_Entry e) {
    var i = _data.length;
    _data.add(e);
    while (i > 0) {
      final p = (i - 1) ~/ 2;
      if (_data[p].cost <= _data[i].cost) break;
      final tmp = _data[p];
      _data[p] = _data[i];
      _data[i] = tmp;
      i = p;
    }
  }

  _Entry removeMin() {
    final min  = _data.first;
    final last = _data.removeLast();
    if (_data.isEmpty) return min;
    _data[0] = last;
    var i = 0;
    while (true) {
      final l = i * 2 + 1;
      if (l >= _data.length) break;
      final r = l + 1;
      var child = (r < _data.length && _data[r].cost < _data[l].cost) ? r : l;
      if (_data[child].cost >= _data[i].cost) break;
      final tmp = _data[child];
      _data[child] = _data[i];
      _data[i] = tmp;
      i = child;
    }
    return min;
  }
}
