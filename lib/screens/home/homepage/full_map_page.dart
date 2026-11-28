import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../../../models/garage.dart';
import '../../../widgets/map/map_search_bar.dart';
import '../../../services/google_map_service.dart';
import '../../../widgets/map/prediction_list.dart';
import '../../../widgets/map/map_floating_button.dart';

class FullMapPage extends StatefulWidget {
  final LatLng initialPosition;
  final List<Garage> garages;

  const FullMapPage({
    super.key,
    required this.initialPosition,
    required this.garages,
  });

  @override
  State<FullMapPage> createState() => _FullMapPageState();
}

class _FullMapPageState extends State<FullMapPage> {
  GoogleMapController? mapController;
  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  StreamSubscription<Position>? _positionStream;
  Timer? _debounce;

  LatLng? _currentPosition;
  LatLng? _destinationPosition;
  String _destinationLabel = '';
  bool _isConfirmed = false;

  bool _isLoadingRoute = false;
  bool _isSearching = false;
  bool _isFollowingUser = true;
  double _currentHeading = 0.0;
  double _currentSpeed = 0.0; // in km/h
  int _selectedVehicleIndex = 1;

  List<LatLng> _routePoints = [];
  List<dynamic> _steps = [];
  int _currentStepIndex = 0;
  List<dynamic> _predictions = [];

  String _distance = '';
  String _travelTime = '';
  String _distToNextStep = '';

  // Navigation UI states
  String _mainInstruction = 'Head toward destination';
  String _nextStepStreet = '';
  IconData _mainManeuverIcon = Icons.navigation_rounded;
  IconData _thenManeuverIcon = Icons.turn_left_rounded;
  String _thenDist = '';
  bool _isMuted = false;

  final Map<int, BitmapDescriptor> _vehicleIconCache = {};

  final List<Map<String, dynamic>> _vehicles = const [
    {
      'icon': Icons.two_wheeler_rounded,
      'label': 'Bike',
      'hue': BitmapDescriptor.hueAzure,
      'profile': 'bicycle',
    },
    {
      'icon': Icons.directions_car_rounded,
      'label': 'Car',
      'hue': BitmapDescriptor.hueBlue,
      'profile': 'driving',
    },
    {
      'icon': Icons.local_shipping_rounded,
      'label': 'Truck',
      'hue': BitmapDescriptor.hueGreen,
      'profile': 'driving',
    },
    {
      'icon': Icons.electric_scooter_rounded,
      'label': 'Scooter',
      'hue': BitmapDescriptor.hueYellow,
      'profile': 'driving',
    },
  ];

  bool get _mapReady => mapController != null;

  @override
  void initState() {
    super.initState();
    _currentPosition = widget.initialPosition;
    _loadGarageMarkers();
    _startLocationUpdates();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  // ---------------- SETUP ----------------

  void _loadGarageMarkers() {
    for (final garage in widget.garages) {
      _markers.add(
        Marker(
          markerId: MarkerId('garage_${garage.id}'),
          position: LatLng(garage.latitude, garage.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(
            garage.isOpen
                ? BitmapDescriptor.hueGreen
                : BitmapDescriptor.hueOrange,
          ),
          infoWindow: InfoWindow(
            title: garage.name,
            snippet: '${garage.rating} ★ · ${garage.status}',
          ),
          onTap: () => _previewDestination(
            LatLng(garage.latitude, garage.longitude),
            garage.name,
          ),
        ),
      );
    }
  }

  void _startLocationUpdates() async {
    try {
      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      if (mounted) {
        setState(() {
          _currentPosition = LatLng(position.latitude, position.longitude);
          _currentHeading = position.heading;
        });
        _updateUserMarker();
      }
    } catch (e) {
      debugPrint("Immediate location fetch failed: $e");
    }

    _positionStream =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 3,
          ),
        ).listen((Position position) {
          if (!mounted) return;

          setState(() {
            _currentPosition = LatLng(position.latitude, position.longitude);
            _currentHeading = position.heading;
            _currentSpeed = position.speed * 3.6; // Convert m/s to km/h
          });
          _updateUserMarker();

          // Navigation Logic: Check for off-route or step updates
          if (_destinationPosition != null && _routePoints.isNotEmpty) {
            _checkNavigationProgress();
          }

          if (_isFollowingUser && _mapReady) {
            mapController!.animateCamera(
              CameraUpdate.newCameraPosition(
                CameraPosition(
                  target: _currentPosition!,
                  zoom: 18,
                  bearing: _currentHeading,
                  tilt: 60,
                ),
              ),
            );
          }
        });
  }

  void _onMapCreated(GoogleMapController controller) {
    mapController = controller;
    _fitAllGarages();
  }

  void _fitAllGarages() {
    if (widget.garages.isEmpty || !_mapReady) return;

    double minLat = widget.garages.first.latitude;
    double maxLat = widget.garages.first.latitude;
    double minLng = widget.garages.first.longitude;
    double maxLng = widget.garages.first.longitude;

    for (var g in widget.garages) {
      if (g.latitude < minLat) minLat = g.latitude;
      if (g.latitude > maxLat) maxLat = g.latitude;
      if (g.longitude < minLng) minLng = g.longitude;
      if (g.longitude > maxLng) maxLng = g.longitude;
    }

    mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        100, // padding
      ),
    );
  }

  void _checkNavigationProgress() {
    // 1. Off-Route Detection
    double minDistanceToRoute = double.infinity;
    for (var point in _routePoints) {
      double d = _calculateDistance(_currentPosition!, point);
      if (d < minDistanceToRoute) minDistanceToRoute = d;
    }

    if (minDistanceToRoute > 50 && !_isLoadingRoute) {
      debugPrint("Off route detected! Recalculating...");
      _getDirections(_destinationPosition!, isSilent: true);
      return;
    }

    // 2. Step Progress
    if (_steps.isNotEmpty && _currentStepIndex < _steps.length) {
      var currentStep = _steps[_currentStepIndex];
      var stepEnd = _decodePolyline(currentStep['geometry']).last;
      double distToEnd = _calculateDistance(_currentPosition!, stepEnd);

      if (distToEnd < 15) {
        setState(() {
          _currentStepIndex++;
          _updateInstructionUI();
        });
      } else {
        setState(() {
          _distToNextStep = distToEnd > 1000
              ? "${(distToEnd / 1000).toStringAsFixed(1)} km"
              : "${distToEnd.toInt()} m";
        });
      }
    }
  }

  double _calculateDistance(LatLng p1, LatLng p2) {
    return Geolocator.distanceBetween(
      p1.latitude,
      p1.longitude,
      p2.latitude,
      p2.longitude,
    );
  }

  Future<void> _updateUserMarker() async {
    if (_currentPosition == null) return;

    BitmapDescriptor icon;
    if (_isConfirmed) {
      if (_vehicleIconCache.containsKey(_selectedVehicleIndex)) {
        icon = _vehicleIconCache[_selectedVehicleIndex]!;
      } else {
        final IconData iconData = _vehicles[_selectedVehicleIndex]['icon'];
        icon = await _getMarkerIcon(
          iconData,
          Colors.blueAccent,
          isVehicle: true,
        );
        _vehicleIconCache[_selectedVehicleIndex] = icon;
      }
    } else {
      final double hue = _vehicles[_selectedVehicleIndex]['hue'] as double;
      icon = BitmapDescriptor.defaultMarkerWithHue(hue);
    }

    if (!mounted) return;

    setState(() {
      _markers.removeWhere((m) => m.markerId.value == 'current_location');
      _markers.add(
        Marker(
          markerId: const MarkerId('current_location'),
          position: _currentPosition!,
          rotation: _currentHeading,
          flat: true,
          anchor: const Offset(0.5, 0.5),
          icon: icon,
        ),
      );
    });
  }

  // ---------------- ADDRESS SEARCH ----------------

  void _onSearchChanged(String value) {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    setState(() {});
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _fetchPredictions(value);
    });
  }

  Future<void> _fetchPredictions(String input) async {
    if (input.trim().isEmpty || _currentPosition == null) {
      if (mounted) setState(() => _predictions = []);
      return;
    }
    if (mounted) setState(() => _isSearching = true);
    try {
      final result = await GoogleMapService.searchPlaces(
        input: input,
        currentLocation: _currentPosition!,
      );
      if (mounted) setState(() => _predictions = result);
    } catch (e) {
      debugPrint('Autocomplete error: $e');
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  Future<void> _selectPrediction(dynamic prediction) async {
    FocusScope.of(context).unfocus();
    final placeId = prediction['place_id'];
    if (placeId == null) return;

    setState(() {
      _isSearching = true;
      _predictions.clear();
      _searchController.text = prediction['description'] ?? "";
    });

    try {
      final details = await GoogleMapService.getPlaceDetails(placeId);
      if (mounted && details != null) {
        await _previewDestination(details.location, details.name);
      }
    } catch (_) {
      _showError("Unable to load destination");
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ---------------- DIRECTIONS ----------------

  Future<void> _previewDestination(LatLng destination, String label) async {
    setState(() {
      _isFollowingUser = false;
      _destinationLabel = label;
      _predictions = [];
      _searchController.text = label;
    });
    await _getDirections(destination);
    if (_mapReady && _routePoints.isNotEmpty) {
      _fitRouteInView();
    }
  }

  Future<void> _getDirections(
    LatLng destination, {
    bool isSilent = false,
  }) async {
    if (_currentPosition == null || _isLoadingRoute) return;
    if (!isSilent) setState(() => _isLoadingRoute = true);

    final String profile = _vehicles[_selectedVehicleIndex]['profile'];

    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/$profile/'
      '${_currentPosition!.longitude},${_currentPosition!.latitude};'
      '${destination.longitude},${destination.latitude}'
      '?overview=full&geometries=polyline&steps=true',
    );

    try {
      final response = await http.get(url).timeout(const Duration(seconds: 10));
      if (!mounted) return;

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data['code'] == 'Ok' && (data['routes'] as List).isNotEmpty) {
          final route = data['routes'][0];
          final leg = route['legs'][0];

          setState(() {
            _destinationPosition = destination;
            _steps = leg['steps'];
            _currentStepIndex = 0;

            double distanceMeters = (route['distance'] as num).toDouble();
            double durationSeconds = (route['duration'] as num).toDouble();

            _distance = distanceMeters >= 1000
                ? '${(distanceMeters / 1000).toStringAsFixed(1)} km'
                : '${distanceMeters.toInt()} m';

            int mins = (durationSeconds / 60).round();
            _travelTime = mins < 1 ? '1 min' : '$mins mins';

            _routePoints = _decodePolyline(route['geometry']);
            _updateInstructionUI();

            _polylines
              ..clear()
              ..add(
                Polyline(
                  polylineId: const PolylineId('route'),
                  points: _routePoints,
                  color: const Color(0xFF4285F4),
                  width: 10,
                  jointType: JointType.round,
                  startCap: Cap.roundCap,
                  endCap: Cap.roundCap,
                ),
              );

            _updateDestinationMarker();
          });
        }
      }
    } catch (e) {
      debugPrint('Navigation Error: $e');
    } finally {
      if (mounted) setState(() => _isLoadingRoute = false);
    }
  }

  void _updateInstructionUI() {
    if (_steps.isEmpty || _currentStepIndex >= _steps.length) {
      _mainInstruction = "Arrived at destination";
      _distToNextStep = "0 m";
      _mainManeuverIcon = Icons.check_circle_rounded;
      return;
    }

    var step = _steps[_currentStepIndex];
    _mainInstruction = step['name'] != ""
        ? "Follow ${step['name']}"
        : "Head toward destination";

    final maneuver = step['maneuver'];
    _mainManeuverIcon = _getManeuverIcon(maneuver['type']);

    double stepDist = (step['distance'] as num).toDouble();
    _distToNextStep = stepDist > 1000
        ? "${(stepDist / 1000).toStringAsFixed(1)} km"
        : "${stepDist.toInt()} m";

    if (_currentStepIndex + 1 < _steps.length) {
      var next = _steps[_currentStepIndex + 1];
      _thenManeuverIcon = _getManeuverIcon(next['maneuver']['type']);
      _nextStepStreet = next['name'] != "" ? next['name'] : "destination";
      double nextDist = (next['distance'] as num).toDouble();
      _thenDist = nextDist > 1000
          ? "${(nextDist / 1000).toStringAsFixed(1)} km"
          : "${nextDist.toInt()} m";
    } else {
      _nextStepStreet = "Destination";
      _thenDist = "";
    }
  }

  IconData _getManeuverIcon(String? type) {
    if (type == null) return Icons.navigation_rounded;
    switch (type) {
      case 'turn':
        return Icons.turn_right_rounded;
      case 'merge':
        return Icons.merge_type_rounded;
      case 'ramp':
        return Icons.ramp_right_rounded;
      case 'roundabout':
        return Icons.roundabout_right_rounded;
      case 'on ramp':
        return Icons.ramp_right_rounded;
      case 'off ramp':
        return Icons.ramp_left_rounded;
      case 'fork':
        return Icons.fork_right_rounded;
      case 'straight':
        return Icons.straight_rounded;
      default:
        return Icons.navigation_rounded;
    }
  }

  void _fitRouteInView() {
    if (_routePoints.isEmpty || _currentPosition == null || !_mapReady) return;
    double minLat = math.min(
      _currentPosition!.latitude,
      _destinationPosition!.latitude,
    );
    double maxLat = math.max(
      _currentPosition!.latitude,
      _destinationPosition!.latitude,
    );
    double minLng = math.min(
      _currentPosition!.longitude,
      _destinationPosition!.longitude,
    );
    double maxLng = math.max(
      _currentPosition!.longitude,
      _destinationPosition!.longitude,
    );
    mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        90,
      ),
    );
  }

  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0, len = encoded.length, lat = 0, lng = 0;
    while (index < len) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += ((result & 1) != 0 ? ~(result >> 1) : (result >> 1));
      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }

  void _clearDestination() {
    setState(() {
      _destinationPosition = null;
      _destinationLabel = '';
      _routePoints = [];
      _steps = [];
      _polylines.clear();
      _markers.removeWhere((m) => m.markerId.value == 'destination');
      _searchController.clear();
      _predictions = [];
      _isFollowingUser = true;
      _isConfirmed = false;
    });
    if (_mapReady && _currentPosition != null)
      mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(_currentPosition!, 15),
      );
  }

  void _recenter() {
    setState(() => _isFollowingUser = true);
    if (!_mapReady || _currentPosition == null) return;
    mapController!.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _currentPosition!,
          zoom: 18,
          bearing: _currentHeading,
          tilt: 60,
        ),
      ),
    );
  }

  Future<void> _updateDestinationMarker() async {
    if (_destinationPosition == null) return;

    // Destination pin always stays as a standard location pin
    final icon = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed);

    setState(() {
      _markers.removeWhere((m) => m.markerId.value == 'destination');
      _markers.add(
        Marker(
          markerId: const MarkerId('destination'),
          position: _destinationPosition!,
          icon: icon,
          infoWindow: InfoWindow(title: _destinationLabel, snippet: _distance),
        ),
      );
    });
  }

  Future<BitmapDescriptor> _getMarkerIcon(
    IconData icon,
    Color color, {
    bool isVehicle = false,
  }) async {
    final ui.PictureRecorder pictureRecorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(pictureRecorder);
    const double size = 150.0;

    if (!isVehicle) {
      final Paint paint = Paint()..color = color;
      canvas.drawCircle(const Offset(size / 2, size / 2), size / 2.2, paint);
    }

    TextPainter textPainter = TextPainter(textDirection: TextDirection.ltr);
    textPainter.text = TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: size * 0.8,
        fontFamily: icon.fontFamily,
        color: isVehicle ? Colors.redAccent : Colors.white,
      ),
    );
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset((size - textPainter.width) / 2, (size - textPainter.height) / 2),
    );

    final ui.Image image = await pictureRecorder.endRecording().toImage(
      size.toInt(),
      size.toInt(),
    );
    final ByteData? byteData = await image.toByteData(
      format: ui.ImageByteFormat.png,
    );
    return BitmapDescriptor.bytes(byteData!.buffer.asUint8List());
  }

  void _confirmDestination() async {
    if (_destinationPosition == null) return;

    setState(() {
      _isConfirmed = true;
    });

    _updateUserMarker(); // Change user icon immediately
    _recenter();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final hasDestination = _destinationPosition != null;

    return Scaffold(
      backgroundColor: const Color(0xFF010813),
      body: Stack(
        children: [
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: widget.initialPosition,
              zoom: 15,
            ),
            markers: _markers,
            polylines: _polylines,
            onMapCreated: _onMapCreated,
            onCameraMoveStarted: () {
              if (_isFollowingUser) setState(() => _isFollowingUser = false);
            },
            onTap: (pos) => _previewDestination(pos, 'Pinned location'),
            onLongPress: (pos) => _previewDestination(pos, 'Pinned location'),
            myLocationEnabled: false,
            zoomControlsEnabled: false,
            compassEnabled: false,
            mapToolbarEnabled: false,
            padding: EdgeInsets.only(
              top: 90,
              bottom: _isConfirmed ? 120 : (hasDestination ? 240 : 180),
            ),
            style: _mapStyle,
          ),

          // Horizontal Garage List (Browse mode)
          if (!hasDestination)
            Positioned(
              bottom: bottomPad + 20,
              left: 0,
              right: 0,
              height: 120,
              child: _buildNearbyHorizontalList(),
            ),

          // Navigation Header (Google Style)
          if (hasDestination && _routePoints.isNotEmpty)
            _buildNavigationHeader(topPad),

          if (!hasDestination) _buildSearchBarOverlay(topPad),

          if (!hasDestination && _predictions.isNotEmpty)
            Positioned(
              top: topPad + 74,
              left: 16,
              right: 16,
              child: PredictionList(
                predictions: _predictions,
                onTap: _selectPrediction,
              ),
            ),

          _buildFloatingControls(topPad, bottomPad, hasDestination),

          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: hasDestination
                ? (_isConfirmed
                      ? _buildNavigationBottomBar(bottomPad)
                      : _buildTripSheet(bottomPad))
                : const SizedBox.shrink(),
          ),

          if (_isLoadingRoute)
            Center(child: CircularProgressIndicator(color: Colors.pinkAccent)),
        ],
      ),
    );
  }

  Widget _buildNavigationBottomBar(double bottomPad) {
    return Container(
      padding: EdgeInsets.fromLTRB(24, 20, 24, bottomPad + 20),
      decoration: const BoxDecoration(
        color: Color(0xFF1A1F2B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 20)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _travelTime,
                    style: const TextStyle(
                      color: Color(0xFF0F9D58),
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    _distance,
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                ],
              ),
              ElevatedButton(
                onPressed: _clearDestination,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.redAccent.withValues(alpha: 0.1),
                  foregroundColor: Colors.redAccent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: const BorderSide(color: Colors.redAccent, width: 1),
                  ),
                  elevation: 0,
                ),
                child: const Text(
                  'Exit',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(color: Colors.white.withValues(alpha: 0.05)),
          const SizedBox(height: 5),
          Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: Colors.pinkAccent,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _destinationLabel.isNotEmpty
                      ? _destinationLabel
                      : "Your Destination",
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNavigationHeader(double topPad) {
    return Positioned(
      top: topPad + 10,
      left: 12,
      right: 12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F9D58), Color(0xFF0D7B43)],
              ),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Column(
                  children: [
                    Icon(_mainManeuverIcon, color: Colors.white, size: 36),
                    const SizedBox(height: 4),
                    Text(
                      _distToNextStep,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _mainInstruction,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'toward $_nextStepStreet',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: _clearDestination,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_thenDist.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF0D7B43),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'THEN',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(_thenManeuverIcon, color: Colors.white, size: 16),
                  const SizedBox(width: 4),
                  Text(
                    'in $_thenDist',
                    style: TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchBarOverlay(double topPad) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: MapSearchBar(
          controller: _searchController,
          focusNode: _searchFocusNode,
          isSearching: _isSearching,
          onChanged: _onSearchChanged,
          onBack: () => Navigator.pop(context),
          onClear: _clearDestination,
          onSubmitted: (v) {},
        ),
      ),
    );
  }

  Widget _buildFloatingControls(
    double topPad,
    double bottomPad,
    bool hasDestination,
  ) {
    return Stack(
      children: [
        // Speedometer Box (Visible during preview and navigation)
        if (hasDestination)
          Positioned(
            bottom: _isConfirmed ? 180 + bottomPad : 360 + bottomPad,
            left: 17,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
                border: Border.all(color: Colors.black.withValues(alpha: 0.05)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_currentSpeed.toInt()}',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: Colors.black,
                      letterSpacing: -1,
                    ),
                  ),
                  const Text(
                    'km/h',
                    style: TextStyle(
                      color: Colors.grey,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        Positioned(
          right: 16,
          top: hasDestination ? topPad + 180 : topPad + 120,
          child: Column(
            children: [
              MapFloatingButton(
                icon: _isMuted ? Icons.volume_off : Icons.volume_up,
                onPressed: () => setState(() => _isMuted = !_isMuted),
              ),
              const SizedBox(height: 12),
              MapFloatingButton(
                icon: Icons.explore_rounded,
                iconColor: _isFollowingUser ? Colors.blue : Colors.red,
                onPressed: _recenter,
              ),
              const SizedBox(height: 12),
              MapFloatingButton(icon: Icons.layers_outlined, onPressed: () {}),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNearbyHorizontalList() {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      itemCount: widget.garages.length,
      itemBuilder: (context, index) {
        final garage = widget.garages[index];
        return GestureDetector(
          onTap: () {
            _previewDestination(
              LatLng(garage.latitude, garage.longitude),
              garage.name,
            );
            mapController?.animateCamera(
              CameraUpdate.newLatLngZoom(
                LatLng(garage.latitude, garage.longitude),
                15,
              ),
            );
          },
          child: Container(
            width: 280,
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1F2B),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 10,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: garage.photoUrl != null
                      ? Image.network(
                          garage.photoUrl!,
                          width: 80,
                          height: 80,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: Colors.white10,
                            child: const Icon(
                              Icons.garage,
                              color: Colors.white24,
                              size: 40,
                            ),
                          ),
                        )
                      : Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.garage,
                            color: Colors.white24,
                            size: 40,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        garage.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Colors.amber,
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            garage.rating,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            garage.status,
                            style: TextStyle(
                              color: garage.isOpen
                                  ? Colors.greenAccent
                                  : Colors.redAccent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        garage.distance,
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTripSheet(double bottomPad) {
    return Container(
      padding: EdgeInsets.fromLTRB(24, 20, 24, bottomPad + 20),
      decoration: const BoxDecoration(
        color: Color(0xFF1A1F2B),
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 20)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select Vehicle',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Calculated · $_travelTime',
                    style: const TextStyle(color: Colors.white54, fontSize: 15),
                  ),
                ],
              ),
              IconButton(
                onPressed: _clearDestination,
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close, color: Colors.white, size: 22),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: _vehicles.asMap().entries.map((e) {
              final isSelected = _selectedVehicleIndex == e.key;
              return GestureDetector(
                onTap: () {
                  setState(() => _selectedVehicleIndex = e.key);
                  _updateUserMarker();
                  if (_destinationPosition != null) {
                    _getDirections(_destinationPosition!);
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 90,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? const Color(0xFF4285F4)
                        : Colors.white.withValues(alpha: 0.03),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isSelected ? Colors.transparent : Colors.white10,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        e.value['icon'],
                        color: isSelected ? Colors.white : Colors.white54,
                        size: 36,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        e.value['label'],
                        style: TextStyle(
                          color: isSelected ? Colors.white : Colors.white38,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _confirmDestination,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4285F4),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              child: const Text(
                'Confirm Destination',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  static const String _mapStyle = '''[
  {
    "elementType": "geometry",
    "stylers": [{"color": "#242f3e"}]
  },
  {
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#746855"}]
  },
  {
    "elementType": "labels.text.stroke",
    "stylers": [{"color": "#242f3e"}]
  },
  {
    "featureType": "administrative.locality",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#d59563"}]
  },
  {
    "featureType": "poi",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#d59563"}]
  },
  {
    "featureType": "poi.park",
    "elementType": "geometry",
    "stylers": [{"color": "#263c3f"}]
  },
  {
    "featureType": "poi.park",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#6b9a76"}]
  },
  {
    "featureType": "road",
    "elementType": "geometry",
    "stylers": [{"color": "#38414e"}]
  },
  {
    "featureType": "road",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#212a37"}]
  },
  {
    "featureType": "road",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#9ca5b3"}]
  },
  {
    "featureType": "road.highway",
    "elementType": "geometry",
    "stylers": [{"color": "#746855"}]
  },
  {
    "featureType": "road.highway",
    "elementType": "geometry.stroke",
    "stylers": [{"color": "#1f2835"}]
  },
  {
    "featureType": "road.highway",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#f3d19c"}]
  },
  {
    "featureType": "transit",
    "elementType": "geometry",
    "stylers": [{"color": "#2f3948"}]
  },
  {
    "featureType": "transit.station",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#d59563"}]
  },
  {
    "featureType": "water",
    "elementType": "geometry",
    "stylers": [{"color": "#17263c"}]
  },
  {
    "featureType": "water",
    "elementType": "labels.text.fill",
    "stylers": [{"color": "#515c6d"}]
  },
  {
    "featureType": "water",
    "elementType": "labels.text.stroke",
    "stylers": [{"color": "#17263c"}]
  }
]''';
}
