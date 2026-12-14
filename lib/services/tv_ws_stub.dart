import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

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
    final channel = WebSocketChannel.connect(Uri.parse(wsUrl));
    await channel.ready.timeout(const Duration(seconds: 4));
    channel.sink.add(jsonEncode({
      'method': 'ms.remote.control',
      'params': {
        'Cmd': 'Click',
        'DataOfCmd': keyCommand,
        'Option': 'false',
        'TypeOfRemote': 'SendRemoteKey',
      },
    }));
    await Future.delayed(const Duration(milliseconds: 400));
    await channel.sink.close();
    return true;
  } catch (_) {
    return false;
  }
}
