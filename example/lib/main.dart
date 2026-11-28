import 'package:flutter/material.dart';
import 'package:speech_to_text_field/speech_to_text_field.dart';

void main() => runApp(const SpeechToTextExample());

class SpeechToTextExample extends StatelessWidget {
  const SpeechToTextExample({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Speech to Text Field',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      home: const ExamplePage(),
    );
  }
}

enum _Example { builtIn, custom }

class ExamplePage extends StatefulWidget {
  const ExamplePage({super.key});

  @override
  State<ExamplePage> createState() => _ExamplePageState();
}

class _ExamplePageState extends State<ExamplePage> {
  final _builtInText = TextEditingController();
  final _customText = TextEditingController();
  late final _customDictation = SpeechToTextFieldController.forTextField(
    textController: _customText,
    onListeningError: _showListeningError,
    beforeListening: () async {
      if (_error != null) setState(() => _error = null);
    },
  );

  _Example _example = _Example.builtIn;
  String _localeId = 'en_US';
  bool _builtInListening = false;
  String? _error;

  bool get _isListening => _example == _Example.builtIn
      ? _builtInListening
      : _customDictation.isActive;

  @override
  void dispose() {
    _customDictation.dispose();
    _customText.dispose();
    _builtInText.dispose();
    super.dispose();
  }

  void _showListeningError(String error) {
    setState(() {
      _error = switch (error) {
        'error_no_match' || 'error_speech_timeout' =>
          'No speech was recognized. Tap the mic to try again.',
        _ =>
          'Dictation could not start. Check microphone and speech permissions.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _customDictation,
      builder: (context, child) => Scaffold(
        appBar: AppBar(title: const Text('Speech to Text Field')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<_Example>(
                      segments: const [
                        ButtonSegment(
                          value: _Example.builtIn,
                          label: Text('Built-in field'),
                        ),
                        ButtonSegment(
                          value: _Example.custom,
                          label: Text('Custom field'),
                        ),
                      ],
                      selected: {_example},
                      onSelectionChanged: _isListening
                          ? null
                          : (selection) => setState(() {
                              _example = selection.single;
                              _error = null;
                            }),
                    ),
                    const SizedBox(height: 20),
                    DropdownButtonFormField<String>(
                      initialValue: _localeId,
                      decoration: const InputDecoration(
                        labelText: 'Spoken language',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'en_US',
                          child: Text('English (US)'),
                        ),
                        DropdownMenuItem(
                          value: 'ar_EG',
                          child: Text('Arabic (Egypt)'),
                        ),
                      ],
                      onChanged: _isListening
                          ? null
                          : (locale) {
                              if (locale == null) return;
                              setState(() {
                                _localeId = locale;
                                _error = null;
                              });
                            },
                    ),
                    const SizedBox(height: 20),
                    Directionality(
                      textDirection: _localeId == 'ar_EG'
                          ? TextDirection.rtl
                          : TextDirection.ltr,
                      child: _example == _Example.builtIn
                          ? _buildBuiltInField()
                          : _buildCustomField(context),
                    ),
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _isListening
                            ? 'Listening… Words appear as you speak.'
                            : _error ??
                                  'Tap the mic to dictate. You can edit the text at any time.',
                        style: _error == null || _isListening
                            ? null
                            : TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBuiltInField() {
    return SpeechToTextField(
      controller: _builtInText,
      localeId: _localeId,
      hintText: 'Write or dictate a note',
      maxLines: 4,
      keyboardType: TextInputType.multiline,
      onListeningStarted: () => setState(() {
        _builtInListening = true;
        _error = null;
      }),
      onListeningStopped: () => setState(() => _builtInListening = false),
      onListeningError: _showListeningError,
    );
  }

  Widget _buildCustomField(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // A standalone mic adds dictation without owning the field's appearance.
    return TextField(
      controller: _customText,
      minLines: 3,
      maxLines: 5,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => _customDictation.finish(),
      decoration: InputDecoration(
        hintText: 'Write or dictate a note',
        filled: true,
        fillColor: colors.surfaceContainerHighest,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
        suffixIcon: SpeechToTextButton(
          controller: _customDictation,
          localeId: _localeId,
          micIcon: Icons.mic_outlined,
          micIconColor: colors.primary,
          startTooltip: _localeId == 'ar_EG'
              ? 'بدء الإملاء'
              : 'Start dictation',
          stopTooltip: _localeId == 'ar_EG'
              ? 'إيقاف الإملاء'
              : 'Stop dictation',
        ),
      ),
    );
  }
}
