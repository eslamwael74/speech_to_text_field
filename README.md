# Speech to Text Field

[![pub package](https://img.shields.io/pub/v/speech_to_text_field.svg)](https://pub.dev/packages/speech_to_text_field)
[![license](https://img.shields.io/badge/license-MIT-blue.svg)](https://opensource.org/licenses/MIT)

A Flutter widget that provides a TextField with built-in speech-to-text functionality. This widget makes it easy to add voice input capabilities to your app with minimal setup.

## Features

- 🎤 Easy-to-use TextField with integrated microphone button
- Editable text updates as you speak
- Standalone microphone button for custom fields
- 📱 Works on Android, iOS, macOS, and Web
- 🔄 Seamless integration with existing Flutter apps
- 🌈 Customizable appearance and behavior
- 🗣️ Support for different languages
- ⚙️ Event callbacks for listening state changes
- 📝 Compatible with all standard TextField functionalities

## Screenshots

<p float="left">
  <img src="screenshots/screenshot1.png" width="250" alt="Basic Speech to Text Field" />
  <img src="screenshots/screenshot2.png" width="250" alt="Custom Speech to Text Field" />
  <img src="screenshots/screenshot3.png" width="250" alt="Custom Speech to Text Field with multiple lines and listening" />
</p>

## Requirements

- Flutter 3.44 and Dart 3.12 or later
- iOS 10.0+ / Android 21+ (Android 5.0 Lollipop) / macOS 10.15+ / Modern browsers
- Microphone permissions configured in your app

## Installation

Add this to your package's `pubspec.yaml` file:

```yaml
dependencies:
  speech_to_text_field: ^0.2.4
```

Then run:

```bash
flutter pub get
```

### Platform Setup

#### Android

Add the following permissions to your `AndroidManifest.xml` file:

```xml
<uses-permission android:name="android.permission.RECORD_AUDIO" />
<uses-permission android:name="android.permission.INTERNET" />
```

For apps targeting Android 11 or later, include the speech recognition service in
the manifest's `<queries>` section:

```xml
<queries>
  <intent>
    <action android:name="android.speech.RecognitionService" />
  </intent>
</queries>
```

#### iOS

Add the following to your `Info.plist` file:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>This app needs access to your microphone for speech recognition</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>This app needs access to speech recognition to convert your speech to text</string>
```

#### macOS

Add the following to your `macos/Runner/Info.plist` file:

```xml
<key>NSMicrophoneUsageDescription</key>
<string>This app needs access to your microphone for speech recognition</string>
<key>NSSpeechRecognitionUsageDescription</key>
<string>This app needs access to speech recognition to convert your speech to text</string>
```

Also, enable the microphone capability in `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`:

```xml
<key>com.apple.security.device.audio-input</key>
<true/>
```

#### Web

For web support, no additional setup is required. However, be aware that:
- Speech recognition on the web uses the browser's built-in SpeechRecognition API
- It's only available in secure contexts (HTTPS)
- Browser support varies (Chrome has the best support)

## Usage

Basic usage example:

```dart
import 'package:flutter/material.dart';
import 'package:speech_to_text_field/speech_to_text_field.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: SpeechInputExample(),
    );
  }
}

class SpeechInputExample extends StatefulWidget {
  @override
  State<SpeechInputExample> createState() => _SpeechInputExampleState();
}

class _SpeechInputExampleState extends State<SpeechInputExample> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Speech to Text Field Example'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            SpeechToTextField(
              controller: _controller,
              labelText: 'Speak something',
              hintText: 'Tap the mic and start speaking',
              onListeningStarted: () {
                print('Started listening');
              },
              onListeningStopped: () {
                print('Stopped listening');
              },
              onListeningError: (error) {
                print('Error: $error');
              },
            ),
            const SizedBox(height: 20),
            Text('The text will appear here: ${_controller.text}'),
          ],
        ),
      ),
    );
  }
}
```

## Customization

`SpeechToTextField` provides many customization options:

```dart
SpeechToTextField(
  controller: _controller,
  labelText: 'Custom label',
  hintText: 'Custom hint',
  maxLines: 3,
  keyboardType: TextInputType.multiline,
  micIcon: Icons.mic_outlined,
  listeningIcon: Icons.record_voice_over,
  micIconColor: Colors.blue,
  listeningIconColor: Colors.green,
  iconPosition: IconPosition.prefix,
  localeId: 'en_US', // Specify language locale
  decoration: InputDecoration(
    filled: true,
    fillColor: Colors.grey[200],
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
    ),
  ),
  style: TextStyle(
    fontSize: 16,
    color: Colors.black,
  ),
);
```

## Advanced Features

### Supported Languages

The widget supports multiple languages for speech recognition. You can specify the language by setting the `localeId` parameter:

```dart
SpeechToTextField(
  controller: _controller,
  localeId: 'ar_EG', // Arabic (Egyptian dialect)
)
```

Common locale IDs:
- English (US): 'en_US'
- English (UK): 'en_GB'
- Arabic (EG): 'ar_EG'
- Spanish: 'es_ES'
- French: 'fr_FR'
- German: 'de_DE'
- Chinese (Simplified): 'zh_CN'
- Japanese: 'ja_JP'

### Listening Events

The widget provides callbacks for different speech recognition events:

```dart
SpeechToTextField(
  controller: _controller,
  onListeningStarted: () {
    // Called when speech recognition starts
  },
  onListeningStopped: () {
    // Called when speech recognition stops
  },
  onListeningError: (error) {
    // Called when there's an error with speech recognition
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Speech error: $error')),
    );
  },
)
```

### Dictation in a custom text field

Create a `SpeechToTextFieldController.forTextField` with your
`TextEditingController`, then pass it to `SpeechToTextButton` in your field's
`suffixIcon`. Interim words appear in the field as the user speaks. Each new
interim result replaces the previous one. Use `localeId` to select
the spoken language and `startTooltip` and `stopTooltip` for localized labels.
Dispose the controller with the field. Call `await controller.finish()` before
starting another microphone feature to keep any recognized words and release
the microphone.

Pass `keepListening: true` to keep dictating across pauses. On Android 13 and
later, supported speech services process several phrases in one microphone
session. Older Android versions and services that ignore segmented input can
end dictation after one phrase.

On iOS 26 and later, supported languages use Apple’s on-device long-form
dictation when the app is built with Xcode 26 or later. The first session may
need to download the language model. Use `controller.isPreparing` to show when
the microphone is getting ready. Older iOS versions and unsupported languages
use the existing speech recognizer.

Call `finish()` to keep recognized text and release the mic when the user
leaves the screen or the app goes into the background.

Use `controller.voiceLevel` to animate a microphone indicator based on input
level while dictating. The value ranges from zero for quiet input to one for
loud input and resets when the session stops.

## Contributing

Contributions are welcome! If you find a bug or want a feature, please open an issue on GitHub. If you want to contribute code, please fork the repository and submit a pull request.

## License

This project is licensed under the MIT License - see the LICENSE file for details.
