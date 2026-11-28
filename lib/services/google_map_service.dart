import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../models/place_details.dart';
import '../models/route_info.dart';

class GoogleMapService {
  static const String apiKey = "AIzaSyA9rpR_DHnl_bBfEE_JGdvGX-xPKA_1mw4";

  static Future<List<dynamic>> searchPlaces({
    required String input,
    required LatLng currentLocation,
  }) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/autocomplete/json?'
      'input=${Uri.encodeComponent(input)}'
      '&location=${currentLocation.latitude},${currentLocation.longitude}'
      '&radius=50000'
      '&key=$apiKey',
    );

    final response = await http.get(url);
    if (response.statusCode != 200) return [];

    final data = jsonDecode(response.body);
    if (data['status'] != 'OK') return [];

    return data['predictions'];
  }

  static Future<PlaceDetails?> getPlaceDetails(String placeId) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/details/json?'
      'place_id=$placeId'
      '&fields=geometry,name,formatted_address'
      '&key=$apiKey',
    );

    final response = await http.get(url);
    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    if (data["status"] != "OK") return null;

    final result = data["result"];
    final location = result["geometry"]["location"];

    return PlaceDetails(
      location: LatLng(location["lat"], location["lng"]),
      name: result["name"] ?? "",
      address: result["formatted_address"] ?? "",
    );
  }

  static Future<RouteInfo?> getDirections({
    required LatLng origin,
    required LatLng destination,
  }) async {
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/directions/json?'
      'origin=${origin.latitude},${origin.longitude}'
      '&destination=${destination.latitude},${destination.longitude}'
      '&key=$apiKey',
    );

    final response = await http.get(url);
    if (response.statusCode != 200) return null;

    final data = jsonDecode(response.body);
    if (data["status"] != "OK") return null;

    final route = data["routes"][0];
    final leg = route["legs"][0];
    final encoded = route["overview_polyline"]["points"];

    return RouteInfo(
      distance: leg["distance"]["text"],
      duration: leg["duration"]["text"],
      points: _decodePolyline(encoded),
    );
  }

  static List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> points = [];
    int index = 0;
    int lat = 0;
    int lng = 0;

    while (index < encoded.length) {
      int b;
      int shift = 0;
      int result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return points;
  }
}
