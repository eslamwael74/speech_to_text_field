import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Controls a dictation session started by a `SpeechToTextButton`.
class SpeechToTextFieldController extends ChangeNotifier {
  SpeechToTextFieldController({
    required this.onText,
    this.onPartialText,
    this.onListeningError,
    this.beforeListening,
  });

  /// Writes interim speech into [textController] and replaces it as recognition
  /// improves. Existing text and any manual edits are preserved.
  factory SpeechToTextFieldController.forTextField({
    required TextEditingController textController,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onListeningError,
    Future<void> Function()? beforeListening,
  }) {
    final buffer = _DictatedTextBuffer(textController, onChanged);
    return SpeechToTextFieldController(
      onText: (text) => buffer.write(text, isFinal: true),
      onPartialText: (text) => buffer.write(text, isFinal: false),
      onListeningError: onListeningError,
      beforeListening: beforeListening,
    );
  }

  /// Receives the final words for each dictation session.
  final ValueChanged<String> onText;

  /// Receives the latest complete interim phrase, not just the new words.
  final ValueChanged<String>? onPartialText;
  final ValueChanged<String>? onListeningError;
  final Future<void> Function()? beforeListening;
  final _speech = SpeechToText();

  Future<void>? _starting;
  Future<void>? _finishing;
  String _partial = '';
  bool _active = false;
  bool _closed = false;

  bool get isActive => _active;
  bool get _ownsRecognizer => _speech.statusListener == _onStatus;

  Future<void> toggle({String? localeId}) async {
    if (_starting != null || _finishing != null) return;
    if (_active) {
      await finish();
      return;
    }

    final starting = _start(localeId);
    _starting = starting;
    try {
      await starting;
    } finally {
      _starting = null;
    }
  }

  Future<void> _start(String? localeId) async {
    try {
      await beforeListening?.call();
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
      // The plugin only registers callbacks during the first initialization.
      _speech.statusListener = _onStatus;
      _speech.errorListener = _onError;
      _partial = '';
      _setActive(true);
      await _speech.listen(
        onResult: _onResult,
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
        ),
      );
    } catch (_) {
      if (!_closed && _finishing == null) {
        _commit();
        onListeningError?.call('speech_unavailable');
      }
    }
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
    await _starting;
    if (_closed || !_ownsRecognizer) return;
    final shouldRelease = _active || _speech.isListening;
    _commit();
    if (shouldRelease) await _cancel();
  }

  void _onResult(SpeechRecognitionResult result) {
    if (!_active || _closed) return;
    final text = result.recognizedWords.trim();
    final changed = text.isNotEmpty && text != _partial;
    if (text.isNotEmpty) _partial = text;
    if (result.finalResult) {
      _commit();
    } else if (changed) {
      onPartialText?.call(text);
    }
  }

  void _onStatus(String status) {
    if (!_active || _closed || status != SpeechToText.doneStatus) return;
    _commit();
  }

  void _onError(SpeechRecognitionError error) {
    if (!_active || _closed) return;
    final hadWords = _partial.isNotEmpty;
    _commit();
    if (!hadWords) onListeningError?.call(error.errorMsg);
  }

  void _commit() {
    if (!_active) return;
    final text = _partial;
    _partial = '';
    _setActive(false);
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
    if (_ownsRecognizer) {
      _detachListeners();
      if (_active || _speech.isListening) unawaited(_cancel());
    }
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
