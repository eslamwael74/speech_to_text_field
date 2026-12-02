import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:speech_to_text_field/speech_to_text_field.dart';

void main() {
  testWidgets('iOS waits for microphone readiness and keeps the final text', (
    tester,
  ) async {
    const channel = MethodChannel('speech_to_text_field/segmented');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    Future<void> emit(
      int id,
      String method, [
      Map<String, Object> data = const {},
    ]) => messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, {'id': id, ...data}),
      ),
      null,
    );

    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'stop') {
        await emit(call.arguments['id'] as int, 'result', {
          'text': 'كابل كهرباء وعلبة توزيع',
          'final': true,
        });
      }
      return call.method == 'supported' ? true : null;
    });
    final field = TextEditingController(text: 'Request');
    final dictation = SpeechToTextFieldController.forTextField(
      textController: field,
      keepListening: true,
    );
    addTearDown(() {
      dictation.dispose();
      field.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    });

    await dictation.toggle(localeId: 'ar_EG');
    expect(dictation.isActive, isTrue);
    expect(dictation.isPreparing, isTrue);
    expect(calls.map((call) => call.method), ['supported', 'start']);
    expect(calls.first.arguments['localeId'], 'ar_EG');
    final id = calls.last.arguments['id'] as int;

    await emit(id, 'level', {'decibels': -18.0});
    expect(dictation.voiceLevel.value, 0);
    await emit(id, 'ready');
    expect(dictation.isPreparing, isFalse);
    await emit(id, 'level', {'decibels': -18.0});
    expect(dictation.voiceLevel.value, greaterThan(0));
    await emit(id, 'level', {'decibels': -70.0});
    expect(dictation.voiceLevel.value, 0);
    await emit(id, 'result', {'text': 'كابل كهرباء', 'final': false});
    await tester.pump(const Duration(seconds: 10));
    expect(dictation.isActive, isTrue);
    expect(calls.map((call) => call.method), ['supported', 'start']);
    await emit(id, 'result', {'text': 'كابل كهرباء وعلبة', 'final': false});
    await emit(id, 'level', {'decibels': -19.0});
    await dictation.finish();
    expect(dictation.isActive, isFalse);
    expect(dictation.voiceLevel.value, 0);
    await emit(id, 'level', {'decibels': -10.0});
    expect(dictation.voiceLevel.value, 0);
    expect(field.text, 'Request كابل كهرباء وعلبة توزيع');
    expect(calls.map((call) => call.method), ['supported', 'start', 'stop']);
  }, variant: const TargetPlatformVariant({TargetPlatform.iOS}));
}
