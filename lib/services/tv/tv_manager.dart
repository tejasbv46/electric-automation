import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/tv_models.dart';
import '../tv_services.dart';
import 'gateway_client.dart';

class TvPairOutcome {
  final bool ok;
  final bool needsPin;
  final bool needsPromptAccept;
  final String? message;
  final String? error;

  const TvPairOutcome({
    required this.ok,
    this.needsPin = false,
    this.needsPromptAccept = false,
    this.message,
    this.error,
  });
}

class TvManager extends ChangeNotifier {
  static const _profilesKey = 'elly_tv_profiles_v2';
  static const _activeIdKey = 'elly_active_tv_id';

  final TvGatewayClient gateway;
  final http.Client _http;

  List<TvDeviceProfile> _tvs = [];
  String? _activeTvId;
  List<TvDiscoveryCandidate> _discovered = [];
  final List<TvActivityEntry> _logs = [];
  TvSmartInfo? _smartInfo;
  bool? _gatewayOnline;
  bool _scanning = false;
  bool _checkingTv = false;
  bool _tvReachable = false;
  String? _lastError;

  TvManager({TvGatewayClient? gateway, http.Client? client})
      : gateway = gateway ?? TvGatewayClient(),
        _http = client ?? http.Client();

  List<TvDeviceProfile> get tvs => List.unmodifiable(_tvs);
  TvDeviceProfile? get activeTv {
    if (_tvs.isEmpty) return null;
    if (_activeTvId != null) {
      for (final tv in _tvs) {
        if (tv.id == _activeTvId) return tv;
      }
    }
    return _tvs.first;
  }

  List<TvDiscoveryCandidate> get discovered => List.unmodifiable(_discovered);
  List<TvActivityEntry> get logs => List.unmodifiable(_logs);
  TvSmartInfo? get smartInfo => _smartInfo;
  bool? get gatewayOnline => _gatewayOnline;
  bool get scanning => _scanning;
  bool get checkingTv => _checkingTv;
  bool get tvReachable => _tvReachable;
  String? get lastError => _lastError;

  Future<void> init() async {
    await gateway.init();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profilesKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw) as List<dynamic>;
        _tvs = list
            .whereType<Map<String, dynamic>>()
            .map(TvDeviceProfile.fromJson)
            .toList();
      } catch (_) {}
    }

    // Migrate legacy single-TV prefs if needed
    if (_tvs.isEmpty) {
      final legacyIp = prefs.getString('tv_ip') ?? prefs.getString('panasonic_ip');
      if (legacyIp != null && legacyIp.isNotEmpty) {
        final brandName = prefs.getString('tv_brand');
        final brand = TvBrandId.values.firstWhere(
          (b) => b.name == brandName,
          orElse: () => TvBrandId.panasonic,
        );
        _tvs = [
          TvDeviceProfile(
            id: 'legacy-tv-1',
            name: '${tvBrandMetaMap[brand]?.shortLabel ?? "Smart"} TV',
            brand: brand,
            ipAddress: legacyIp,
            port: tvBrandMetaMap[brand]?.defaultPort,
            transport: kIsWeb ? TvTransport.gateway : TvTransport.wifi,
            paired: true,
            verified: true,
          ),
        ];
        await _persist();
      }
    }

    _activeTvId = prefs.getString(_activeIdKey) ?? (_tvs.isNotEmpty ? _tvs.first.id : null);
    notifyListeners();
    unawaited(checkGateway());
    if (activeTv != null) {
      unawaited(checkActiveTvReachable());
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_profilesKey, jsonEncode(_tvs.map((e) => e.toJson()).toList()));
    if (_activeTvId != null) {
      await prefs.setString(_activeIdKey, _activeTvId!);
    } else {
      await prefs.remove(_activeIdKey);
    }
  }

  void _log(String source, String text, {bool ok = true}) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    _logs.insert(0, TvActivityEntry(time: '$hh:$mm:$ss', source: source, text: text, ok: ok));
    if (_logs.length > 200) _logs.removeLast();
    if (!ok) _lastError = text;
    notifyListeners();
  }

  Future<bool> checkGateway() async {
    _gatewayOnline = await gateway.isReachable();
    if (_gatewayOnline == true && gateway.gatewayPin.isEmpty) {
      final pin = await gateway.fetchLocalPin();
      if (pin != null && pin.isNotEmpty) {
        await gateway.setGatewayPin(pin);
      }
    }
    notifyListeners();
    return _gatewayOnline ?? false;
  }

  Future<void> selectTv(String id) async {
    _activeTvId = id;
    _smartInfo = null;
    await _persist();
    notifyListeners();
    unawaited(checkActiveTvReachable());
  }

  Future<void> saveTv(TvDeviceProfile profile, {bool makeActive = true}) async {
    final idx = _tvs.indexWhere((t) => t.id == profile.id);
    if (idx >= 0) {
      _tvs[idx] = profile;
    } else {
      _tvs.add(profile);
    }
    if (makeActive) _activeTvId = profile.id;
    await _persist();
    _log('TV Setup', 'Saved ${profile.name} (${profile.brand.name})');
    notifyListeners();
  }

  Future<void> removeTv(String id) async {
    _tvs.removeWhere((t) => t.id == id);
    if (_activeTvId == id) {
      _activeTvId = _tvs.isNotEmpty ? _tvs.first.id : null;
      _smartInfo = null;
    }
    await _persist();
    notifyListeners();
  }

  Future<void> markActiveVerified(bool verified) async {
    final tv = activeTv;
    if (tv == null) return;
    await saveTv(tv.copyWith(verified: verified, paired: verified ? true : tv.paired));
  }

  Future<void> scanForTvs() async {
    _scanning = true;
    _discovered = [];
    notifyListeners();

    try {
      final found = <String, TvDiscoveryCandidate>{};

      // 1) PC LAN Gateway SSDP + mDNS discovery
      if (await checkGateway()) {
        final gwList = await gateway.discoverTvs();
        for (final c in gwList) {
          found['${c.brand.name}:${c.ipAddress ?? c.id}'] = c;
        }
      }

      // 2) Direct Wi-Fi fallback (Android/Desktop) when gateway found nothing
      if (!kIsWeb && found.isEmpty) {
        final samsungIp = await TvDiscoveryService.autoDiscoverSamsungTV();
        if (samsungIp != null) {
          found['samsung:$samsungIp'] = TvDiscoveryCandidate(
            id: 'samsung:$samsungIp',
            name: 'Samsung TV ($samsungIp)',
            brand: TvBrandId.samsung,
            ipAddress: samsungIp,
            port: 8002,
            transport: TvTransport.wifi,
            source: 'subnet',
            confirmed: true,
          );
        }
        final panaIp = await TvDiscoveryService.autoDiscoverPanasonicTV();
        if (panaIp != null) {
          found['panasonic:$panaIp'] = TvDiscoveryCandidate(
            id: 'panasonic:$panaIp',
            name: 'Panasonic Viera ($panaIp)',
            brand: TvBrandId.panasonic,
            ipAddress: panaIp,
            port: 55000,
            transport: TvTransport.wifi,
            source: 'subnet',
            confirmed: true,
          );
        }
      }

      _discovered = found.values.toList();
      _log('Scanner', 'Scan finished: ${_discovered.length} TV(s) found', ok: true);
    } catch (e) {
      _log('Scanner', 'Scan failed: $e', ok: false);
    } finally {
      _scanning = false;
      notifyListeners();
    }
  }

  void cancelScan() {
    _scanning = false;
    notifyListeners();
  }

  Future<bool> checkActiveTvReachable() async {
    final tv = activeTv;
    if (tv == null) {
      _tvReachable = false;
      notifyListeners();
      return false;
    }
    _checkingTv = true;
    notifyListeners();

    bool ok = false;
    if (tv.brand == TvBrandId.bluetoothHid || tv.brand == TvBrandId.irBlaster) {
      ok = tv.paired;
    } else if (tv.ipAddress != null && tv.ipAddress!.isNotEmpty) {
      final gwOk = await checkGateway();
      if (gwOk) {
        if (tv.brand == TvBrandId.roku) {
          final r = await gateway.call('/api/tv/http-proxy', body: {
            'url': 'http://${tv.ipAddress}:${tv.port ?? 8060}/query/device-info',
            'method': 'GET',
          });
          ok = r.ok;
        } else if (tv.brand == TvBrandId.samsung) {
          final r = await gateway.call('/api/tv/samsung/info', body: {'ip': tv.ipAddress, 'port': 8001});
          ok = r.ok;
        } else if (tv.brand == TvBrandId.lg) {
          final r = await gateway.call('/api/tv/lg/info', body: {'ip': tv.ipAddress, 'port': tv.port ?? 3001, 'clientKey': tv.authToken});
          ok = r.ok;
        } else {
          ok = tv.paired;
        }
      }
    }

    _checkingTv = false;
    _tvReachable = ok;
    notifyListeners();
    return ok;
  }

  Future<TvPairOutcome> pairTv(TvDeviceProfile tv, {String? pin, String? psk, bool finishPin = false}) async {
    final ip = tv.ipAddress?.trim() ?? '';
    if (tv.brand == TvBrandId.bluetoothHid || tv.brand == TvBrandId.irBlaster) {
      await saveTv(tv.copyWith(paired: true));
      return const TvPairOutcome(ok: true, message: 'Saved! Tap Test Vol+ to confirm.');
    }
    if (ip.isEmpty) {
      return const TvPairOutcome(ok: false, error: 'TV IP address is required.');
    }

    // Check gateway availability
    final gwOk = await checkGateway();
    if (!gwOk && (kIsWeb || tv.brand == TvBrandId.googletv || tv.brand == TvBrandId.vizio || tv.brand == TvBrandId.sony || tv.brand == TvBrandId.lg)) {
      return const TvPairOutcome(
        ok: false,
        error: 'PC LAN Gateway is offline. Start backend (npm start) and connect in Settings → Gateways.',
      );
    }

    if (tv.brand == TvBrandId.lg) {
      final res = await gateway.call('/api/tv/lg/pair', body: {'ip': ip, 'port': tv.port ?? 3001}, timeout: const Duration(seconds: 12));
      if (res.ok) {
        final key = res.data['clientKey']?.toString();
        await saveTv(tv.copyWith(paired: true, authToken: key, transport: TvTransport.gateway));
        _log('LG Pair', 'Paired with LG TV at $ip');
        return const TvPairOutcome(ok: true, message: 'LG TV paired! Tap Test Vol+ to confirm.');
      }
      _log('LG Pair', res.error ?? 'LG pairing failed', ok: false);
      return TvPairOutcome(ok: false, error: res.error ?? 'Accept the prompt on your LG TV and try again.');
    }

    if (tv.brand == TvBrandId.samsung) {
      // Send INFO overlay instead of RETURN so we don't exit user's screen
      final res = await gateway.call('/api/tv/samsung/command', body: {
        'ip': ip,
        'port': tv.port ?? 8002,
        'keyCommand': 'KEY_INFO',
        if (tv.authToken != null) 'token': tv.authToken,
      });
      if (res.ok) {
        final token = res.data['token']?.toString() ?? tv.authToken;
        await saveTv(tv.copyWith(paired: true, authToken: token, transport: TvTransport.gateway));
        _log('Samsung Pair', 'Paired with Samsung TV at $ip');
        return const TvPairOutcome(ok: true, message: 'Samsung TV paired! Tap Test Vol+ to confirm.');
      }
      _log('Samsung Pair', res.error ?? 'Samsung pairing failed', ok: false);
      return TvPairOutcome(ok: false, error: res.error ?? 'Accept "Allow ELLY" on Samsung TV.');
    }

    if (tv.brand == TvBrandId.googletv || tv.brand == TvBrandId.hisense) {
      if (!finishPin) {
        final res = await gateway.call('/api/tv/googletv/pair-start', body: {'ip': ip, 'port': 6467});
        if (res.ok) {
          return const TvPairOutcome(ok: true, needsPin: true, message: 'Enter the 6-character code shown on your Google TV.');
        }
        return TvPairOutcome(ok: false, error: res.error ?? 'Could not start Google TV pairing.');
      } else {
        final res = await gateway.call('/api/tv/googletv/pair-finish', body: {'ip': ip, 'pin': (pin ?? '').trim()});
        if (res.ok) {
          await saveTv(tv.copyWith(paired: true, transport: TvTransport.gateway));
          _log('Google TV Pair', 'Paired with Google TV at $ip');
          return const TvPairOutcome(ok: true, message: 'Google TV paired! Tap Test Vol+ to confirm.');
        }
        return TvPairOutcome(ok: false, needsPin: true, error: res.error ?? 'Invalid PIN. Try again.');
      }
    }

    if (tv.brand == TvBrandId.vizio) {
      if (!finishPin) {
        final res = await gateway.call('/api/tv/vizio/pair-start', body: {'ip': ip, 'port': tv.port ?? 7345});
        if (res.ok) {
          return const TvPairOutcome(ok: true, needsPin: true, message: 'Enter the 4-digit PIN shown on your Vizio TV.');
        }
        return TvPairOutcome(ok: false, error: res.error ?? 'Could not start Vizio pairing.');
      } else {
        final res = await gateway.call('/api/tv/vizio/pair-finish', body: {'ip': ip, 'port': tv.port ?? 7345, 'pin': (pin ?? '').trim()});
        if (res.ok) {
          await saveTv(tv.copyWith(paired: true, authToken: res.data['authToken']?.toString(), transport: TvTransport.gateway));
          return const TvPairOutcome(ok: true, message: 'Vizio paired!');
        }
        return TvPairOutcome(ok: false, needsPin: true, error: res.error ?? 'Invalid Vizio PIN.');
      }
    }

    if (tv.brand == TvBrandId.sony) {
      final cleanPsk = (psk ?? tv.psk ?? '').trim();
      if (cleanPsk.isEmpty) {
        return const TvPairOutcome(ok: false, error: 'Enter the Pre-Shared Key (PSK) from Sony Bravia IP Control settings.');
      }
      await saveTv(tv.copyWith(paired: true, psk: cleanPsk, transport: TvTransport.gateway));
      return const TvPairOutcome(ok: true, message: 'Sony Bravia saved! Tap Test Vol+ to confirm.');
    }

    // Panasonic / Roku / Philips
    await saveTv(tv.copyWith(paired: true, transport: gwOk ? TvTransport.gateway : TvTransport.wifi));
    return const TvPairOutcome(ok: true, message: 'TV saved! Tap Test Vol+ to confirm.');
  }

  Future<bool> sendKey(TvKeyId key) async {
    final tv = activeTv;
    if (tv == null) {
      _log('Remote', 'No active TV selected', ok: false);
      return false;
    }

    if (tv.brand == TvBrandId.irBlaster && tv.ipAddress != null) {
      final url = 'http://${tv.ipAddress}:${tv.port ?? 80}/ir/send?key=${Uri.encodeComponent(key.wireName)}';
      final res = await gateway.call('/api/tv/http-proxy', body: {'url': url, 'method': 'POST'});
      _log('IR Blaster', '${key.label}: ${res.ok ? "sent" : res.error}', ok: res.ok);
      return res.ok;
    }

    final ip = tv.ipAddress ?? '';
    if (ip.isEmpty) {
      _log(tv.name, 'Missing IP address', ok: false);
      return false;
    }

    GatewayResponse res;
    switch (tv.brand) {
      case TvBrandId.panasonic:
        final cmd = panasonicKeys[key.wireName] ?? 'NRC_ENTER-ONOFF';
        res = await gateway.call('/api/tv/panasonic/command', body: {'ip': ip, 'keyCommand': cmd});
        break;

      case TvBrandId.samsung:
        final cmd = samsungKeys[key.wireName] ?? 'KEY_ENTER';
        res = await gateway.call('/api/tv/samsung/command', body: {
          'ip': ip,
          'port': tv.port ?? 8002,
          'keyCommand': cmd,
          if (tv.authToken != null) 'token': tv.authToken,
        });
        break;

      case TvBrandId.lg:
        res = await gateway.call('/api/tv/lg/command', body: {
          'ip': ip,
          'port': tv.port ?? 3001,
          if (tv.authToken != null) 'clientKey': tv.authToken,
          'action': _lgActionForKey(key),
        });
        break;

      case TvBrandId.roku:
        final rokuKey = _rokuKeyForKey(key);
        res = await gateway.call('/api/tv/http-proxy', body: {
          'url': 'http://$ip:${tv.port ?? 8060}/keypress/$rokuKey',
          'method': 'POST',
        });
        break;

      case TvBrandId.googletv:
      case TvBrandId.hisense:
        final code = _androidKeyCodeForKey(key);
        res = await gateway.call('/api/tv/googletv/command', body: {
          'ip': ip,
          'port': tv.port ?? 6466,
          'keyCode': code,
        });
        break;

      case TvBrandId.sony:
        final ircc = _sonyIrccForKey(key);
        final xml = '<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:X_SendIRCC xmlns:u="urn:schemas-sony-com:service:IRCC:1"><IRCCCode>$ircc</IRCCCode></u:X_SendIRCC></s:Body></s:Envelope>';
        res = await gateway.call('/api/tv/http-proxy', body: {
          'url': 'http://$ip:${tv.port ?? 80}/sony/ircc',
          'method': 'POST',
          'headers': {
            'Content-Type': 'text/xml; charset=UTF-8',
            'SOAPACTION': '"urn:schemas-sony-com:service:IRCC:1#X_SendIRCC"',
            if (tv.psk != null) 'X-Auth-PSK': tv.psk,
          },
          'body': xml,
        });
        break;

      case TvBrandId.philips:
        res = await gateway.call('/api/tv/http-proxy', body: {
          'url': 'http://$ip:${tv.port ?? 1925}/1/input/key',
          'method': 'POST',
          'headers': {'Content-Type': 'application/json'},
          'body': jsonEncode({'key': _philipsKeyForKey(key)}),
        });
        break;

      case TvBrandId.vizio:
        res = await gateway.call('/api/tv/http-proxy', body: {
          'url': 'https://$ip:${tv.port ?? 7345}/key_command/',
          'method': 'PUT',
          'insecureTls': true,
          'headers': {
            'Content-Type': 'application/json',
            if (tv.authToken != null) 'AUTH': tv.authToken,
          },
          'body': jsonEncode({
            'KEYLIST': [{'CODESET': 5, 'CODE': _vizioCodeForKey(key), 'ACTION': 'KEYPRESS'}]
          }),
        });
        break;

      case TvBrandId.bluetoothHid:
        res = const GatewayResponse(ok: false, status: 0, data: {}, error: 'Bluetooth HID requires Android native HID connection.');
        break;

      case TvBrandId.irBlaster:
        res = const GatewayResponse(ok: false, status: 0, data: {}, error: 'Missing ESP32 IR IP.');
        break;
    }

    _tvReachable = res.ok;
    _log(tv.name, '${key.label}: ${res.ok ? "OK" : (res.error ?? "HTTP ${res.status}")}', ok: res.ok);
    return res.ok;
  }

  Future<void> loadSmartInfo() async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null) return;
    final ip = tv.ipAddress!;

    if (tv.brand == TvBrandId.lg) {
      final res = await gateway.call('/api/tv/lg/info', body: {
        'ip': ip,
        'port': tv.port ?? 3001,
        if (tv.authToken != null) 'clientKey': tv.authToken,
      });
      if (res.ok) {
        _smartInfo = TvSmartInfo(
          model: res.data['model']?.toString(),
          software: res.data['software']?.toString(),
          volume: (res.data['volume'] as num?)?.toInt(),
          muted: res.data['muted'] as bool?,
          activeApp: res.data['activeApp']?.toString(),
          apps: (res.data['apps'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .map(TvSmartApp.fromJson)
              .toList(),
          inputs: (res.data['inputs'] as List<dynamic>? ?? [])
              .whereType<Map<String, dynamic>>()
              .map(TvSmartInput.fromJson)
              .toList(),
        );
        notifyListeners();
      }
      return;
    }

    if (tv.brand == TvBrandId.roku) {
      final appsRes = await gateway.call('/api/tv/http-proxy', body: {
        'url': 'http://$ip:${tv.port ?? 8060}/query/apps',
        'method': 'GET',
      });
      final apps = <TvSmartApp>[];
      if (appsRes.ok) {
        final body = appsRes.data['body']?.toString() ?? '';
        for (final m in RegExp(r'<app id="([^"]+)"[^>]*>([^<]+)</app>').allMatches(body)) {
          apps.add(TvSmartApp(id: m.group(1)!, name: m.group(2)!));
        }
      }
      _smartInfo = TvSmartInfo(model: 'Roku TV', apps: apps);
      notifyListeners();
      return;
    }

    if (tv.brand == TvBrandId.samsung || tv.brand == TvBrandId.googletv) {
      _smartInfo = TvSmartInfo(
        model: tvBrandMetaMap[tv.brand]?.shortLabel,
        apps: tv.brand == TvBrandId.samsung
            ? const [
                TvSmartApp(id: '111299001912', name: 'YouTube'),
                TvSmartApp(id: '3201907018807', name: 'Netflix'),
                TvSmartApp(id: '3201910019365', name: 'Prime Video'),
                TvSmartApp(id: '3201901017640', name: 'Disney+'),
                TvSmartApp(id: '3201606009684', name: 'Spotify'),
              ]
            : const [
                TvSmartApp(id: 'https://www.youtube.com', name: 'YouTube'),
                TvSmartApp(id: 'https://www.netflix.com', name: 'Netflix'),
                TvSmartApp(id: 'https://app.primevideo.com', name: 'Prime Video'),
                TvSmartApp(id: 'https://www.hotstar.com', name: 'Hotstar'),
                TvSmartApp(id: 'https://open.spotify.com', name: 'Spotify'),
              ],
      );
      notifyListeners();
    }
  }

  Future<bool> launchApp(String appId) async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null) return false;
    final ip = tv.ipAddress!;
    late GatewayResponse res;
    if (tv.brand == TvBrandId.lg) {
      res = await gateway.call('/api/tv/lg/launch', body: {'ip': ip, 'port': tv.port ?? 3001, 'appId': appId, if (tv.authToken != null) 'clientKey': tv.authToken});
    } else if (tv.brand == TvBrandId.samsung) {
      res = await gateway.call('/api/tv/samsung/launch', body: {'ip': ip, 'port': 8001, 'wsPort': 8002, 'appId': appId, if (tv.authToken != null) 'token': tv.authToken});
    } else if (tv.brand == TvBrandId.roku) {
      res = await gateway.call('/api/tv/http-proxy', body: {'url': 'http://$ip:${tv.port ?? 8060}/launch/$appId', 'method': 'POST'});
    } else if (tv.brand == TvBrandId.googletv) {
      res = await gateway.call('/api/tv/googletv/launch', body: {'ip': ip, 'port': tv.port ?? 6466, 'appLink': appId});
    } else {
      return false;
    }
    _log(tv.name, 'Launch $appId: ${res.ok ? "OK" : res.error}', ok: res.ok);
    return res.ok;
  }

  Future<bool> setInput(String inputId) async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null || tv.brand != TvBrandId.lg) return false;
    final res = await gateway.call('/api/tv/lg/input', body: {'ip': tv.ipAddress, 'port': tv.port ?? 3001, 'inputId': inputId, if (tv.authToken != null) 'clientKey': tv.authToken});
    _log(tv.name, 'Switch input $inputId: ${res.ok ? "OK" : res.error}', ok: res.ok);
    return res.ok;
  }

  Future<bool> sendText(String text) async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null || text.isEmpty) return false;
    if (tv.brand == TvBrandId.lg) {
      final res = await gateway.call('/api/tv/lg/text', body: {'ip': tv.ipAddress, 'port': tv.port ?? 3001, 'text': text, if (tv.authToken != null) 'clientKey': tv.authToken});
      _log(tv.name, 'Send text: ${res.ok ? "OK" : res.error}', ok: res.ok);
      return res.ok;
    }
    if (tv.brand == TvBrandId.roku) {
      for (final rune in text.runes) {
        final ch = Uri.encodeComponent(String.fromCharCode(rune));
        await gateway.call('/api/tv/http-proxy', body: {'url': 'http://${tv.ipAddress}:${tv.port ?? 8060}/keypress/Lit_$ch', 'method': 'POST'});
      }
      _log(tv.name, 'Sent text to Roku');
      return true;
    }
    return false;
  }

  Future<bool> sendToast(String message) async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null || tv.brand != TvBrandId.lg || message.isEmpty) return false;
    final res = await gateway.call('/api/tv/lg/toast', body: {'ip': tv.ipAddress, 'port': tv.port ?? 3001, 'message': message, if (tv.authToken != null) 'clientKey': tv.authToken});
    _log(tv.name, 'TV popup: ${res.ok ? "sent" : res.error}', ok: res.ok);
    return res.ok;
  }

  Future<void> sendPointerMove(double dx, double dy) async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null || tv.brand != TvBrandId.lg) return;
    await gateway.call('/api/tv/lg/command', body: {
      'ip': tv.ipAddress,
      'port': tv.port ?? 3001,
      if (tv.authToken != null) 'clientKey': tv.authToken,
      'action': {'kind': 'pointer_move', 'dx': dx.round(), 'dy': dy.round()},
    });
  }

  Future<void> sendPointerClick() async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null || tv.brand != TvBrandId.lg) return;
    await gateway.call('/api/tv/lg/command', body: {
      'ip': tv.ipAddress,
      'port': tv.port ?? 3001,
      if (tv.authToken != null) 'clientKey': tv.authToken,
      'action': {'kind': 'pointer_click'},
    });
  }

  Future<bool> learnIrButton(String keyWireName) async {
    final tv = activeTv;
    if (tv == null || tv.ipAddress == null || tv.brand != TvBrandId.irBlaster) return false;
    final res = await gateway.call('/api/tv/http-proxy', body: {
      'url': 'http://${tv.ipAddress}:${tv.port ?? 80}/ir/learn?key=${Uri.encodeComponent(keyWireName)}',
      'method': 'POST',
    }, timeout: const Duration(seconds: 12));
    _log('IR Learn', '$keyWireName: ${res.ok ? "learned" : res.error}', ok: res.ok);
    return res.ok;
  }

  Future<bool> wakeActiveTv() async {
    final tv = activeTv;
    if (tv == null || tv.macAddress == null || tv.macAddress!.isEmpty) return false;
    final res = await gateway.call('/api/tv/wol', body: {'macAddress': tv.macAddress, 'ipAddress': tv.ipAddress});
    _log(tv.name, 'Wake-on-LAN: ${res.ok ? "packet sent" : res.error}', ok: res.ok);
    return res.ok;
  }

  String explainFailure(String errorText) {
    final lower = errorText.toLowerCase();
    if (lower.contains('pin') || lower.contains('401') || lower.contains('token')) {
      return 'Check the 6-digit PIN in the PC Gateway terminal and enter it under Settings → Gateways.';
    }
    if (lower.contains('gateway') || lower.contains('unreachable')) {
      return 'Ensure the PC Gateway (npm start in elly_flutter/backend) is running on the same Wi-Fi and the TV is powered ON.';
    }
    if (lower.contains('denied') || lower.contains('unauthorized') || lower.contains('pair')) {
      return 'Accept the pairing popup on your TV screen (or re-pair in TV Setup).';
    }
    if (lower.contains('timeout')) {
      return 'The TV did not respond in time. Verify it is not in deep standby and IP Control is enabled in TV settings.';
    }
    return 'Verify the TV and phone/PC are on the same home Wi-Fi and IP/Network Control is enabled on the TV.';
  }

  String buildReport() => buildTestReportText(
        tvs: _tvs,
        activeTvId: _activeTvId,
        logs: _logs,
        gatewayUrl: gateway.gatewayUrl,
        gatewayOnline: _gatewayOnline,
        lastError: _lastError,
        discovered: _discovered,
      );

  static Map<String, dynamic> _lgActionForKey(TvKeyId key) {
    switch (key) {
      case TvKeyId.up: return {'kind': 'button', 'button': 'UP'};
      case TvKeyId.down: return {'kind': 'button', 'button': 'DOWN'};
      case TvKeyId.left: return {'kind': 'button', 'button': 'LEFT'};
      case TvKeyId.right: return {'kind': 'button', 'button': 'RIGHT'};
      case TvKeyId.ok: return {'kind': 'button', 'button': 'ENTER'};
      case TvKeyId.back: return {'kind': 'button', 'button': 'BACK'};
      case TvKeyId.home: return {'kind': 'button', 'button': 'HOME'};
      case TvKeyId.info: return {'kind': 'button', 'button': 'INFO'};
      case TvKeyId.mute: return {'kind': 'ssap_toggle_mute'};
      case TvKeyId.source: return {'kind': 'ssap_cycle_input'};
      case TvKeyId.power: return {'uri': 'ssap://system/turnOff'};
      case TvKeyId.volUp: return {'uri': 'ssap://audio/volumeUp'};
      case TvKeyId.volDown: return {'uri': 'ssap://audio/volumeDown'};
      case TvKeyId.chUp: return {'uri': 'ssap://tv/channelUp'};
      case TvKeyId.chDown: return {'uri': 'ssap://tv/channelDown'};
      case TvKeyId.play: return {'uri': 'ssap://media.controls/play'};
      case TvKeyId.pause: return {'uri': 'ssap://media.controls/pause'};
      case TvKeyId.stop: return {'uri': 'ssap://media.controls/stop'};
      case TvKeyId.rewind: return {'uri': 'ssap://media.controls/rewind'};
      case TvKeyId.fastForward: return {'uri': 'ssap://media.controls/fastForward'};
      default: return {'kind': 'button', 'button': 'ENTER'};
    }
  }

  static String _rokuKeyForKey(TvKeyId key) {
    switch (key) {
      case TvKeyId.power: return 'Power';
      case TvKeyId.volUp: return 'VolumeUp';
      case TvKeyId.volDown: return 'VolumeDown';
      case TvKeyId.mute: return 'VolumeMute';
      case TvKeyId.up: return 'Up';
      case TvKeyId.down: return 'Down';
      case TvKeyId.left: return 'Left';
      case TvKeyId.right: return 'Right';
      case TvKeyId.ok: return 'Select';
      case TvKeyId.back: return 'Back';
      case TvKeyId.home: return 'Home';
      case TvKeyId.info: return 'Info';
      case TvKeyId.play:
      case TvKeyId.pause: return 'Play';
      case TvKeyId.rewind: return 'Rev';
      case TvKeyId.fastForward: return 'Fwd';
      default: return 'Select';
    }
  }

  static int _androidKeyCodeForKey(TvKeyId key) {
    switch (key) {
      case TvKeyId.power: return 26;
      case TvKeyId.volUp: return 24;
      case TvKeyId.volDown: return 25;
      case TvKeyId.mute: return 164;
      case TvKeyId.chUp: return 166;
      case TvKeyId.chDown: return 167;
      case TvKeyId.up: return 19;
      case TvKeyId.down: return 20;
      case TvKeyId.left: return 21;
      case TvKeyId.right: return 22;
      case TvKeyId.ok: return 23;
      case TvKeyId.back: return 4;
      case TvKeyId.home: return 3;
      case TvKeyId.play: return 126;
      case TvKeyId.pause: return 127;
      case TvKeyId.stop: return 86;
      case TvKeyId.rewind: return 89;
      case TvKeyId.fastForward: return 90;
      case TvKeyId.settings: return 176;
      case TvKeyId.info: return 165;
      case TvKeyId.guide: return 172;
      case TvKeyId.source: return 178;
      case TvKeyId.num0: return 7;
      case TvKeyId.num1: return 8;
      case TvKeyId.num2: return 9;
      case TvKeyId.num3: return 10;
      case TvKeyId.num4: return 11;
      case TvKeyId.num5: return 12;
      case TvKeyId.num6: return 13;
      case TvKeyId.num7: return 14;
      case TvKeyId.num8: return 15;
      case TvKeyId.num9: return 16;
      default: return 23;
    }
  }

  static String _sonyIrccForKey(TvKeyId key) {
    switch (key) {
      case TvKeyId.power: return 'AAAAAQAAAAEAAAAVAw==';
      case TvKeyId.volUp: return 'AAAAAQAAAAEAAAASAw==';
      case TvKeyId.volDown: return 'AAAAAQAAAAEAAAATAw==';
      case TvKeyId.mute: return 'AAAAAQAAAAEAAAAUAw==';
      case TvKeyId.chUp: return 'AAAAAQAAAAEAAAAQAw==';
      case TvKeyId.chDown: return 'AAAAAQAAAAEAAAARAw==';
      case TvKeyId.up: return 'AAAAAQAAAAEAAAB0Aw==';
      case TvKeyId.down: return 'AAAAAQAAAAEAAAB1Aw==';
      case TvKeyId.left: return 'AAAAAQAAAAEAAAA0Aw==';
      case TvKeyId.right: return 'AAAAAQAAAAEAAAAzAw==';
      case TvKeyId.ok: return 'AAAAAQAAAAEAAABlAw==';
      case TvKeyId.back: return 'AAAAAgAAAJcAAAAjAw==';
      case TvKeyId.home: return 'AAAAAQAAAAEAAABgAw==';
      case TvKeyId.source: return 'AAAAAQAAAAEAAAAlAw==';
      default: return 'AAAAAQAAAAEAAABlAw==';
    }
  }

  static String _philipsKeyForKey(TvKeyId key) {
    switch (key) {
      case TvKeyId.power: return 'Standby';
      case TvKeyId.volUp: return 'VolumeUp';
      case TvKeyId.volDown: return 'VolumeDown';
      case TvKeyId.mute: return 'Mute';
      case TvKeyId.chUp: return 'ChannelStepUp';
      case TvKeyId.chDown: return 'ChannelStepDown';
      case TvKeyId.up: return 'CursorUp';
      case TvKeyId.down: return 'CursorDown';
      case TvKeyId.left: return 'CursorLeft';
      case TvKeyId.right: return 'CursorRight';
      case TvKeyId.ok: return 'Confirm';
      case TvKeyId.back: return 'Back';
      case TvKeyId.home: return 'Home';
      case TvKeyId.source: return 'Source';
      default: return 'Confirm';
    }
  }

  static int _vizioCodeForKey(TvKeyId key) {
    switch (key) {
      case TvKeyId.volUp: return 1;
      case TvKeyId.volDown: return 0;
      case TvKeyId.mute: return 4;
      case TvKeyId.power: return 11;
      default: return 2;
    }
  }

  @override
  void dispose() {
    gateway.close();
    _http.close();
    super.dispose();
  }
}
