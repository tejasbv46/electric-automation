import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'network_service.dart';
import 'tv_ws_stub.dart' if (dart.library.io) 'tv_ws_io.dart';

enum TvBrand { panasonic, samsung, lg }

const Map<String, String> samsungKeys = {
  'POWER': 'KEY_POWER',
  'VOL_UP': 'KEY_VOLUP',
  'VOL_DOWN': 'KEY_VOLDOWN',
  'CH_UP': 'KEY_CHUP',
  'CH_DOWN': 'KEY_CHDOWN',
  'UP': 'KEY_UP',
  'DOWN': 'KEY_DOWN',
  'LEFT': 'KEY_LEFT',
  'RIGHT': 'KEY_RIGHT',
  'OK': 'KEY_ENTER',
  'RETURN': 'KEY_RETURN',
  'MUTE': 'KEY_MUTE',
  'HOME': 'KEY_HOME',
  'SOURCE': 'KEY_SOURCE',
  'APPS': 'KEY_CONTENTS',
  'NUM_0': 'KEY_0',
  'NUM_1': 'KEY_1',
  'NUM_2': 'KEY_2',
  'NUM_3': 'KEY_3',
  'NUM_4': 'KEY_4',
  'NUM_5': 'KEY_5',
  'NUM_6': 'KEY_6',
  'NUM_7': 'KEY_7',
  'NUM_8': 'KEY_8',
  'NUM_9': 'KEY_9',
};

const Map<String, String> panasonicKeys = {
  'POWER': 'NRC_POWER-ONOFF',
  'VOL_UP': 'NRC_VOLUP-ONOFF',
  'VOL_DOWN': 'NRC_VOLDOWN-ONOFF',
  'CH_UP': 'NRC_CH_UP-ONOFF',
  'CH_DOWN': 'NRC_CH_DOWN-ONOFF',
  'UP': 'NRC_UP-ONOFF',
  'DOWN': 'NRC_DOWN-ONOFF',
  'LEFT': 'NRC_LEFT-ONOFF',
  'RIGHT': 'NRC_RIGHT-ONOFF',
  'OK': 'NRC_ENTER-ONOFF',
  'RETURN': 'NRC_RETURN-ONOFF',
  'MUTE': 'NRC_MUTE-ONOFF',
  'SOURCE': 'NRC_CHG_INPUT-ONOFF',
  'APPS': 'NRC_APPS-ONOFF',
  'HOME': 'NRC_HOME-ONOFF',
  'NUM_0': 'NRC_D0-ONOFF',
  'NUM_1': 'NRC_D1-ONOFF',
  'NUM_2': 'NRC_D2-ONOFF',
  'NUM_3': 'NRC_D3-ONOFF',
  'NUM_4': 'NRC_D4-ONOFF',
  'NUM_5': 'NRC_D5-ONOFF',
  'NUM_6': 'NRC_D6-ONOFF',
  'NUM_7': 'NRC_D7-ONOFF',
  'NUM_8': 'NRC_D8-ONOFF',
  'NUM_9': 'NRC_D9-ONOFF',
};

const Map<String, String> lgKeys = {
  'POWER': 'ssap://system/turnOff',
  'VOL_UP': 'ssap://audio/volumeUp',
  'VOL_DOWN': 'ssap://audio/volumeDown',
  'MUTE': 'ssap://audio/setMute',
  'HOME': 'ssap://com.webos.applicationManager/launch',
  'UP': 'ssap://com.webos.service.ime/sendUpKey',
  'DOWN': 'ssap://com.webos.service.ime/sendDownKey',
  'LEFT': 'ssap://com.webos.service.ime/sendLeftKey',
  'RIGHT': 'ssap://com.webos.service.ime/sendRightKey',
  'OK': 'ssap://com.webos.service.ime/sendEnterKey',
  'RETURN': 'ssap://com.webos.service.ime/sendBackKey',
  'SOURCE': 'ssap://tv/switchInput',
  'APPS': 'ssap://com.webos.applicationManager/listApps',
  'CH_UP': 'ssap://tv/channelUp',
  'CH_DOWN': 'ssap://tv/channelDown',
};

class TvDiscoveryService {
  static const _fallbackSubnets = [
    '192.168.1',
    '192.168.0',
    '192.168.29',
    '192.168.31',
    '192.168.50',
    '10.0.0',
  ];

  static Future<List<String>> _candidateIps() async {
    final localSubnet = await NetworkService.getLocalSubnet();
    final subnets = localSubnet != null ? [localSubnet] : _fallbackSubnets;
    return [
      for (final subnet in subnets)
        for (int i = 2; i <= 254; i++) '$subnet.$i',
    ];
  }

  static Future<String?> autoDiscoverSamsungTV() async {
    final ips = await _candidateIps();
    const chunkSize = 16;
    for (int i = 0; i < ips.length; i += chunkSize) {
      final chunk = ips.sublist(i, (i + chunkSize).clamp(0, ips.length));
      final matches = await Future.wait(chunk.map((ip) async {
        try {
          final res = await http
              .get(Uri.parse('http://$ip:8001/api/v2/'))
              .timeout(const Duration(milliseconds: 900));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body);
            if (data is Map && data['device'] != null) {
              return ip;
            }
          }
        } catch (_) {}
        return null;
      }));
      final hit = matches.whereType<String>().firstOrNull;
      if (hit != null) return hit;
    }
    return null;
  }

  static Future<String?> autoDiscoverPanasonicTV() async {
    final ips = await _candidateIps();
    const chunkSize = 16;
    for (int i = 0; i < ips.length; i += chunkSize) {
      final chunk = ips.sublist(i, (i + chunkSize).clamp(0, ips.length));
      final matches = await Future.wait(chunk.map((ip) async {
        try {
          final res = await http
              .get(Uri.parse('http://$ip:55000/nrc/sdd_0000.xml'))
              .timeout(const Duration(milliseconds: 900));
          if (res.statusCode >= 200 && res.statusCode < 500) {
            return ip;
          }
        } catch (_) {}
        return null;
      }));
      final hit = matches.whereType<String>().firstOrNull;
      if (hit != null) return hit;
    }
    return null;
  }

  static Future<bool> sendSamsungCommand(String ip, String keyCommand) =>
      sendSamsungWsCommand(ip, keyCommand);

  static Future<bool> sendPanasonicCommand(String ip, String keyCommand) async {
    final xmlPayload = '''<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
 <s:Body>
  <u:X_SendKey xmlns:u="urn:panasonic-com:service:p00NetworkControl:1">
   <X_KeyEvent>$keyCommand</X_KeyEvent>
  </u:X_SendKey>
 </s:Body>
</s:Envelope>''';

    try {
      final res = await http
          .post(
            Uri.parse('http://$ip:55000/nrc/control_0'),
            headers: const {
              'Content-Type': 'text/xml; charset="utf-8"',
              'SOAPACTION':
                  '"urn:panasonic-com:service:p00NetworkControl:1#X_SendKey"',
            },
            body: xmlPayload,
          )
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> sendLGCommand(
    String keyId, {
    String proxyBaseUrl = 'http://localhost:3001',
  }) async {
    final uri = lgKeys[keyId];
    if (uri == null) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$proxyBaseUrl/api/tv/command'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'uri': uri}),
          )
          .timeout(const Duration(seconds: 4));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}
