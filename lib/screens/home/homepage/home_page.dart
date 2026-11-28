import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geocoding/geocoding.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../../../models/garage.dart';
import 'full_map_page.dart';
import 'garage_details_page.dart';
import 'add_garage_page.dart';
import '../profile/profile_info_page.dart';
import '../../auth/login_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _currentIndex = 0;
  final TextEditingController _searchController = TextEditingController();
  String _currentAddress = 'Siem Reap, KH';
  LatLng _currentPosition = const LatLng(13.3633, 103.8564);
  bool _isLocating = false;
  bool _isLoadingGarages = false;
  final String _googleMapsApiKey = 'AIzaSyA9rpR_DHnl_bBfEE_JGdvGX-xPKA_1mw4';

  LatLng? _activeDestination;
  String? _activeAddress;
  String? _activeDistance;
  String? _activeTime;
  String? _activeVehicle;

  List<Garage> _garages = [];
  @override
  void initState() {
    super.initState();
    _determinePosition();
  }

  Future<void> _determinePosition() async {
    bool serviceEnabled;
    LocationPermission permission;

    setState(() => _isLocating = true);

    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (mounted) {
        setState(() => _isLocating = false);
        _fetchNearbyGarages(
          _currentPosition.latitude,
          _currentPosition.longitude,
        );
      }
      return;
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        if (mounted) {
          setState(() => _isLocating = false);
          _fetchNearbyGarages(
            _currentPosition.latitude,
            _currentPosition.longitude,
          );
        }
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        setState(() => _isLocating = false);
        _fetchNearbyGarages(
          _currentPosition.latitude,
          _currentPosition.longitude,
        );
      }
      return;
    }

    try {
      Position position = await Geolocator.getCurrentPosition();
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (mounted) {
        setState(() {
          _currentPosition = LatLng(position.latitude, position.longitude);
          if (placemarks.isNotEmpty) {
            Placemark place = placemarks[0];
            _currentAddress =
                '${place.locality ?? place.subAdministrativeArea}, ${place.isoCountryCode}';
          }
          _isLocating = false;
        });
        _fetchNearbyGarages(
          _currentPosition.latitude,
          _currentPosition.longitude,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLocating = false);
        // Load with default position if GPS fails
        _fetchNearbyGarages(
          _currentPosition.latitude,
          _currentPosition.longitude,
        );
      }
    }
  }

  Future<void> _fetchNearbyGarages(double lat, double lng) async {
    setState(() => _isLoadingGarages = true);

    List<Garage> combinedGarages = [];

    try {
      // 1. Fetch from Firestore (Custom Admin Garages)
      final firestoreData = await FirebaseFirestore.instance
          .collection('garages')
          .get();
      for (var doc in firestoreData.docs) {
        final data = doc.data();
        final double dist = Geolocator.distanceBetween(
          lat,
          lng,
          data['latitude'],
          data['longitude'],
        );

        combinedGarages.add(
          Garage(
            id: doc.id,
            name: data['name'],
            rating: data['rating']?.toString() ?? '0.0',
            distance: '${(dist / 1000).toStringAsFixed(1)} km',
            status: data['status'] ?? 'Unknown',
            imagePath: 'assets/first.jpg', // Default for offline
            photoUrl: data['imageUrl'],
            isOpen: data['isOpen'] ?? true,
            latitude: data['latitude'],
            longitude: data['longitude'],
            socialMedia: data['socialMedia'],
            phoneNumber: data['phoneNumber'],
          ),
        );
      }

      // 2. Fetch from Google Places (if API key is valid)
      if (_googleMapsApiKey.startsWith('AIza') &&
          _googleMapsApiKey.length > 20) {
        final String url =
            'https://maps.googleapis.com/maps/api/place/nearbysearch/json?'
            'location=$lat,$lng'
            '&radius=5000'
            '&type=car_repair'
            '&key=$_googleMapsApiKey';

        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          final List results = data['results'] ?? [];

          for (var item in results) {
            final location = item['geometry']['location'];
            final double distanceInMeters = Geolocator.distanceBetween(
              lat,
              lng,
              location['lat'],
              location['lng'],
            );

            combinedGarages.add(
              Garage(
                id: item['place_id'],
                name: item['name'],
                rating: (item['rating'] ?? 0.0).toString(),
                distance: '${(distanceInMeters / 1000).toStringAsFixed(1)} km',
                status: (item['opening_hours']?['open_now'] ?? false)
                    ? 'Open now'
                    : 'Closed',
                imagePath: 'assets/first.jpg',
                isOpen: item['opening_hours']?['open_now'] ?? false,
                latitude: location['lat'],
                longitude: location['lng'],
              ),
            );
          }
        }
      }
    } catch (e) {
      debugPrint('Nearby Search Error: $e');
    }

    if (mounted) {
      setState(() {
        _garages = combinedGarages;
        _isLoadingGarages = false;
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final isAdmin = user?.email == 'vathanatuyy@gmail.com';

    return Scaffold(
      backgroundColor: const Color(0xFF010813),
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          _buildHomeContent(),
          _buildBookingsContent(),
          _buildProfileContent(),
        ],
      ),
      floatingActionButton: isAdmin && _currentIndex == 0
          ? Padding(
              padding: const EdgeInsets.only(bottom: 15.0),
              child: FloatingActionButton(
                backgroundColor: Colors.pinkAccent,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const AddGaragePage(),
                  ),
                ),
                child: const Icon(
                  Icons.add_location_alt_rounded,
                  color: Colors.white,
                ),
              ),
            )
          : null,
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      height: 70,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2B).withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.5),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _buildNavItem(Icons.grid_view_rounded, 'Home', 0),
            _buildNavItem(Icons.calendar_month_rounded, 'Booking', 1),
            _buildNavItem(Icons.person_4_rounded, 'Profile', 2),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(IconData icon, String label, int index) {
    bool isSelected = _currentIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _currentIndex = index),
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              color: isSelected ? Colors.pinkAccent : Colors.white38,
              size: 24,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isSelected ? Colors.pinkAccent : Colors.white38,
                fontSize: 10,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeContent() {
    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 10),
              _buildHeader(),
              const SizedBox(height: 25),
              _buildGreeting(),
              if (_activeDestination != null) ...[
                const SizedBox(height: 30),
                _buildActiveTrip(),
              ],
              const SizedBox(height: 30),
              _buildSectionHeader(
                'Nearby Garage',
                onSeeAll: () async {
                  final result = await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => FullMapPage(
                        initialPosition: _currentPosition,
                        garages: _garages,
                      ),
                    ),
                  );

                  if (result != null && result is Map) {
                    setState(() {
                      _activeDestination = result['position'];
                      _activeAddress = result['address'];
                      _activeDistance = result['distance'];
                      _activeTime = result['time'];
                      _activeVehicle = result['vehicle'];
                    });
                  }
                },
              ),
              const SizedBox(height: 15),
              _buildMapPreview(),
              const SizedBox(height: 30),
              _buildSectionHeader('Top Rated'),
              const SizedBox(height: 15),
              _isLoadingGarages
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: Colors.pinkAccent,
                      ),
                    )
                  : _garages.isEmpty
                  ? const Center(
                      child: Text(
                        'No garages found nearby',
                        style: TextStyle(color: Colors.white54),
                      ),
                    )
                  : Column(
                      children: _garages
                          .map((garage) => _buildGarageCard(garage))
                          .toList(),
                    ),
              const SizedBox(height: 30),
              _buildSectionHeader('Popular Service'),
              const SizedBox(height: 15),
              _buildPopularServices(),
              const SizedBox(height: 30),
              _buildEmergencyBanner(),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _buildHeaderIcon(
          Icons.person_outline_rounded,
          () => setState(() => _currentIndex = 2),
        ),
        GestureDetector(
          onTap: _determinePosition,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1A1F2B),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                Icon(
                  _isLocating ? Icons.sync_rounded : Icons.location_on_rounded,
                  color: Colors.pinkAccent,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Text(
                  _activeAddress != null
                      ? 'To: $_activeAddress'
                      : _currentAddress,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: Colors.white54,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderIcon(IconData icon, VoidCallback onTap) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2B),
        borderRadius: BorderRadius.circular(12),
      ),
      child: IconButton(
        icon: Icon(icon, color: Colors.white, size: 22),
        onPressed: onTap,
      ),
    );
  }

  Widget _buildGreeting() {
    final user = FirebaseAuth.instance.currentUser;
    String displayName =
        user?.displayName ?? user?.email?.split('@')[0] ?? 'Guest';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Hello, $displayName 👋',
          style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 16),
        ),
        const SizedBox(height: 4),
        const Text(
          'Find the best garage',
          style: TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveTrip() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.pinkAccent.withOpacity(0.3)),
        boxShadow: [
          BoxShadow(
            color: Colors.pinkAccent.withOpacity(0.1),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.pinkAccent.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'ACTIVE NAVIGATION',
                  style: TextStyle(
                    color: Colors.pinkAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white54, size: 20),
                onPressed: () {
                  setState(() {
                    _activeDestination = null;
                    _activeAddress = null;
                    _activeDistance = null;
                    _activeTime = null;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              const Icon(Icons.location_on, color: Colors.pinkAccent, size: 28),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _activeAddress ?? 'Pinned Location',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Destination confirmed',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.5),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(color: Colors.white12, height: 30),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildTripStat(Icons.timer_outlined, _activeTime ?? '--', 'Time'),
              _buildTripStat(
                Icons.straighten_rounded,
                _activeDistance ?? '--',
                'Distance',
              ),
              _buildTripStat(
                _getVehicleIcon(_activeVehicle),
                _activeVehicle ?? 'Driving',
                'Mode',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTripStat(IconData icon, String value, String label) {
    return Column(
      children: [
        Icon(icon, color: Colors.pinkAccent, size: 20),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 11),
        ),
      ],
    );
  }

  IconData _getVehicleIcon(String? vehicle) {
    switch (vehicle) {
      case 'Bike':
        return Icons.two_wheeler_rounded;
      case 'Truck':
        return Icons.local_shipping_rounded;
      case 'Scooter':
        return Icons.electric_scooter_rounded;
      default:
        return Icons.directions_car_rounded;
    }
  }

  Widget _buildSectionHeader(String title, {VoidCallback? onSeeAll}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        if (onSeeAll != null)
          GestureDetector(
            onTap: onSeeAll,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF1A1F2B),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'view all',
                style: TextStyle(
                  color: Colors.pinkAccent,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMapPreview() {
    return GestureDetector(
      onTap: () async {
        final result = await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => FullMapPage(
              initialPosition: _currentPosition,
              garages: _garages,
            ),
          ),
        );

        if (result != null && result is Map) {
          setState(() {
            _activeDestination = result['position'];
            _activeAddress = result['address'];
            _activeDistance = result['distance'];
            _activeTime = result['time'];
            _activeVehicle = result['vehicle'];
          });
        }
      },
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withOpacity(0.1)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            children: [
              GoogleMap(
                key: ValueKey(_activeDestination ?? _currentPosition),
                initialCameraPosition: CameraPosition(
                  target: _activeDestination ?? _currentPosition,
                  zoom: _activeDestination != null ? 12.0 : 14.0,
                ),
                markers: {
                  ..._garages.map(
                    (g) => Marker(
                      markerId: MarkerId(g.id),
                      position: LatLng(g.latitude, g.longitude),
                      infoWindow: InfoWindow(title: g.name, snippet: g.rating),
                    ),
                  ),
                  if (_activeDestination != null)
                    Marker(
                      markerId: const MarkerId('active_dest'),
                      position: _activeDestination!,
                      icon: BitmapDescriptor.defaultMarkerWithHue(
                        BitmapDescriptor.hueAzure,
                      ),
                    ),
                  // User current location marker
                  Marker(
                    markerId: const MarkerId('current_pos'),
                    position: _currentPosition,
                    icon: BitmapDescriptor.defaultMarkerWithHue(
                      _activeVehicle == 'Bike'
                          ? BitmapDescriptor.hueAzure
                          : BitmapDescriptor.hueBlue,
                    ),
                  ),
                },
                polylines: {
                  if (_activeDestination != null)
                    Polyline(
                      polylineId: const PolylineId('active_route'),
                      points: [_currentPosition, _activeDestination!],
                      color: const Color(0xFF4285F4),
                      width: 4,
                    ),
                },
                liteModeEnabled: true,
                zoomControlsEnabled: false,
                mapToolbarEnabled: false,
                myLocationButtonEnabled: false,
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withOpacity(0.1),
                      Colors.black.withOpacity(0.4),
                    ],
                  ),
                ),
              ),
              const Center(
                child: CircleAvatar(
                  backgroundColor: Colors.pinkAccent,
                  radius: 20,
                  child: Icon(Icons.fullscreen_rounded, color: Colors.white),
                ),
              ),
              Positioned(
                bottom: 12,
                left: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Tap to expand map',
                    style: TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGarageCard(Garage garage) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => GarageDetailsPage(garage: garage),
          ),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1F2B),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white.withOpacity(0.05)),
        ),
        child: Row(
          children: [
            Hero(
              tag: 'garage_${garage.id}',
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  image: DecorationImage(
                    image: garage.photoUrl != null
                        ? NetworkImage(garage.photoUrl!) as ImageProvider
                        : AssetImage(garage.imagePath),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          garage.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Colors.amber,
                            size: 18,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            garage.rating,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${garage.distance} • ${garage.isOpen ? 'Open Now' : 'Closed'}',
                    style: TextStyle(
                      color: garage.isOpen
                          ? Colors.greenAccent
                          : Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _buildMiniActionIcon(Icons.phone_outlined),
                          const SizedBox(width: 8),
                          _buildMiniActionIcon(
                            Icons.chat_bubble_outline_rounded,
                          ),
                          const SizedBox(width: 8),
                          _buildMiniActionIcon(Icons.send_rounded),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  GarageDetailsPage(garage: garage),
                            ),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 10,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text(
                          'Book Now',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniActionIcon(IconData icon) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Icon(icon, color: Colors.white70, size: 16),
    );
  }

  Widget _buildPopularServices() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          _buildServiceIcon(
            Icons.oil_barrel_rounded,
            'Oil Change',
            Colors.blueAccent,
          ),
          _buildServiceIcon(Icons.disc_full_rounded, 'Brakes', Colors.white70),
          _buildServiceIcon(
            Icons.battery_charging_full_rounded,
            'Battery',
            Colors.orange,
          ),
          _buildServiceIcon(Icons.handyman_rounded, 'Repair', Colors.white60),
          _buildServiceIcon(Icons.tire_repair_rounded, 'Tires', Colors.white38),
        ],
      ),
    );
  }

  Widget _buildServiceIcon(IconData icon, String label, Color iconColor) {
    return Container(
      margin: const EdgeInsets.only(right: 15),
      child: Column(
        children: [
          Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              color: const Color(0xFF1A1F2B),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withOpacity(0.05)),
            ),
            child: Icon(icon, color: iconColor, size: 28),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withOpacity(0.5),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.blue.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Book',
                style: TextStyle(
                  color: Colors.blueAccent,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmergencyBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF350B0B),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.redAccent.withOpacity(0.1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 15,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                Icons.notifications_active_rounded,
                color: Colors.redAccent.withOpacity(0.1),
                size: 45,
              ),
              const Icon(
                Icons.emergency_rounded,
                color: Colors.redAccent,
                size: 28,
              ),
            ],
          ),
          const SizedBox(width: 16),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Emergency Roadside Assistance',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'We are here to help you 24/7',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            color: Colors.white24,
            size: 16,
          ),
        ],
      ),
    );
  }

  Widget _buildBookingsContent() {
    final user = FirebaseAuth.instance.currentUser;

    return SafeArea(
      child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: user == null
            ? null
            : FirebaseFirestore.instance
                  .collection('bookings')
                  .where('userId', isEqualTo: user.uid)
                  .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.pinkAccent),
            );
          }

          final bookings = snapshot.data?.docs ?? [];
          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 20, 20, 24),
                  child: Text(
                    'My Bookings',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              if (bookings.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_month_outlined,
                          size: 56,
                          color: Colors.white24,
                        ),
                        SizedBox(height: 16),
                        Text(
                          'No bookings yet',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
                  sliver: SliverList.separated(
                    itemCount: bookings.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final data = bookings[index].data();
                      final date = data['date'] is Timestamp
                          ? (data['date'] as Timestamp).toDate()
                          : null;
                      return Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1F2B),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data['garageName'] ?? 'Garage',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${data['service'] ?? 'Service'} • ${data['time'] ?? ''}',
                              style: const TextStyle(color: Colors.white70),
                            ),
                            if (date != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                '${date.day}/${date.month}/${date.year}',
                                style: const TextStyle(color: Colors.white38),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildProfileContent() {
    final user = FirebaseAuth.instance.currentUser;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        children: [
          _buildProfileHeader(user),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSectionLabel('Account Settings'),
                const SizedBox(height: 16),
                _buildProfileOption(
                  Icons.person_outline_rounded,
                  'Personal Information',
                  Colors.blue,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const ProfileInfoPage(),
                      ),
                    );
                  },
                ),
                _buildProfileOption(
                  Icons.history_rounded,
                  'Booking History',
                  Colors.orange,
                  onTap: () => setState(() => _currentIndex = 1),
                ),
                const SizedBox(height: 40),
                _buildLogoutButton(),
                const SizedBox(height: 120),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProfileHeader(User? user) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 60, 24, 32),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1F2B),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(40)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.3),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildProfileAvatar(),
          const SizedBox(height: 20),
          Text(
            user?.displayName ?? 'Guest User',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.pinkAccent.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              user?.email ?? 'Not signed in',
              style: const TextStyle(
                color: Colors.pinkAccent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 24),
          _buildProfileStats(),
        ],
      ),
    );
  }

  Widget _buildProfileStats() {
    return IntrinsicHeight(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _buildStatItem('12', 'Bookings'),
          _buildVerticalDivider(),
          _buildStatItem('4', 'Coupons'),
          _buildVerticalDivider(),
          _buildStatItem('4.8', 'Rating'),
        ],
      ),
    );
  }

  Widget _buildStatItem(String value, String label) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 12),
        ),
      ],
    );
  }

  Widget _buildVerticalDivider() {
    return Container(
      height: 30,
      width: 1,
      color: Colors.white.withOpacity(0.1),
    );
  }

  Widget _buildSectionLabel(String label) {
    return Text(
      label,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.bold,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildProfileAvatar() {
    return Stack(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.pinkAccent, width: 2),
          ),
          child: const CircleAvatar(
            radius: 50,
            backgroundColor: Color(0xFF1A1F2B),
            child: Icon(Icons.person_rounded, size: 50, color: Colors.white24),
          ),
        ),
        Positioned(
          bottom: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: const BoxDecoration(
              color: Colors.pinkAccent,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.camera_alt_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProfileOption(
    IconData icon,
    String title,
    Color iconColor, {
    String? trailingText,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1F2B),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.03)),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: iconColor, size: 22),
            ),
            const SizedBox(width: 16),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            if (trailingText != null)
              Text(
                trailingText,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.3),
                  fontSize: 14,
                ),
              ),
            const SizedBox(width: 8),
            Icon(
              Icons.arrow_forward_ios_rounded,
              color: Colors.white.withValues(alpha: 0.1),
              size: 14,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLogoutButton() {
    return SizedBox(
      width: double.infinity,
      child: TextButton(
        onPressed: () async {
          await FirebaseAuth.instance.signOut();
          if (mounted) {
            Navigator.pushReplacement(
              context,
              MaterialPageRoute(builder: (context) => const LoginPage()),
            );
          }
        },
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: Colors.redAccent.withOpacity(0.5)),
          ),
        ),
        child: const Text(
          'Logout Account',
          style: TextStyle(
            color: Colors.redAccent,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
