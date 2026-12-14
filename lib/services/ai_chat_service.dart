import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/home_models.dart';

class AiReply {
  final String reply;
  final String? command;
  final String emotion;

  const AiReply({
    required this.reply,
    this.command,
    this.emotion = 'normal',
  });
}

class AiChatService {
  static const _apiUrlKey = 'elly_ai_api_url';
  static const _apiKeyPref = 'elly_ai_api_key';

  static Future<String> getApiUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_apiUrlKey) ?? '';
  }

  static Future<void> setConfig({required String apiUrl, String? apiKey}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_apiUrlKey, apiUrl.trim());
    if (apiKey != null) {
      await prefs.setString(_apiKeyPref, apiKey.trim());
    }
  }

  static Future<AiReply> sendMessage({
    required String prompt,
    required List<Map<String, String>> history,
    required HomeState state,
    required bool Function(String cmd, {bool silent}) runVoiceCommand,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final apiUrl = prefs.getString(_apiUrlKey)?.trim() ?? '';
    final apiKey = prefs.getString(_apiKeyPref)?.trim() ?? '';

    final onDevices = state.devices.where((d) => d.on).toList();
    final totalWatts = onDevices.fold<int>(0, (sum, d) => sum + d.watts);
    final activeNames = onDevices.take(8).map((d) => d.name).join(', ');
    final homeSummary =
        '${onDevices.length} devices on, total load ${(totalWatts / 1000).toStringAsFixed(2)} kW. Active: ${activeNames.isEmpty ? 'none' : activeNames}. Role: ${state.role.name}.';

    // 1. Try remote backend (/api/chat or OpenAI-compatible chat completions)
    if (apiUrl.isNotEmpty) {
      try {
        if (apiUrl.endsWith('/api/chat')) {
          final res = await http
              .post(
                Uri.parse(apiUrl),
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'messages': history.take(12).toList(),
                  'homeSummary': homeSummary,
                }),
              )
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final reply = (data['reply'] as String?) ?? 'Done.';
            final cmd = data['command'] as String?;
            if (cmd != null && cmd.trim().isNotEmpty) {
              runVoiceCommand(cmd, silent: true);
            }
            return AiReply(reply: reply, command: cmd);
          }
        } else if (apiKey.isNotEmpty) {
          final endpoint = apiUrl.endsWith('/chat/completions')
              ? apiUrl
              : '${apiUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions';
          final res = await http
              .post(
                Uri.parse(endpoint),
                headers: {
                  'Content-Type': 'application/json',
                  'Authorization': 'Bearer $apiKey',
                },
                body: jsonEncode({
                  'model': 'gpt-4o-mini',
                  'messages': [
                    {
                      'role': 'system',
                      'content':
                          'You are ELLY, a friendly smart home AI assistant. Return ONLY raw JSON {"reply": "...", "command": null or "plain control phrase"}. Current home state: $homeSummary',
                    },
                    ...history.take(12),
                  ],
                  'temperature': 0.7,
                }),
              )
              .timeout(const Duration(seconds: 12));
          if (res.statusCode == 200) {
            final decoded = jsonDecode(res.body) as Map<String, dynamic>;
            final content = decoded['choices']?[0]?['message']?['content']
                    ?.toString() ??
                '';
            try {
              final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(content);
              final parsed = jsonDecode(
                jsonMatch?.group(0) ?? content,
              ) as Map<String, dynamic>;
              final reply = (parsed['reply'] as String?) ?? 'Done.';
              final cmd = parsed['command'] as String?;
              if (cmd != null && cmd.trim().isNotEmpty) {
                runVoiceCommand(cmd, silent: true);
              }
              return AiReply(reply: reply, command: cmd);
            } catch (_) {
              return AiReply(reply: content.isEmpty ? 'Done.' : content);
            }
          }
        }
      } catch (_) {
        // Fall back to local NLP command parser below
      }
    }

    // 2. Local offline NLP/regex fallback
    return _handleLocalFallback(prompt, state, runVoiceCommand);
  }

  static AiReply _handleLocalFallback(
    String text,
    HomeState state,
    bool Function(String cmd, {bool silent}) runVoiceCommand,
  ) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return const AiReply(reply: 'Yes?', emotion: 'calm');

    final acted = runVoiceCommand(t, silent: true);
    if (acted) {
      if (RegExp(r'\b(night|sleep)\b').hasMatch(t)) {
        return const AiReply(reply: 'Night mode is on.', emotion: 'calm');
      }
      if (RegExp(r'\b(away|leaving)\b').hasMatch(t)) {
        return const AiReply(reply: 'House secured.');
      }
      if (RegExp(r'\b(eco|saver)\b').hasMatch(t)) {
        return const AiReply(reply: 'Power saving activated.');
      }
      if (RegExp(r'\b(emergency|red alert)\b').hasMatch(t)) {
        return const AiReply(
          reply: 'High-risk command, confirm Lockdown from the dashboard.',
          emotion: 'urgent',
        );
      }
      if (RegExp(r'\b(off)\b').hasMatch(t)) {
        return const AiReply(reply: 'Powered down.');
      }
      if (RegExp(r'\b(on)\b').hasMatch(t)) {
        return const AiReply(reply: 'Powered up.');
      }
      if (RegExp(r'\b(ac|air con)\b').hasMatch(t)) {
        return const AiReply(reply: 'Climate adjusted.');
      }
      if (RegExp(r'\b(light|lights|lamp)\b').hasMatch(t)) {
        return const AiReply(reply: 'Lights updated.');
      }
      if (RegExp(r'\b(fan)\b').hasMatch(t)) {
        return const AiReply(reply: 'Fan adjusted.');
      }
      if (RegExp(r'\b(tv|television)\b').hasMatch(t)) {
        return const AiReply(reply: 'TV toggled.');
      }
      if (RegExp(r'\b(plug|socket)\b').hasMatch(t)) {
        return const AiReply(reply: 'Plug toggled.');
      }
      return const AiReply(reply: 'Executed.');
    }

    if (RegExp(r'\b(status|how is the house)\b').hasMatch(t)) {
      final onCount = state.devices.where((d) => d.on).length;
      final watts =
          state.devices.where((d) => d.on).fold<int>(0, (s, d) => s + d.watts);
      return AiReply(
        reply:
            'There are $onCount devices running right now, drawing ${(watts / 1000).toStringAsFixed(2)} kW.',
      );
    }

    if (RegExp(r'\b(time)\b').hasMatch(t)) {
      final now = DateTime.now();
      final hh = now.hour.toString().padLeft(2, '0');
      final mm = now.minute.toString().padLeft(2, '0');
      return AiReply(reply: 'It is currently $hh:$mm.');
    }

    return const AiReply(
      reply:
          'I am running in local mode. Try a direct command like "turn off all lights" or "set bedroom AC to 23 degrees", or configure a remote AI endpoint in Settings.',
      emotion: 'sad',
    );
  }
}
