class Garage {
  final String id;
  final String name;
  final String rating;
  final String distance;
  final String status;
  final String imagePath;
  final String? photoUrl;
  final bool isOpen;
  final double latitude;
  final double longitude;
  final String? socialMedia;
  final String? phoneNumber;

  Garage({
    required this.id,
    required this.name,
    required this.rating,
    required this.distance,
    required this.status,
    required this.imagePath,
    this.photoUrl,
    required this.isOpen,
    required this.latitude,
    required this.longitude,
    this.socialMedia,
    this.phoneNumber,
  });
}
