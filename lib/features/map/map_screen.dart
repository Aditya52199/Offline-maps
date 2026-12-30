import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;

import '../../core/location/gps_manager.dart';
import '../../core/online/online_services_settings.dart';
import '../../core/routing/routing_ffi.dart';
import '../../core/storage/mbtiles_manager.dart';
import '../../core/storage/offline_region_manager.dart';
import '../navigation/navigation_panel.dart';
import '../search/search_overlay.dart';
import 'map_controller_ext.dart';
import 'offline_regions_sheet.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final MapController _mapController = MapController();
  final MbtilesManager _mbtilesManager = MbtilesManager();
  final GpsManager _gpsManager = GpsManager();
  final RoutingFfi _routingFfi = RoutingFfi();
  final OfflineRegionManager _regionManager = OfflineRegionManager();

  bool _mbtilesReady = false;
  bool _mapReady = false;
  bool _hasUserLocation = false;
  bool _centeredOnUserLocation = false;
  StreamSubscription<dynamic>? _positionSubscription;
  InstalledRegion? _activeRegion;
  String _geocoderBaseUrl = OnlineServicesSettings.defaults.geocoderBaseUrl;

  // Default initial position centered on Central India (Bhopal)
  LatLng _currentPosition = const LatLng(23.2599, 77.4126);
  LatLng? _destinationPosition;
  String? _destinationName;

  List<LatLng> _routePoints = [];

  String _routeDistance = '';
  String _routeDuration = '';
  bool _isRouteStraightLine = false;
  bool _isCalculatingRoute = false;
  DateTime _lastRerouteAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _initOfflineMap();
    _requestGps();
    _loadOnlineServiceSettings();
  }

  Future<void> _loadOnlineServiceSettings() async {
    final settings = await OnlineServicesSettings.load();
    if (!mounted) return;
    setState(() => _geocoderBaseUrl = settings.geocoderBaseUrl);
  }

  Future<void> _initOfflineMap() async {
    try {
      debugPrint('Initializing 100% Offline MBTiles...');
      final activeRegion = await _regionManager.activeRegion();
      await _mbtilesManager.initialize(
        mbtilesPath: activeRegion?.mapPath ?? MbtilesManager.defaultAssetPath,
      );
      debugPrint('MBTiles initialized successfully 100% offline!');
      if (mounted) {
        setState(() {
          _mbtilesReady = true;
          _activeRegion = activeRegion;
          if (activeRegion != null && !activeRegion.isBundled && !_hasUserLocation) {
            _currentPosition = LatLng(
              (activeRegion.bounds[1] + activeRegion.bounds[3]) / 2,
              (activeRegion.bounds[0] + activeRegion.bounds[2]) / 2,
            );
          }
        });
        if (activeRegion != null && !_hasUserLocation) _fitRegionBounds(activeRegion);
      }
    } catch (e, stack) {
      debugPrint('Error initializing MBTiles: $e\n$stack');
      if (mounted) {
        setState(() {
          _mbtilesReady = false;
        });
      }
    }
  }

  void _fitRegionBounds(InstalledRegion region) {
    final bounds = region.bounds;
    if (bounds.length != 4) return;
    final southWest = LatLng(bounds[1], bounds[0]);
    final northEast = LatLng(bounds[3], bounds[2]);
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([southWest, northEast]),
        padding: const EdgeInsets.fromLTRB(24, 100, 24, 36),
        maxZoom: 13,
      ),
    );
  }

  Future<void> _requestGps() async {
    final hasPermission = await _gpsManager.requestPermission();
    if (hasPermission) {
      final initialPos = await _gpsManager.getCurrentPosition();
      if (initialPos != null && mounted) {
        final position = LatLng(initialPos.latitude, initialPos.longitude);
        setState(() {
          _currentPosition = position;
          _hasUserLocation = true;
        });
        _centerOnInitialLocation(position);
      }
      _positionSubscription = _gpsManager.positionStream.listen((pos) {
        if (mounted) {
          final position = LatLng(pos.latitude, pos.longitude);
          setState(() {
            _currentPosition = position;
            _hasUserLocation = true;
          });
          _centerOnInitialLocation(position);
          _rerouteIfOffCourse(position);
        }
      });
    }
  }

  void _onMapReady() {
    _mapReady = true;
    if (_hasUserLocation && !_centeredOnUserLocation) {
      _centerOnInitialLocation(_currentPosition);
    }
  }

  void _centerOnInitialLocation(LatLng position) {
    if (!_mapReady || _centeredOnUserLocation) return;
    _centeredOnUserLocation = true;
    _mapController.centerOn(position, zoom: 15);
  }

  Future<void> _onSelectDestination(LatLng location, String name) async {
    setState(() {
      _destinationPosition = location;
      _destinationName = name;
      _routePoints = [];
      _routeDistance = '';
      _routeDuration = '';
    });

    await _calculateAndShowRoute(_currentPosition, location, fitCamera: true);
  }

  Future<void> _calculateAndShowRoute(
    LatLng start,
    LatLng destination, {
    bool fitCamera = false,
  }) async {
    if (_isCalculatingRoute) return;
    _isCalculatingRoute = true;
    try {
      final routeResult = await _routingFfi.calculateRoute(
        start,
        destination,
        routingDataPath: _activeRegion?.isBundled == true
            ? null
            : _activeRegion?.routingPath,
        valhallaTilesPath: _activeRegion?.valhallaTilesPath,
      );
      if (!mounted) return;

      final routeFound = routeResult['routeFound'] != false;
      final routePoints = routeFound
          ? routeResult['waypoints'] as List<LatLng>
          : <LatLng>[];
      setState(() {
        _routePoints = routePoints;
        if (routeFound) {
          final distKm = (routeResult['distanceKm'] as num).toDouble();
          final minutes = (routeResult['durationMins'] as num).toInt();
          _routeDistance = '${distKm.toStringAsFixed(1)} km';
          _routeDuration = '$minutes mins';
          _isRouteStraightLine = routeResult['isStraightLine'] == true;
        } else {
          _routeDistance = '';
          _routeDuration = '';
          _isRouteStraightLine = false;
        }
      });

      if (!routeFound) {
        final message =
            routeResult['message'] as String? ??
            'No road route is available for this area.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      } else if (fitCamera &&
          routePoints.length > 1 &&
          _hasRouteExtent(routePoints)) {
        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(routePoints),
            padding: const EdgeInsets.fromLTRB(32, 150, 32, 230),
            maxZoom: 14,
          ),
        );
      } else if (fitCamera) {
        _mapController.centerOn(destination, zoom: 14);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _routePoints = [];
          _routeDistance = '';
          _routeDuration = '';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not calculate a road route: $error')),
        );
      }
    } finally {
      _isCalculatingRoute = false;
    }
  }

  void _rerouteIfOffCourse(LatLng position) {
    final destination = _destinationPosition;
    if (destination == null || _routePoints.length < 2 || _isCalculatingRoute) {
      return;
    }

    final now = DateTime.now();
    if (now.difference(_lastRerouteAt) < const Duration(seconds: 15)) return;

    final nearestRoutePoint = _distanceToRouteMeters(position, _routePoints);
    if (nearestRoutePoint < 60) return;

    _lastRerouteAt = now;
    _calculateAndShowRoute(position, destination);
  }

  double _distanceToRouteMeters(LatLng point, List<LatLng> route) {
    const earthRadiusMeters = 6371000.0;
    final latitudeScale = pi / 180 * earthRadiusMeters;
    final longitudeScale = latitudeScale * cos(point.latitude * pi / 180);
    final px = point.longitude * longitudeScale;
    final py = point.latitude * latitudeScale;
    var closestDistanceSquared = double.infinity;

    for (var i = 0; i < route.length - 1; i++) {
      final start = route[i];
      final end = route[i + 1];
      final ax = start.longitude * longitudeScale - px;
      final ay = start.latitude * latitudeScale - py;
      final bx = end.longitude * longitudeScale - px;
      final by = end.latitude * latitudeScale - py;
      final dx = bx - ax;
      final dy = by - ay;
      final segmentLengthSquared = dx * dx + dy * dy;
      final projection = segmentLengthSquared == 0
          ? 0.0
          : (-(ax * dx + ay * dy) / segmentLengthSquared)
                .clamp(0.0, 1.0)
                .toDouble();
      final closestX = ax + projection * dx;
      final closestY = ay + projection * dy;
      final distanceSquared = closestX * closestX + closestY * closestY;
      if (distanceSquared < closestDistanceSquared) {
        closestDistanceSquared = distanceSquared;
      }
    }

    return sqrt(closestDistanceSquared);
  }

  bool _hasRouteExtent(List<LatLng> points) {
    final first = points.first;
    return points.any(
      (point) =>
          point.latitude != first.latitude ||
          point.longitude != first.longitude,
    );
  }

  void _clearRoute() {
    setState(() {
      _destinationPosition = null;
      _destinationName = null;
      _routePoints = [];
      _routeDistance = '';
      _routeDuration = '';
      _isRouteStraightLine = false;
    });
  }

  Future<void> _openOfflineRegions() async {
    final selected = await showModalBottomSheet<InstalledRegion>(
      context: context,
      isScrollControlled: true,
      builder: (_) => OfflineRegionsSheet(
        manager: _regionManager,
        activeRegionId: _activeRegion == null
            ? '${OfflineRegionManager.bundledRegionId}@bundled'
            : '${_activeRegion!.id}@${_activeRegion!.version}',
      ),
    );
    if (selected == null || !mounted) return;

    setState(() {
      _mbtilesReady = false;
      _routePoints = [];
      _routeDistance = '';
      _routeDuration = '';
      _activeRegion = selected;
    });
    try {
      _mbtilesManager.dispose();
      await _mbtilesManager.initialize(mbtilesPath: selected.mapPath);
      if (!mounted) return;
      setState(() {
        _mbtilesReady = true;
      });
      if (!_hasUserLocation) _fitRegionBounds(selected);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _mbtilesReady = false;
      });
    }
  }

  void _showAttributionDetails() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '100% Offline Map attribution',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              const Text('© OpenStreetMap contributors · ODbL (Local MBTiles)'),
              const SizedBox(height: 8),
              const SelectableText(
                'OpenStreetMap data and licence details: '
                'https://www.openstreetmap.org/copyright',
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _recenterLocation() {
    _mapController.centerOn(_currentPosition, zoom: 14);
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _mbtilesManager.dispose();
    _regionManager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _currentPosition,
                initialZoom: 13,
                onMapReady: _onMapReady,
                onTap: (_, point) {
                  _onSelectDestination(point, 'Selected Location');
                },
              ),
              children: [
                if (_mbtilesReady)
                  VectorTileLayer(
                    theme: vtr.ProvidedThemes.lightTheme(),
                    tileProviders: TileProviders({
                      'openmaptiles': _mbtilesManager.provider,
                    }),
                  )
                else
                  const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Loading 100% Offline Vector Map...'),
                      ],
                    ),
                  ),
                if (_routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _routePoints,
                        strokeWidth: 5.0,
                        color: Colors.blue,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _currentPosition,
                      width: 40,
                      height: 40,
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.blue.withAlpha(50),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.my_location,
                          color: Colors.blue,
                          size: 26,
                        ),
                      ),
                    ),
                    if (_destinationPosition != null)
                      Marker(
                        point: _destinationPosition!,
                        width: 40,
                        height: 40,
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.red,
                          size: 38,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: SearchOverlay(
                onSearchResultSelected: _onSelectDestination,
                geocoderBaseUrl: _geocoderBaseUrl,
              ),
            ),
            Positioned(
              right: 12,
              bottom: _destinationPosition != null ? 180 : 24,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FloatingActionButton.small(
                    heroTag: 'offline_regions',
                    backgroundColor: Colors.white,
                    onPressed: _openOfflineRegions,
                    child: const Icon(
                      Icons.folder_outlined,
                      color: Colors.black87,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FloatingActionButton.small(
                    heroTag: 'recenter',
                    backgroundColor: Colors.white,
                    onPressed: _recenterLocation,
                    child: const Icon(
                      Icons.my_location,
                      color: Colors.black87,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 12,
              bottom: 8,
              child: InkWell(
                onTap: _showAttributionDetails,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white70,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    '100% Offline Map',
                    style: TextStyle(fontSize: 10, color: Colors.black87),
                  ),
                ),
              ),
            ),
            if (_destinationPosition != null)
              Positioned(
                left: 12,
                right: 12,
                bottom: 16,
                child: NavigationPanel(
                  destinationName: _destinationName ?? 'Destination',
                  distance: _routeDistance,
                  duration: _routeDuration,
                  isStraightLine: _isRouteStraightLine,
                  onStopNavigation: _clearRoute,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
