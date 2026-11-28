import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'location_picker_page.dart';

class AddGaragePage extends StatefulWidget {
  const AddGaragePage({super.key});

  @override
  State<AddGaragePage> createState() => _AddGaragePageState();
}

class _AddGaragePageState extends State<AddGaragePage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _addressController = TextEditingController();
  final _socialMediaController = TextEditingController();
  final _phoneController = TextEditingController();
  final _mapSearchController = TextEditingController(); // Search for map

  File? _image;
  bool _isLoading = false;
  final _picker = ImagePicker();

  LatLng? _selectedLocation;
  GoogleMapController? _mapController;
  final LatLng _initialCameraPosition = const LatLng(
    13.3633,
    103.8564,
  ); // Siem Reap default

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    _socialMediaController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    // Check permissions first
    if (Platform.isAndroid) {
      PermissionStatus status;
      // Android 13+ check
      if (await Permission.photos.isRestricted ||
          await Permission.photos.isDenied) {
        status = await Permission.photos.request();
      } else {
        status = await Permission.storage.request();
      }

      if (status.isPermanentlyDenied) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Storage permission is permanently denied. Please enable it in settings.',
              ),
            ),
          );
        }
        return;
      }
    }

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1F2B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(
                Icons.photo_library,
                color: Colors.pinkAccent,
              ),
              title: const Text(
                'Gallery',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () async {
                try {
                  final pickedFile = await _picker.pickImage(
                    source: ImageSource.gallery,
                    maxWidth: 1200, // Optimize image size
                    imageQuality: 85,
                  );
                  if (pickedFile != null) {
                    setState(() => _image = File(pickedFile.path));
                  }
                } catch (e) {
                  debugPrint("Error picking image: $e");
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Error opening gallery: $e')),
                    );
                  }
                }
                if (mounted) Navigator.pop(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Colors.pinkAccent),
              title: const Text(
                'Camera',
                style: TextStyle(color: Colors.white),
              ),
              onTap: () async {
                try {
                  final pickedFile = await _picker.pickImage(
                    source: ImageSource.camera,
                    maxWidth: 1200,
                    imageQuality: 85,
                  );
                  if (pickedFile != null) {
                    setState(() => _image = File(pickedFile.path));
                  }
                } catch (e) {
                  debugPrint("Error taking photo: $e");
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Error opening camera: $e')),
                    );
                  }
                }
                if (mounted) Navigator.pop(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onMapTap(LatLng position) async {
    setState(() {
      _selectedLocation = position;
    });

    try {
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;
        _addressController.text =
            "${place.street ?? ''}, ${place.subLocality ?? ''}, ${place.locality ?? ''}"
                .trim()
                .replaceAll(RegExp(r'^, |, $'), '');
      }
    } catch (e) {
      debugPrint("Geocoding error: $e");
    }
  }

  Future<void> _openFullScreenPicker() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => LocationPickerPage(
          initialPosition: _selectedLocation ?? _initialCameraPosition,
        ),
      ),
    );

    if (result != null && result is LatLng) {
      _onMapTap(result);
      _mapController?.animateCamera(CameraUpdate.newLatLngZoom(result, 16));
    }
  }

  Future<void> _saveGarage() async {
    if (!_formKey.currentState!.validate() ||
        _image == null ||
        _selectedLocation == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please fill all fields, select an image, and pin the location on the map',
          ),
        ),
      );
      return;
    }

    // Verify image exists locally
    if (!_image!.existsSync()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selected image file not found. Please pick it again.'),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // 1. Upload Image with robust pattern
      final fileName = 'garage_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final storageRef = FirebaseStorage.instance
          .ref()
          .child('garage_images')
          .child(fileName);

      debugPrint('Uploading to: ${storageRef.fullPath}');

      // Start upload
      final uploadTask = storageRef.putFile(
        _image!,
        SettableMetadata(contentType: 'image/jpeg'),
      );

      // Wait for completion
      final TaskSnapshot snapshot = await uploadTask;

      // Verify success before getting URL
      if (snapshot.state == TaskState.success) {
        final imageUrl = await snapshot.ref.getDownloadURL();
        debugPrint('Upload successful. URL: $imageUrl');

        // 2. Save to Firestore
        final user = FirebaseAuth.instance.currentUser;
        await FirebaseFirestore.instance.collection('garages').add({
          'name': _nameController.text.trim(),
          'latitude': _selectedLocation!.latitude,
          'longitude': _selectedLocation!.longitude,
          'address': _addressController.text.trim(),
          'socialMedia': _socialMediaController.text.trim(),
          'phoneNumber': _phoneController.text.trim(),
          'imageUrl': imageUrl,
          'ownerId': user?.uid, // Added owner ID
          'rating': '0.0',
          'isOpen': true,
          'status': 'Open now',
          'createdAt': FieldValue.serverTimestamp(),
          'searchName': _nameController.text
              .toLowerCase()
              .trim(), // For searching
        });

        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Garage added successfully!'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        throw Exception('Upload failed with state: ${snapshot.state}');
      }
    } catch (e) {
      debugPrint('Error saving garage: $e');
      if (mounted) {
        String errorMessage = 'An error occurred';
        if (e is FirebaseException) {
          errorMessage = 'Storage error: ${e.message} (Code: ${e.code})';
          if (e.code == 'object-not-found') {
            errorMessage =
                'The file was not found in storage after upload. Please try again.';
          }
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF010813),
      appBar: AppBar(
        title: const Text('Add New Garage'),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: Colors.pinkAccent),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Image Picker
                    GestureDetector(
                      onTap: _pickImage,
                      child: Container(
                        height: 200,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1F2B),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: _image != null
                            ? ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Image.file(_image!, fit: BoxFit.cover),
                              )
                            : const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.add_a_photo,
                                    color: Colors.white54,
                                    size: 50,
                                  ),
                                  SizedBox(height: 10),
                                  Text(
                                    'Tap to add picture',
                                    style: TextStyle(color: Colors.white54),
                                  ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 25),

                    // Map Selection
                    const Text(
                      'Pin Location on Map',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 350,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.pinkAccent.withValues(alpha: 0.3),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Stack(
                          children: [
                            GestureDetector(
                              onPanDown: (_) => _openFullScreenPicker(),
                              onTap: _openFullScreenPicker,
                              child: AbsorbPointer(
                                child: GoogleMap(
                                  initialCameraPosition: CameraPosition(
                                    target:
                                        _selectedLocation ??
                                        _initialCameraPosition,
                                    zoom: 13,
                                  ),
                                  onMapCreated: (controller) =>
                                      _mapController = controller,
                                  markers: _selectedLocation != null
                                      ? {
                                          Marker(
                                            markerId: const MarkerId(
                                              'selected',
                                            ),
                                            position: _selectedLocation!,
                                          ),
                                        }
                                      : {},
                                  myLocationEnabled: true,
                                  myLocationButtonEnabled: false,
                                  zoomControlsEnabled: false,
                                ),
                              ),
                            ),
                            // Full Screen Button
                            Positioned(
                              bottom: 10,
                              right: 10,
                              child: FloatingActionButton.small(
                                heroTag: 'fullscreen',
                                backgroundColor: Colors.pinkAccent,
                                onPressed: _openFullScreenPicker,
                                child: const Icon(
                                  Icons.fullscreen_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            // Info Overlay
                            Positioned(
                              top: 10,
                              left: 10,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  'Tap to open full screen map',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 15),
                    _buildTextField(
                      _addressController,
                      'Address (Auto-filled)',
                      Icons.map_rounded,
                      readOnly: true,
                    ),
                    const SizedBox(height: 15),
                    _buildTextField(
                      _nameController,
                      'Garage Name',
                      Icons.garage,
                    ),
                    const SizedBox(height: 15),
                    _buildTextField(
                      _socialMediaController,
                      'Social Media Link',
                      Icons.link,
                    ),
                    const SizedBox(height: 15),
                    _buildTextField(
                      _phoneController,
                      'Phone Number',
                      Icons.phone,
                    ),
                    const SizedBox(height: 30),
                    SizedBox(
                      width: double.infinity,
                      height: 55,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.pinkAccent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(15),
                          ),
                        ),
                        onPressed: _saveGarage,
                        child: const Text(
                          'Save Garage',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 50),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool readOnly = false,
  }) {
    return TextFormField(
      controller: controller,
      readOnly: readOnly,
      style: const TextStyle(color: Colors.white),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Colors.white54),
        prefixIcon: Icon(icon, color: Colors.pinkAccent),
        filled: true,
        fillColor: const Color(0xFF1A1F2B),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: BorderSide.none,
        ),
      ),
      validator: (val) => val == null || val.isEmpty ? 'Field required' : null,
    );
  }
}
