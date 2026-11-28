import 'dart:async';

import 'package:flutter/material.dart';
import 'speech_to_text_button.dart';
import 'src/speech_to_text_field_controller.dart';

export 'speech_to_text_button.dart';
export 'src/speech_to_text_field_controller.dart';

/// A reusable TextField widget with speech-to-text functionality.
///
/// This widget provides a text field with a microphone button that allows
/// users to input text using voice recognition.
class SpeechToTextField extends StatefulWidget {
  /// Controller for the text field
  final TextEditingController controller;

  /// Label text for the text field
  final String labelText;

  /// Hint text for the text field
  final String hintText;

  /// Callback function when text changes
  final Function(String)? onChanged;

  /// Maximum number of lines for the text field
  final int? maxLines;

  /// Decoration for the text field
  final InputDecoration? decoration;

  /// Whether the text field is enabled
  final bool? enabled;

  /// Input action for the keyboard
  final TextInputAction? textInputAction;

  /// Focus node for the text field
  final FocusNode? focusNode;

  /// Text input type
  final TextInputType? keyboardType;

  /// Callback when speech recognition starts
  final VoidCallback? onListeningStarted;

  /// Callback when speech recognition stops
  final VoidCallback? onListeningStopped;

  /// Callback when speech recognition encounters an error
  final Function(String)? onListeningError;

  /// Custom icon for the microphone when not listening
  final IconData micIcon;

  /// Custom icon for the microphone when listening
  final IconData listeningIcon;

  /// Color of the microphone icon when not listening
  final Color? micIconColor;

  /// Color of the microphone icon when listening
  final Color listeningIconColor;

  /// Language locale for speech recognition
  final String? localeId;

  /// Position of the mic icon
  final IconPosition iconPosition;

  /// Style for the text field
  final TextStyle? style;

  const SpeechToTextField({
    super.key,
    required this.controller,
    this.labelText = '',
    this.hintText = '',
    this.onChanged,
    this.maxLines = 1,
    this.decoration,
    this.style,
    this.enabled,
    this.textInputAction,
    this.focusNode,
    this.keyboardType,
    this.onListeningStarted,
    this.onListeningStopped,
    this.onListeningError,
    this.micIcon = Icons.mic_none,
    this.listeningIcon = Icons.mic,
    this.micIconColor,
    this.listeningIconColor = Colors.red,
    this.localeId,
    this.iconPosition = IconPosition.suffix,
  });

  @override
  State<SpeechToTextField> createState() => _SpeechToTextFieldState();
}

class _SpeechToTextFieldState extends State<SpeechToTextField> {
  late SpeechToTextFieldController _dictation;
  bool _wasListening = false;

  @override
  void initState() {
    super.initState();
    _bindDictation();
  }

  @override
  void didUpdateWidget(covariant SpeechToTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _dictation.dispose();
      _wasListening = false;
      _bindDictation();
    } else if (widget.enabled == false && oldWidget.enabled != false) {
      unawaited(_dictation.finish());
    }
  }

  void _bindDictation() {
    _dictation = SpeechToTextFieldController.forTextField(
      textController: widget.controller,
      onChanged: (text) => widget.onChanged?.call(text),
      onListeningError: (error) => widget.onListeningError?.call(error),
    );
    _dictation.addListener(_notifyListeningChange);
  }

  void _notifyListeningChange() {
    final listening = _dictation.isActive;
    if (_wasListening == listening) return;
    _wasListening = listening;
    if (listening) {
      widget.onListeningStarted?.call();
    } else {
      widget.onListeningStopped?.call();
    }
  }

  @override
  void dispose() {
    _dictation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final micButton = SpeechToTextButton(
      controller: _dictation,
      enabled: widget.enabled ?? true,
      localeId: widget.localeId,
      micIcon: widget.micIcon,
      listeningIcon: widget.listeningIcon,
      micIconColor: widget.micIconColor,
      listeningIconColor: widget.listeningIconColor,
    );
    final decoration =
        widget.decoration ??
        InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        );
    return TextField(
      controller: widget.controller,
      onChanged: widget.onChanged,
      maxLines: widget.maxLines,
      enabled: widget.enabled,
      textInputAction: widget.textInputAction,
      focusNode: widget.focusNode,
      keyboardType: widget.keyboardType,
      decoration: widget.iconPosition == IconPosition.suffix
          ? decoration.copyWith(suffixIcon: micButton)
          : decoration.copyWith(prefixIcon: micButton),
      style: widget.style,
    );
  }
}

/// Position for the mic icon in the TextField
enum IconPosition {
  /// Show the mic icon as a prefix
  prefix,

  /// Show the mic icon as a suffix
  suffix,
}
