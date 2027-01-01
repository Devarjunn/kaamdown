import 'package:flutter_tts/flutter_tts.dart';

/// Optional on-device spoken replies using the Android system TTS engine.
/// Disabled by default (`DeviceProfile.speakReplies == false`).
class LocalTts {
  LocalTts();

  FlutterTts? _tts;
  bool _disposed = false;

  Future<void> speak(String text, {String locale = 'en-IN'}) async {
    final clean = text.trim();
    if (_disposed || clean.isEmpty) return;
    try {
      final tts = _tts ??= FlutterTts();
      await tts.setLanguage(locale);
      await tts.setSpeechRate(0.5);
      await tts.setVolume(1.0);
      await tts.setPitch(1.0);
      await tts.speak(clean);
    } catch (_) {
      // System TTS engine or offline voice data may be unavailable.
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {
      // Safe no-op.
    }
  }

  void dispose() {
    _disposed = true;
    final tts = _tts;
    _tts = null;
    if (tts != null) {
      tts.stop().catchError((Object _) {});
    }
  }
}
