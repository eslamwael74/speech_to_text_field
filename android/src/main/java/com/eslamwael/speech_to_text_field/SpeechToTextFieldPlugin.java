package com.eslamwael.speech_to_text_field;

import android.Manifest;
import android.annotation.TargetApi;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

public final class SpeechToTextFieldPlugin implements FlutterPlugin {
    private final Handler main = new Handler(Looper.getMainLooper());
    private Context context;
    private MethodChannel channel;
    private Session session;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "speech_to_text_field/segmented");
        channel.setMethodCallHandler(this::handle);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        if (session != null) session.end(null, false);
        channel = null;
        context = null;
    }

    private boolean isSupported() {
        return Build.VERSION.SDK_INT >= 33 && SpeechRecognizer.isRecognitionAvailable(context);
    }

    private void handle(MethodCall call, MethodChannel.Result result) {
        Number id = call.argument("id");
        switch (call.method) {
            case "supported":
                result.success(isSupported());
                break;
            case "start":
                if (!isSupported() || id == null) {
                    result.error("speech_unavailable", null, null);
                } else if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO)
                        != PackageManager.PERMISSION_GRANTED) {
                    result.error("error_permission", null, null);
                } else if (session != null) {
                    result.error("error_busy", null, null);
                } else {
                    Session next = new Session(id.longValue());
                    session = next;
                    try {
                        next.start(call.argument("localeId"));
                        result.success(null);
                    } catch (Exception error) {
                        next.end(null, false);
                        result.error("speech_unavailable", null, null);
                    }
                }
                break;
            case "stop":
                if (session != null && id != null && session.id == id.longValue()) {
                    session.stop(result);
                } else {
                    result.success(null);
                }
                break;
            case "cancel":
                if (session != null && id != null && session.id == id.longValue()) {
                    session.end(null, false);
                }
                result.success(null);
                break;
            default:
                result.notImplemented();
        }
    }

    @TargetApi(33)
    private final class Session implements RecognitionListener {
        private static final int SAMPLE_RATE = 16000;
        private static final int FRAME_SIZE = 1600;
        private static final int STOP_TIMEOUT_MS = 2500;

        private final long id;
        private final Runnable stopTimeout = () -> end(null, true);
        private SpeechRecognizer recognizer;
        private AudioRecord recorder;
        private ParcelFileDescriptor readEnd;
        private ParcelFileDescriptor writeEnd;
        private volatile boolean capturing;
        private boolean workerStarted;
        private MethodChannel.Result stopResult;

        Session(long id) {
            this.id = id;
        }

        void start(String localeId) throws Exception {
            int minBuffer = AudioRecord.getMinBufferSize(
                    SAMPLE_RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
            if (minBuffer <= 0) throw new IOException("Unsupported PCM input");
            recorder = new AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, SAMPLE_RATE,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT,
                    Math.max(minBuffer * 2, FRAME_SIZE));
            ParcelFileDescriptor[] pipe = ParcelFileDescriptor.createPipe();
            readEnd = pipe[0];
            writeEnd = pipe[1];
            Os.fcntlInt(writeEnd.getFileDescriptor(), OsConstants.F_SETFL, OsConstants.O_NONBLOCK);

            Intent request = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    .putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION, RecognizerIntent.EXTRA_AUDIO_SOURCE)
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, readEnd)
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                    .putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, SAMPLE_RATE);
            if (localeId != null) {
                request.putExtra(RecognizerIntent.EXTRA_LANGUAGE, localeId.replace('_', '-'));
            }
            recognizer = SpeechRecognizer.createSpeechRecognizer(context);
            recognizer.setRecognitionListener(this);
            recorder.startRecording();
            capturing = true;
            recognizer.startListening(request);
            new Thread(this::streamAudio, "speech_to_text_field").start();
            workerStarted = true;
        }

        private void streamAudio() {
            try (ParcelFileDescriptor output = writeEnd) {
                byte[] buffer = new byte[FRAME_SIZE];
                long lastLevelAt = 0;
                while (capturing) {
                    int count = recorder.read(buffer, 0, buffer.length);
                    if (!capturing) break;
                    if (count <= 0) throw new IOException("AudioRecord failed to read");
                    long now = SystemClock.elapsedRealtime();
                    if (now - lastLevelAt >= 90) {
                        lastLevelAt = now;
                        reportLevel(buffer, count);
                    }
                    for (int offset = 0; offset < count && capturing; ) {
                        try {
                            offset += Os.write(output.getFileDescriptor(), buffer, offset, count - offset);
                        } catch (ErrnoException error) {
                            if (error.errno != OsConstants.EAGAIN && error.errno != OsConstants.EINTR) {
                                throw error;
                            }
                            // A recognizer can ignore the pipe. A nonblocking write lets Stop release it.
                            SystemClock.sleep(10);
                        }
                    }
                }
            } catch (IOException | ErrnoException | IllegalStateException error) {
                if (capturing) main.post(() -> end("speech_unavailable", true));
            } finally {
                synchronized (this) {
                    recorder.release();
                }
            }
        }

        private void reportLevel(byte[] buffer, int count) {
            double energy = 0;
            int samples = 0;
            for (int offset = 0; offset + 1 < count; offset += 8) {
                // The pipe uses little-endian 16-bit PCM.
                short sample = (short) ((buffer[offset] & 0xff) | (buffer[offset + 1] << 8));
                double normalized = sample / 32768.0;
                energy += normalized * normalized;
                samples++;
            }
            if (samples == 0) return;
            double decibels = 10 * Math.log10(Math.max(1e-9, energy / samples));
            main.post(() -> {
                if (session == this && capturing) {
                    channel.invokeMethod("level", Map.of("id", id, "decibels", decibels));
                }
            });
        }

        private synchronized void stopAudio() {
            if (!capturing) return;
            capturing = false;
            try {
                recorder.stop();
            } catch (IllegalStateException ignored) {
                // The platform may have already released its input.
            }
        }

        void stop(MethodChannel.Result result) {
            stopResult = result;
            stopAudio();
            main.postDelayed(stopTimeout, STOP_TIMEOUT_MS);
        }

        void end(String error, boolean notify) {
            if (session != this) return;
            session = null;
            main.removeCallbacks(stopTimeout);
            stopAudio();
            if (recognizer != null) recognizer.destroy();
            close(readEnd);
            if (!workerStarted) {
                if (recorder != null) recorder.release();
                close(writeEnd);
            }
            if (notify) {
                Map<String, Object> event = new HashMap<>();
                event.put("id", id);
                if (error != null && stopResult == null) event.put("error", error);
                channel.invokeMethod("ended", event);
            }
            if (stopResult != null) stopResult.success(null);
        }

        private void emit(Bundle data, boolean isFinal) {
            if (session != this || data == null) return;
            ArrayList<String> words = data.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
            if (words == null || words.isEmpty() || words.get(0).isBlank()) return;
            channel.invokeMethod("result", Map.of("id", id, "text", words.get(0), "final", isFinal));
        }

        @Override public void onReadyForSpeech(Bundle params) {}
        @Override public void onBeginningOfSpeech() {}
        @Override public void onRmsChanged(float rmsdB) {}
        @Override public void onBufferReceived(byte[] buffer) {}
        @Override public void onEndOfSpeech() {}
        @Override public void onEvent(int eventType, Bundle params) {}
        @Override public void onPartialResults(Bundle results) { emit(results, false); }
        @Override public void onSegmentResults(Bundle results) { emit(results, true); }
        @Override public void onEndOfSegmentedSession() { end(null, true); }

        @Override
        public void onResults(Bundle results) {
            emit(results, true);
            end(null, true);
        }

        @Override
        public void onError(int error) {
            String code;
            switch (error) {
                case SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS: code = "error_permission"; break;
                case SpeechRecognizer.ERROR_SPEECH_TIMEOUT: code = "error_speech_timeout"; break;
                case SpeechRecognizer.ERROR_NO_MATCH: code = "error_no_match"; break;
                default: code = "speech_unavailable";
            }
            end(code, true);
        }
    }

    private static void close(ParcelFileDescriptor descriptor) {
        if (descriptor == null) return;
        try {
            descriptor.close();
        } catch (IOException ignored) {
            // The descriptor may already be closed.
        }
    }
}
