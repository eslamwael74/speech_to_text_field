import 'dart:async';

import 'package:flutter/services.dart';

class NativeDictation {
  NativeDictation({
    required this.onReady,
    required this.onLevel,
    required this.onResult,
    required this.onEnded,
  });

  static const _channel = MethodChannel('speech_to_text_field/segmented');
  static NativeDictation? _current;
  static int _nextId = 0;

  final void Function() onReady;
  final void Function(double decibels) onLevel;
  final void Function(String text, bool isFinal) onResult;
  final void Function(String? error) onEnded;
  final int _id = ++_nextId;

  static Future<bool> isSupported(String? localeId) async {
    try {
      return await _channel.invokeMethod<bool>('supported', {
            'localeId': localeId,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> start(String? localeId) async {
    if (_current != null) throw PlatformException(code: 'error_busy');
    _current = this;
    _channel.setMethodCallHandler(_dispatch);
    try {
      await _channel.invokeMethod<void>('start', {
        'id': _id,
        'localeId': localeId,
      });
    } catch (_) {
      _detach();
      rethrow;
    }
  }

  static Future<void> _dispatch(MethodCall call) async {
    final session = _current;
    if (session == null) return;
    final arguments = call.arguments as Map<Object?, Object?>;
    if (arguments['id'] != session._id) return;
    switch (call.method) {
      case 'ready':
        session.onReady();
      case 'level':
        session.onLevel((arguments['decibels'] as num).toDouble());
      case 'result':
        session.onResult(
          arguments['text'] as String,
          arguments['final'] as bool,
        );
      case 'ended':
        session._detach();
        session.onEnded(arguments['error'] as String?);
    }
  }

  Future<void> stop() async {
    if (_current != this) return;
    try {
      await _channel.invokeMethod<void>('stop', {'id': _id});
    } on PlatformException {
      await _cancel();
    } finally {
      _detach();
    }
  }

  void dispose() {
    if (_current != this) return;
    _detach();
    unawaited(_cancel());
  }

  Future<void> _cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel', {'id': _id});
    } on PlatformException {
      // The platform may already have ended the session.
    } on MissingPluginException {
      // The engine may already be detached.
    }
  }

  void _detach() {
    if (_current == this) _current = null;
  }
}
