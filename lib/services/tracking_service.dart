import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class TrackingBounds {
  final double south, west, north, east;
  const TrackingBounds(this.south, this.west, this.north, this.east);

  Map<String, String> get query => {
    'south': south.toStringAsFixed(3),
    'west': west.toStringAsFixed(3),
    'north': north.toStringAsFixed(3),
    'east': east.toStringAsFixed(3),
  };
}

class TrackedVehicle {
  final String id, name;
  final double lat, lon;
  final double? heading, speedMps, speedKnots, altitudeM;
  final int? timestamp;
  final bool isShip, onGround;
  const TrackedVehicle({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
    required this.isShip,
    this.heading,
    this.speedMps,
    this.speedKnots,
    this.altitudeM,
    this.timestamp,
    this.onGround = false,
  });

  factory TrackedVehicle.fromJson(
    Map<String, dynamic> json, {
    required bool isShip,
  }) {
    double? number(String key) => (json[key] as num?)?.toDouble();
    final lat = number('lat'), lon = number('lon');
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      throw const FormatException('Invalid position');
    }
    return TrackedVehicle(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      lat: lat,
      lon: lon,
      isShip: isShip,
      heading: number('heading'),
      speedMps: number('speedMps'),
      speedKnots: number('speedKnots'),
      altitudeM: number('altitudeM'),
      timestamp: (json['timestamp'] as num?)?.toInt(),
      onGround: json['onGround'] == true,
    );
  }
}

class TrackingResult {
  final List<TrackedVehicle> items;
  final String? status;
  const TrackingResult(this.items, this.status);
}

class TrackingService {
  final http.Client client;
  final String baseUrl;
  TrackingService({http.Client? client, String? baseUrl})
    : client = client ?? http.Client(),
      baseUrl = baseUrl ?? _defaultUrl();

  static String _defaultUrl() {
    if (kIsWeb) {
      final host = Uri.base.host.isEmpty ? 'localhost' : Uri.base.host;
      if (host == 'localhost' || host == '127.0.0.1') {
        return 'http://$host:3001';
      }
      return Uri.base.origin;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3001';
    }
    return 'http://localhost:3001';
  }

  Future<TrackingResult> fetch(
    TrackingBounds bounds, {
    required bool ships,
  }) async {
    final uri = Uri.parse(
      '$baseUrl/api/tracking/${ships ? 'ships' : 'flights'}',
    ).replace(queryParameters: bounds.query);
    final response = await client.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw Exception('Tracking backend returned HTTP ${response.statusCode}');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>)
        .map(
          (e) =>
              TrackedVehicle.fromJson(e as Map<String, dynamic>, isShip: ships),
        )
        .toList();
    return TrackingResult(items, data['status'] as String?);
  }

  void close() => client.close();
}
