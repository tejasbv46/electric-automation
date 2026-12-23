import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/public_camera_models.dart';

class CameraSourcesResponse {
  final int totalInCatalog;
  final int matchedCount;
  final CameraCatalogSummary summary;
  final CameraCatalogSummary catalogSummary;
  final List<PublicCamera> cameras;

  const CameraSourcesResponse({
    required this.totalInCatalog,
    required this.matchedCount,
    required this.summary,
    required this.catalogSummary,
    required this.cameras,
  });
}

class NearbyCamerasResponse {
  final int count;
  final bool inIndia;
  final String? coverageNotice;
  final List<PublicCamera> cameras;

  const NearbyCamerasResponse({
    required this.count,
    required this.inIndia,
    this.coverageNotice,
    required this.cameras,
  });
}

class StreetLevelResponse {
  final int count;
  final String disclaimer;
  final List<StreetLevelPhoto> photos;

  const StreetLevelResponse({
    required this.count,
    required this.disclaimer,
    required this.photos,
  });
}

class PublicCameraService {
  String _baseUrl;
  final http.Client _client;

  PublicCameraService({
    String? baseUrl,
    http.Client? client,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl ?? defaultBaseUrl()),
        _client = client ?? http.Client();

  String get baseUrl => _baseUrl;

  void setBaseUrl(String next) {
    _baseUrl = _normalizeBaseUrl(next);
  }

  static String defaultBaseUrl() {
    if (kIsWeb) {
      final host = Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost';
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

  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) trimmed = defaultBaseUrl();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  String resolveMediaUrl(String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    final cleanPath = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
    return '$_baseUrl$cleanPath';
  }

  Future<Map<String, dynamic>> fetchHealth() async {
    final uri = Uri.parse('$_baseUrl/api/cctv/health');
    final resp = await _client.get(uri).timeout(const Duration(seconds: 25));
    if (resp.statusCode != 200) {
      throw Exception('Backend returned HTTP ${resp.statusCode}');
    }
    return jsonDecode(resp.body) as Map<String, dynamic>;
  }

  Future<CameraSourcesResponse> fetchSources({
    String? query,
    String? country,
    String? provider,
    CameraFeedFilter filter = CameraFeedFilter.all,
    int limit = 10000,
    bool refresh = false,
  }) async {
    final params = <String, String>{
      'limit': '$limit',
    };
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (country != null && country.isNotEmpty && country != 'All') {
      params['country'] = country;
    }
    if (provider != null && provider.isNotEmpty && provider != 'All') {
      params['provider'] = provider;
    }
    switch (filter) {
      case CameraFeedFilter.liveVideo:
        params['feedType'] = 'video';
      case CameraFeedFilter.stillImages:
        params['feedType'] = 'still';
      case CameraFeedFilter.online:
        params['status'] = 'online';
      case CameraFeedFilter.offline:
        params['status'] = 'offline';
      case CameraFeedFilter.all:
        break;
    }
    if (refresh) params['refresh'] = '1';

    final uri = Uri.parse('$_baseUrl/api/cctv/sources')
        .replace(queryParameters: params);
    http.Response resp;
    try {
      resp = await _client.get(uri).timeout(const Duration(seconds: 45));
    } catch (e) {
      if (kIsWeb && _baseUrl == 'http://localhost:3001') {
        final fallback = Uri.parse('http://127.0.0.1:3001/api/cctv/sources')
            .replace(queryParameters: params);
        resp = await _client.get(fallback).timeout(const Duration(seconds: 45));
        _baseUrl = 'http://127.0.0.1:3001';
      } else {
        rethrow;
      }
    }
    if (resp.statusCode != 200) {
      throw Exception('Failed to load camera catalog (HTTP ${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final list = (data['cameras'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(PublicCamera.fromJson)
        .toList();

    return CameraSourcesResponse(
      totalInCatalog: (data['totalInCatalog'] as num?)?.toInt() ?? list.length,
      matchedCount: (data['matchedCount'] as num?)?.toInt() ?? list.length,
      summary: CameraCatalogSummary.fromJson(
        (data['summary'] as Map<String, dynamic>?) ?? const {},
      ),
      catalogSummary: CameraCatalogSummary.fromJson(
        (data['catalogSummary'] as Map<String, dynamic>?) ?? const {},
      ),
      cameras: list,
    );
  }

  Future<NearbyCamerasResponse> fetchNearby({
    required double lat,
    required double lon,
    double radiusKm = 35,
    int limit = 40,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/cctv/nearby').replace(
      queryParameters: {
        'lat': lat.toStringAsFixed(6),
        'lon': lon.toStringAsFixed(6),
        'radiusKm': radiusKm.toString(),
        'limit': '$limit',
      },
    );
    final resp = await _client.get(uri).timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      throw Exception('Nearby discovery failed (HTTP ${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return NearbyCamerasResponse(
      count: (data['count'] as num?)?.toInt() ?? 0,
      inIndia: data['inIndia'] == true,
      coverageNotice: data['coverageNotice']?.toString(),
      cameras: (data['cameras'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(PublicCamera.fromJson)
          .toList(),
    );
  }

  Future<PublicCamera?> fetchCameraStatus(String cameraId) async {
    final uri =
        Uri.parse('$_baseUrl/api/cctv/camera/${Uri.encodeComponent(cameraId)}');
    final resp = await _client.get(uri).timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) return null;
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final raw = data['camera'];
    return raw is Map<String, dynamic> ? PublicCamera.fromJson(raw) : null;
  }

  Future<List<GeocodedPlace>> geocode(String query) async {
    if (query.trim().length < 2) return const [];
    final uri = Uri.parse('$_baseUrl/api/geocode').replace(
      queryParameters: {'q': query.trim(), 'limit': '7'},
    );
    final resp = await _client.get(uri).timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return const [];
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return (data['results'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(GeocodedPlace.fromJson)
        .toList();
  }

  Future<StreetLevelResponse> fetchStreetLevelNearby({
    required double lat,
    required double lon,
    int radiusM = 500,
  }) async {
    final uri = Uri.parse('$_baseUrl/api/street-level/nearby').replace(
      queryParameters: {
        'lat': lat.toStringAsFixed(6),
        'lon': lon.toStringAsFixed(6),
        'radiusM': '$radiusM',
      },
    );
    final resp = await _client.get(uri).timeout(const Duration(seconds: 14));
    if (resp.statusCode != 200) {
      throw Exception('Street-level lookup failed (HTTP ${resp.statusCode})');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return StreetLevelResponse(
      count: (data['count'] as num?)?.toInt() ?? 0,
      disclaimer: data['disclaimer']?.toString() ??
          'Crowdsourced street-level imagery (NOT live CCTV).',
      photos: (data['photos'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(StreetLevelPhoto.fromJson)
          .toList(),
    );
  }
}
