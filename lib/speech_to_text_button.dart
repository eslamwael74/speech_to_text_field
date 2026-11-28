import 'package:flutter/material.dart';

import 'src/speech_to_text_field_controller.dart';

/// Adds dictation to a custom text field without replacing its decoration.
class SpeechToTextButton extends StatelessWidget {
  const SpeechToTextButton({
    super.key,
    required this.controller,
    this.localeId,
    this.enabled = true,
    this.startTooltip = 'Start dictation',
    this.stopTooltip = 'Stop dictation',
    this.micIcon = Icons.mic_none,
    this.listeningIcon = Icons.stop_circle_outlined,
    this.micIconColor,
    this.listeningIconColor,
  });

  final SpeechToTextFieldController controller;
  final String? localeId;
  final bool enabled;
  final String startTooltip;
  final String stopTooltip;
  final IconData micIcon;
  final IconData listeningIcon;
  final Color? micIconColor;
  final Color? listeningIconColor;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final listening = controller.isActive;
        return IconButton(
          onPressed: enabled
              ? () => controller.toggle(localeId: localeId)
              : null,
          tooltip: listening ? stopTooltip : startTooltip,
          icon: Icon(
            listening ? listeningIcon : micIcon,
            color: enabled
                ? listening
                      ? listeningIconColor ??
                            Theme.of(context).colorScheme.error
                      : micIconColor
                : null,
          ),
        );
      },
    );
  }
}
