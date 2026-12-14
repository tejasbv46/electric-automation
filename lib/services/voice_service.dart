import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

class VoiceService {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttInitialized = false;
  bool _ttsInitialized = false;

  Future<bool> initSpeech() async {
    if (_sttInitialized) return true;
    try {
      _sttInitialized = await _stt.initialize();
    } catch (_) {
      _sttInitialized = false;
    }
    return _sttInitialized;
  }

  Future<void> startListening({
    required void Function(String text, bool isFinal) onResult,
    void Function(String status)? onStatus,
  }) async {
    final ready = await initSpeech();
    if (!ready) return;

    _stt.statusListener = (status) => onStatus?.call(status);
    await _stt.listen(
      listenOptions: SpeechListenOptions(
        localeId: 'en_US',
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 3),
      ),
      onResult: (res) {
        onResult(res.recognizedWords, res.finalResult);
      },
    );
  }

  Future<void> stopListening() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }

  Future<void> speak(String text, {String emotion = 'normal'}) async {
    try {
      if (!_ttsInitialized) {
        await _tts.setLanguage('en-US');
        _ttsInitialized = true;
      }
      double pitch = 1.0;
      double rate = 0.5;
      if (emotion == 'happy') {
        pitch = 1.2;
        rate = 0.55;
      } else if (emotion == 'sad') {
        pitch = 0.85;
        rate = 0.45;
      } else if (emotion == 'urgent') {
        pitch = 1.1;
        rate = 0.6;
      } else if (emotion == 'calm') {
        pitch = 0.92;
        rate = 0.45;
      }
      await _tts.setPitch(pitch);
      await _tts.setSpeechRate(rate);
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
