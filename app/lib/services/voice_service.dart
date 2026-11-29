import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

/// Speech in and out, in Indian languages.
///
/// Every call is defensive: on web and desktop the plugins are partially
/// implemented, and a hackathon demo must never crash because a mic was
/// unavailable. Failures degrade to typed input silently.
class VoiceService {
  final stt.SpeechToText _stt = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();

  bool _sttReady = false;
  bool _ttsReady = false;
  bool get isListening => _stt.isListening;

  static const localeFor = {
    'Hinglish': 'en-IN',
    'Hindi': 'hi-IN',
    'Marathi': 'mr-IN',
    'English': 'en-IN',
    'Tamil': 'ta-IN',
    'Bengali': 'bn-IN',
    'Gujarati': 'gu-IN',
    'Kannada': 'kn-IN',
    'Telugu': 'te-IN',
  };

  Future<bool> initStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(
        onError: (e) => debugPrint('[voice] stt error: ${e.errorMsg}'),
        onStatus: (s) => debugPrint('[voice] stt status: $s'),
      );
    } catch (e) {
      debugPrint('[voice] stt init failed: $e');
      _sttReady = false;
    }
    return _sttReady;
  }

  Future<void> initTts(String language) async {
    try {
      await _tts.setLanguage(localeFor[language] ?? 'en-IN');
      await _tts.setSpeechRate(kIsWeb ? 1.0 : 0.46);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      _ttsReady = true;
    } catch (e) {
      debugPrint('[voice] tts init failed: $e');
      _ttsReady = false;
    }
  }

  /// Starts listening. [onResult] fires with partial and final transcripts.
  Future<bool> listen({
    required String language,
    required void Function(String text, bool isFinal) onResult,
  }) async {
    final ok = await initStt();
    if (!ok) return false;
    try {
      await _stt.listen(
        listenOptions: stt.SpeechListenOptions(
          localeId: localeFor[language] ?? 'en-IN',
          partialResults: true,
          cancelOnError: true,
          listenMode: stt.ListenMode.dictation,
          pauseFor: const Duration(seconds: 3),
          listenFor: const Duration(seconds: 30),
        ),
        onResult: (r) => onResult(r.recognizedWords, r.finalResult),
      );
      return true;
    } catch (e) {
      debugPrint('[voice] listen failed: $e');
      return false;
    }
  }

  Future<void> stop() async {
    try {
      await _stt.stop();
    } catch (_) {}
  }

  Future<void> speak(String text, {String language = 'Hinglish'}) async {
    try {
      if (!_ttsReady) await initTts(language);
      await _tts.stop();
      // Strip markdown-ish bullets so the voice reads naturally.
      final clean = text
          .replaceAll(RegExp(r'[•·⚠]'), '')
          .replaceAll(RegExp(r'\n+'), '. ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      await _tts.speak(clean.length > 420 ? '${clean.substring(0, 420)}…' : clean);
    } catch (e) {
      debugPrint('[voice] speak failed: $e');
    }
  }

  Future<void> shutUp() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
