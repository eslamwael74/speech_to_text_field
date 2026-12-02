import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'native_dictation.dart';

/// Controls a dictation session started by a `SpeechToTextButton`.
class SpeechToTextFieldController extends ChangeNotifier {
  SpeechToTextFieldController({
    required this.onText,
    this.onPartialText,
    this.onListeningError,
    this.beforeListening,
    this.keepListening = false,
  });

  /// Writes interim speech into [textController] and replaces it as recognition
  /// improves. Existing text and any manual edits are preserved.
  factory SpeechToTextFieldController.forTextField({
    required TextEditingController textController,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onListeningError,
    Future<void> Function()? beforeListening,
    bool keepListening = false,
  }) {
    final buffer = _DictatedTextBuffer(textController, onChanged);
    return SpeechToTextFieldController(
      onText: (text) => buffer.write(text, isFinal: true),
      onPartialText: (text) => buffer.write(text, isFinal: false),
      onListeningError: onListeningError,
      beforeListening: beforeListening,
      keepListening: keepListening,
    );
  }

  /// Receives the final words for each recognized phrase.
  final ValueChanged<String> onText;

  /// Receives the latest complete interim phrase, not just the new words.
  final ValueChanged<String>? onPartialText;
  final ValueChanged<String>? onListeningError;
  final Future<void> Function()? beforeListening;

  /// Keeps dictation open across phrases on supported recognizers.
  /// Call [finish] to stop dictation and keep the words recognized so far.
  final bool keepListening;

  static const _restartDelay = Duration(milliseconds: 350);
  static const _finalResultGrace = Duration(milliseconds: 1500);

  final _speech = SpeechToText();
  final _voiceLevel = ValueNotifier<double>(0);

  Future<void>? _starting;
  Future<void>? _finishing;
  NativeDictation? _nativeDictation;
  Timer? _restartTimer;
  String? _localeId;
  String _partial = '';
  bool _active = false;
  bool _preparing = false;
  bool _closed = false;

  bool get isActive => _active;

  /// Whether the platform is getting the microphone and language model ready.
  bool get isPreparing => _preparing;

  /// Microphone level from 0 (quiet) to 1 (loud), for visual feedback.
  ValueListenable<double> get voiceLevel => _voiceLevel;

  bool get _ownsRecognizer => _speech.statusListener == _onStatus;
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get _restartAfterPause => keepListening && !_isAndroid;

  Future<void> toggle({String? localeId}) async {
    if (_closed || _finishing != null) return;
    if (_active) {
      await finish();
      return;
    }
    if (_starting != null) return;

    _localeId = localeId;
    await _runStart(_start());
  }

  Future<void> _runStart(Future<void> starting) async {
    _starting = starting;
    try {
      await starting;
    } finally {
      _starting = null;
    }
  }

  Future<void> _start() async {
    try {
      await beforeListening?.call();
      if (_closed || _finishing != null) return;
      if (keepListening &&
          _isIos &&
          await NativeDictation.isSupported(_localeId)) {
        if (!_closed && _finishing == null) await _startNativeDictation();
        return;
      }
      if (_closed || _finishing != null) return;
      final available = await _speech.initialize(
        onStatus: _onStatus,
        onError: _onError,
      );
      if (_closed) {
        _detachListeners();
        return;
      }
      if (_finishing != null) return;
      if (!available) {
        onListeningError?.call('speech_unavailable');
        return;
      }
      if (keepListening &&
          _isAndroid &&
          await NativeDictation.isSupported(_localeId)) {
        if (!_closed && _finishing == null) await _startNativeDictation();
        return;
      }
      if (_closed || _finishing != null) return;
      // The plugin only registers callbacks during the first initialization.
      _speech.statusListener = _onStatus;
      _speech.errorListener = _onError;
      _partial = '';
      _setActive(true);
      if (!_closed) await _listen();
    } on PlatformException catch (error) {
      _failToListen(error.code);
    } catch (_) {
      _failToListen();
    }
  }

  Future<void> _startNativeDictation() async {
    final dictation = NativeDictation(
      onReady: _markReady,
      onLevel: _onLevel,
      onResult: (text, isFinal) =>
          _applyResult(text, isFinal, endSession: false),
      onEnded: (error) {
        _nativeDictation = null;
        _commit();
        if (error != null && !_closed && _finishing == null) {
          onListeningError?.call(error);
        }
      },
    );
    _nativeDictation = dictation;
    _partial = '';
    _preparing = _isIos;
    _setActive(true);
    if (_closed) return;
    try {
      await dictation.start(_localeId);
    } catch (_) {
      _nativeDictation = null;
      rethrow;
    }
  }

  void _markReady() {
    if (_closed || !_preparing) return;
    _preparing = false;
    notifyListeners();
  }

  Future<void> _listen() => _speech.listen(
    onResult: _onResult,
    onSoundLevelChange: (level) {
      if (_isAndroid) {
        // The legacy Android recognizer reports its own RMS scale.
        _setVoiceLevel((level - 2) / 8);
      } else {
        _onLevel(level);
      }
    },
    listenOptions: SpeechListenOptions(
      localeId: _localeId,
      listenMode: ListenMode.dictation,
      partialResults: true,
      cancelOnError: true,
    ),
  );

  void _onLevel(double decibels) => _setVoiceLevel((decibels + 44) / 32);

  void _setVoiceLevel(double level) {
    if (_closed || !_active || _preparing || _finishing != null) return;
    _voiceLevel.value = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
  }

  void _failToListen([String error = 'speech_unavailable']) {
    if (_closed || _finishing != null) return;
    _commit();
    onListeningError?.call(error);
  }

  /// Commits recognized words and releases the microphone.
  Future<void> finish() async {
    final finishing = _finishing ??= _finish();
    try {
      await finishing;
    } finally {
      if (identical(_finishing, finishing)) _finishing = null;
    }
  }

  Future<void> _finish() async {
    if (_closed) return;
    _clearRestart();
    _voiceLevel.value = 0;
    await _starting;
    if (_closed) return;
    final nativeDictation = _nativeDictation;
    if (nativeDictation != null) {
      await nativeDictation.stop();
      _nativeDictation = null;
      _commit();
      return;
    }
    if (!_ownsRecognizer) return;
    final shouldRelease = _active || _speech.isListening;
    _commit();
    if (shouldRelease) await _cancel();
  }

  void _onResult(SpeechRecognitionResult result) => _applyResult(
    result.recognizedWords,
    result.finalResult,
    endSession: !_restartAfterPause,
  );

  void _applyResult(String words, bool isFinal, {required bool endSession}) {
    if (!_active || _closed) return;
    final text = words.trim();
    final changed = text.isNotEmpty && text != _partial;
    if (text.isNotEmpty) _partial = text;
    if (isFinal) {
      _commit(endSession: endSession);
    } else if (changed) {
      onPartialText?.call(text);
    }
  }

  void _onStatus(String status) {
    if (!_active || _closed || _finishing != null) return;
    if (status == SpeechToText.notListeningStatus) _voiceLevel.value = 0;
    if (status == SpeechToText.doneStatus) {
      if (_restartAfterPause) {
        _scheduleRestart(_restartDelay);
      } else {
        _commit();
      }
    } else if (_restartAfterPause &&
        status == SpeechToText.notListeningStatus &&
        _restartTimer == null) {
      // Some recognizers send notListening but never deliver a final result.
      _scheduleRestart(_finalResultGrace);
    }
  }

  void _onError(SpeechRecognitionError error) {
    if (!_active || _closed || _finishing != null) return;
    if (_restartAfterPause &&
        (error.errorMsg == 'error_no_match' ||
            error.errorMsg == 'error_speech_timeout')) {
      _voiceLevel.value = 0;
      _scheduleRestart(_restartDelay);
      return;
    }
    final hadWords = _partial.isNotEmpty;
    _commit();
    if (!hadWords || _restartAfterPause) onListeningError?.call(error.errorMsg);
  }

  void _scheduleRestart(Duration delay) {
    _restartTimer?.cancel();
    _restartTimer = Timer(delay, () => unawaited(_resume()));
  }

  Future<void> _resume() async {
    await _starting;
    if (!_active || _closed || _finishing != null || !_ownsRecognizer) return;
    _clearRestart();
    _commit(endSession: false);
    if (!_active || _closed || _finishing != null || !_ownsRecognizer) return;
    try {
      await _runStart(_listen());
    } catch (_) {
      _failToListen();
    }
  }

  void _clearRestart() {
    _restartTimer?.cancel();
    _restartTimer = null;
  }

  void _commit({bool endSession = true}) {
    if (!_active) return;
    final text = _partial;
    _partial = '';
    if (endSession) {
      _voiceLevel.value = 0;
      _preparing = false;
      _clearRestart();
      _setActive(false);
    }
    if (text.isNotEmpty) onText(text);
  }

  void _setActive(bool active) {
    if (_closed || _active == active) return;
    _active = active;
    notifyListeners();
  }

  void _detachListeners() {
    if (!_ownsRecognizer) return;
    _speech.statusListener = null;
    _speech.errorListener = null;
  }

  Future<void> _cancel() async {
    try {
      await _speech.cancel();
    } catch (_) {
      // The recognition service may already have stopped.
    }
  }

  @override
  void dispose() {
    _closed = true;
    _clearRestart();
    final nativeDictation = _nativeDictation;
    if (nativeDictation != null) {
      _nativeDictation = null;
      nativeDictation.dispose();
    }
    if (_ownsRecognizer) {
      _detachListeners();
      if ((nativeDictation == null && _active) || _speech.isListening) {
        unawaited(_cancel());
      }
    }
    _voiceLevel.dispose();
    super.dispose();
  }
}

class _DictatedTextBuffer {
  _DictatedTextBuffer(this.controller, this.onChanged);

  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  String? _prefix;
  String? _lastWritten;

  void write(String words, {required bool isFinal}) {
    final current = controller.text;
    final lastWritten = _lastWritten;
    final prefix = _prefix ??= current;
    if (isFinal) {
      _prefix = null;
      _lastWritten = null;
    }
    // Once the user edits an interim result, leave that utterance as edited.
    if (lastWritten != null && current != lastWritten) return;

    final separator = prefix.isEmpty || prefix.trimRight() != prefix ? '' : ' ';
    final text = '$prefix$separator$words';
    if (!isFinal) _lastWritten = text;
    if (text == current) return;

    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    onChanged?.call(text);
  }
}
