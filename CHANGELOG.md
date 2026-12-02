# Changelog for speech_to_text_field package

## 0.2.4

* Expose live microphone levels for custom dictation indicators.

## 0.2.3

* Keep opt-in dictation in one on-device Apple Speech session across pauses on iOS 26 and later for supported languages.

## 0.2.2

* Use one audio session for opt-in Android dictation across pauses on Android 13 and later when the speech service supports segmented recognition. Android no longer restarts recognition at each pause.

## 0.2.1

* Add opt-in `keepListening` support for custom fields. Dictation resumes after a phrase ends or the recognizer times out, and stopping keeps the words recognized so far.

## 0.2.0

* Update `speech_to_text` to `^7.5.0`.
* Require Dart 3.12 and Flutter 3.44 to match the speech recognition dependency.
* Request speech permissions when the microphone is tapped.
* Add `SpeechToTextButton` and `SpeechToTextFieldController` for custom text fields and microphone handoff.
* Reconnect speech callbacks when the field is reopened.
* Display interim dictation as the user speaks and replace it as recognition improves.

## 0.1.3
* update the changelog features

## 0.1.2
* Add style to the text field


## 0.1.1

* Updated documentation with screenshots
* Improved error handling

## 0.1.0

* Initial release of the speech_to_text_field package
* Core features:
  * TextField with integrated microphone button for speech input
  * Support for Android, iOS, macOS, and Web
  * Customizable appearance and behavior
  * Support for different languages
  * Event callbacks for speech recognition states
  * Compatible with standard TextField functionalities
