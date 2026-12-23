import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/tv_models.dart';

class GatewayResponse {
  final bool ok;
  final int status;
  final Map<String, dynamic> data;
  final String? error;

  const GatewayResponse({
    required this.ok,
    required this.status,
    required this.data,
    this.error,
  });
}

class TvGatewayClient {
  static const _urlKey = 'elly_tv_gateway_url';
  static const _pinKey = 'elly_tv_gateway_token';

  final http.Client _client;
  String _gatewayUrl = defaultGatewayUrl();
  String _gatewayPin = '';
  bool _authBlocked = false;

  TvGatewayClient({http.Client? client}) : _client = client ?? http.Client();

  String get gatewayUrl => _gatewayUrl;
  String get gatewayPin => _gatewayPin;
  bool get isAuthBlocked => _authBlocked;

  static String defaultGatewayUrl() {
    if (kIsWeb) {
      final host = Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost';
      if (host == 'localhost' || host == '127.0.0.1') {
        return 'http://$host:3001';
      }
      return '';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3001';
    }
    return 'http://localhost:3001';
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final savedUrl = prefs.getString(_urlKey)?.trim();
    if (savedUrl != null && savedUrl.isNotEmpty) {
      _gatewayUrl = _normalizeUrl(savedUrl);
    }
    _gatewayPin = prefs.getString(_pinKey)?.trim() ?? '';
  }

  Future<void> setGatewayUrl(String url) async {
    _authBlocked = false;
    final clean = _normalizeUrl(url);
    _gatewayUrl = clean;
    final prefs = await SharedPreferences.getInstance();
    if (clean.isEmpty) {
      await prefs.remove(_urlKey);
    } else {
      await prefs.setString(_urlKey, clean);
    }
  }

  Future<void> setGatewayPin(String pin) async {
    _authBlocked = false;
    final clean = pin.trim();
    _gatewayPin = clean;
    final prefs = await SharedPreferences.getInstance();
    if (clean.isEmpty) {
      await prefs.remove(_pinKey);
    } else {
      await prefs.setString(_pinKey, clean);
    }
  }

  static String _normalizeUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  Future<bool> isReachable({Duration timeout = const Duration(seconds: 2)}) async {
    if (_gatewayUrl.isEmpty) return false;
    try {
      final res = await _client
          .get(Uri.parse('$_gatewayUrl/api/health'))
          .timeout(timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<String?> fetchLocalPin() async {
    final res = await call('/api/auth/info', method: 'GET');
    if (res.ok && res.data['pin'] != null) {
      return res.data['pin'].toString();
    }
    return null;
  }

  Future<List<TvDiscoveryCandidate>> discoverTvs() async {
    final res = await call('/api/tv/discover', method: 'GET', timeout: const Duration(seconds: 6));
    if (!res.ok) return [];
    final raw = res.data['devices'] as List<dynamic>? ?? [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(TvDiscoveryCandidate.fromJson)
        .toList();
  }

  Future<GatewayResponse> call(
    String path, {
    String method = 'POST',
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (_gatewayUrl.isEmpty) {
      return const GatewayResponse(
        ok: false,
        status: 0,
        data: {},
        error: 'PC LAN Gateway URL is not configured (set it in Settings → Gateways).',
      );
    }

    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (_gatewayPin.isNotEmpty) 'X-ELLY-Token': _gatewayPin,
    };

    try {
      final uri = Uri.parse('$_gatewayUrl$path');
      late http.Response resp;
      if (method == 'GET') {
        resp = await _client.get(uri, headers: headers).timeout(timeout);
      } else {
        resp = await _client
            .post(uri, headers: headers, body: jsonEncode(body ?? {}))
            .timeout(timeout);
      }
      Map<String, dynamic> decoded = {};
      try {
        final raw = jsonDecode(resp.body);
        if (raw is Map<String, dynamic>) decoded = raw;
      } catch (_) {}

      if (resp.statusCode == 401 || resp.statusCode == 429) {
        _authBlocked = true;
      } else if (resp.statusCode >= 200 && resp.statusCode < 300) {
        _authBlocked = false;
      }

      return GatewayResponse(
        ok: resp.statusCode >= 200 && resp.statusCode < 300 && decoded['ok'] != false,
        status: resp.statusCode,
        data: decoded,
        error: decoded['error']?.toString(),
      );
    } catch (e) {
      return GatewayResponse(
        ok: false,
        status: 0,
        data: {},
        error: 'Gateway unreachable: $e',
      );
    }
  }

  void close() => _client.close();
}
