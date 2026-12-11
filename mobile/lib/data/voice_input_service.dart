import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

typedef VoiceResultCallback = void Function(String words, bool isFinal);
typedef VoiceErrorCallback = void Function(String errorCode);
typedef VoiceStatusCallback = void Function(bool isListening);

/// Speech-to-text wrapper supporting Arabic (preferring ar-EG) and English
/// across Android and Web without requesting unnecessary Bluetooth permissions.
class VoiceInputService {
  VoiceInputService();

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _initialized = false;
  VoiceErrorCallback? _onError;
  VoiceStatusCallback? _onListeningChanged;

  bool get isListening => _speech.isListening;

  Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    _initialized = await _speech.initialize(
      onError: (err) {
        _onListeningChanged?.call(false);
        _onError?.call(err.errorMsg);
      },
      onStatus: (status) {
        final listening = status == stt.SpeechToText.listeningStatus;
        _onListeningChanged?.call(listening);
      },
      options: kIsWeb ? null : [stt.SpeechToText.androidNoBluetooth],
    );
    return _initialized;
  }

  Future<bool> startListening({
    required String preferredLangCode,
    required VoiceResultCallback onResult,
    VoiceErrorCallback? onError,
    VoiceStatusCallback? onListeningChanged,
  }) async {
    _onError = onError;
    _onListeningChanged = onListeningChanged;

    try {
      if (!await _ensureInitialized()) {
        _onListeningChanged?.call(false);
        return false;
      }

      if (_speech.isListening) {
        await _speech.stop();
      }

      final localeId = await _resolveLocaleId(preferredLangCode);
      _onListeningChanged?.call(true);

      await _speech.listen(
        onResult: (result) {
          onResult(result.recognizedWords, result.finalResult);
        },
        localeId: localeId,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 4),
        listenOptions: stt.SpeechListenOptions(
          listenMode: stt.ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
        ),
      );
      return true;
    } on PlatformException catch (err) {
      debugPrint('Speech recognition platform failure: $err');
      _onListeningChanged?.call(false);
      return false;
    } on MissingPluginException catch (err) {
      debugPrint('Speech recognition plugin unavailable: $err');
      _onListeningChanged?.call(false);
      return false;
    }
  }

  Future<String?> _resolveLocaleId(String preferredLangCode) async {
    try {
      final locales = await _speech.locales();
      if (locales.isEmpty) {
        return preferredLangCode == 'ar' ? 'ar-EG' : 'en-US';
      }

      String normalize(String id) => id.toLowerCase().replaceAll('-', '_');
      final targets = preferredLangCode == 'ar'
          ? const ['ar_eg', 'ar_sa', 'ar']
          : const ['en_us', 'en_gb', 'en'];

      for (final target in targets) {
        for (final locale in locales) {
          final norm = normalize(locale.localeId);
          if (norm == target || norm.startsWith('${target}_')) {
            return locale.localeId;
          }
        }
      }
      return null;
    } on PlatformException catch (err) {
      debugPrint('Failed listing speech locales: $err');
      return preferredLangCode == 'ar' ? 'ar-EG' : 'en-US';
    } on MissingPluginException catch (err) {
      debugPrint('Speech locale plugin unavailable: $err');
      return preferredLangCode == 'ar' ? 'ar-EG' : 'en-US';
    }
  }

  Future<void> stopListening() async {
    if (_speech.isListening) {
      try {
        await _speech.stop();
      } on PlatformException catch (err) {
        debugPrint('Failed stopping speech recognizer: $err');
      }
    }
    _onListeningChanged?.call(false);
  }

  Future<void> cancelListening() async {
    if (_speech.isListening) {
      try {
        await _speech.cancel();
      } on PlatformException catch (err) {
        debugPrint('Failed cancelling speech recognizer: $err');
      }
    }
    _onListeningChanged?.call(false);
  }
}
