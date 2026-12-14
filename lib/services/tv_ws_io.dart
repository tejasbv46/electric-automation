import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';

Future<bool> sendSamsungWsCommand(String ip, String keyCommand) async {
  final prefs = await SharedPreferences.getInstance();
  final cachedToken = prefs.getString('samsung_token_$ip');
  final appName = base64Encode(utf8.encode('ELLY Home Intelligence'));

  var wsUrl =
      'wss://$ip:8002/api/v2/channels/samsung.remote.control?name=$appName';
  if (cachedToken != null && cachedToken.isNotEmpty) {
    wsUrl += '&token=$cachedToken';
  }

  try {
    final client = HttpClient()
      ..badCertificateCallback = (cert, host, port) => true;
    final socket = await WebSocket.connect(wsUrl, customClient: client)
        .timeout(const Duration(seconds: 4));

    final completer = Completer<bool>();
    final payload = jsonEncode({
      'method': 'ms.remote.control',
      'params': {
        'Cmd': 'Click',
        'DataOfCmd': keyCommand,
        'Option': 'false',
        'TypeOfRemote': 'SendRemoteKey',
      },
    });

    if (cachedToken != null && cachedToken.isNotEmpty) {
      socket.add(payload);
      Future.delayed(const Duration(milliseconds: 400), () {
        socket.close();
        if (!completer.isCompleted) completer.complete(true);
      });
    }

    socket.listen((data) async {
      try {
        final msg = jsonDecode(data.toString());
        if (msg is Map && msg['event'] == 'ms.channel.connect') {
          final token = msg['data']?['token']?.toString();
          if (token != null) {
            await prefs.setString('samsung_token_$ip', token);
          }
          if (cachedToken == null || cachedToken.isEmpty) {
            socket.add(payload);
            await Future.delayed(const Duration(milliseconds: 400));
            await socket.close();
            if (!completer.isCompleted) completer.complete(true);
          }
        } else if (msg is Map && msg['event'] == 'ms.channel.unauthorized') {
          await socket.close();
          if (!completer.isCompleted) completer.complete(false);
        }
      } catch (_) {}
    }, onError: (_) {
      if (!completer.isCompleted) completer.complete(false);
    });

    return await completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => false,
    );
  } catch (_) {
    try {
      final socket = await WebSocket.connect(
        'ws://$ip:8001/api/v2/channels/samsung.remote.control?name=$appName',
      ).timeout(const Duration(seconds: 3));
      socket.add(jsonEncode({
        'method': 'ms.remote.control',
        'params': {
          'Cmd': 'Click',
          'DataOfCmd': keyCommand,
          'Option': 'false',
          'TypeOfRemote': 'SendRemoteKey',
        },
      }));
      await Future.delayed(const Duration(milliseconds: 350));
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }
}
