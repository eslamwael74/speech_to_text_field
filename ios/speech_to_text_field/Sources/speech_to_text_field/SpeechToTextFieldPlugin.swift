import AVFoundation
import Flutter
import Speech

public final class SpeechToTextFieldPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "speech_to_text_field/segmented", binaryMessenger: registrar.messenger())
        let plugin = SpeechToTextFieldPlugin(channel: channel)
        registrar.addMethodCallDelegate(plugin, channel: channel)
        registrar.publish(plugin)
    }

    private let channel: FlutterMethodChannel

    #if compiler(>=6.2)
    @MainActor private var session: Any?
    #endif

    private init(channel: FlutterMethodChannel) {
        self.channel = channel
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Task { @MainActor in await handleDictation(call, result: result) }
            return
        }
        #endif
        result(call.method == "supported" ? false : FlutterMethodNotImplemented)
    }

    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Task { @MainActor in (session as? AppleDictationSession)?.cancel() }
        }
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    @MainActor
    private func handleDictation(_ call: FlutterMethodCall, result: @escaping FlutterResult) async {
        let arguments = call.arguments as? [String: Any]
        let locale = (arguments?["localeId"] as? String).map(Locale.init(identifier:))
            ?? Locale.current
        let id = arguments?["id"] as? Int
        let active = session as? AppleDictationSession

        switch call.method {
        case "supported":
            result(await AppleDictationSession.supportedLocale(locale) != nil)
        case "start":
            guard let id else {
                result(FlutterError(code: "speech_unavailable", message: nil, details: nil))
                return
            }
            guard active == nil else {
                result(FlutterError(code: "error_busy", message: nil, details: nil))
                return
            }
            let next = AppleDictationSession(id: id, channel: channel) { [weak self] in
                self?.session = nil
            }
            session = next
            next.start(locale)
            result(nil)
        case "stop":
            if let active, active.id == id {
                active.stop(result)
            } else {
                result(nil)
            }
        case "cancel":
            if let active, active.id == id { active.cancel() }
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
    #endif
}

#if compiler(>=6.2)
@available(iOS 26.0, *)
@MainActor
private final class AppleDictationSession {
    private enum CaptureError: Error {
        case unavailable
    }

    let id: Int
    private let channel: FlutterMethodChannel
    private let onEnd: () -> Void
    private let engine = AVAudioEngine()
    private var audioSessionSettings: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzer: SpeechAnalyzer?
    private var startupTask: Task<Void, Never>?
    private var resultTask: Task<Void, Never>?
    private var finalizationTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var interruptionObserver: NSObjectProtocol?
    private var stopResult: FlutterResult?
    private var hasTap = false
    private var ended = false

    init(id: Int, channel: FlutterMethodChannel, onEnd: @escaping () -> Void) {
        self.id = id
        self.channel = channel
        self.onEnd = onEnd
    }

    static func supportedLocale(_ locale: Locale) async -> Locale? {
        if let equivalent = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
            return equivalent
        }
        let language = locale.language.languageCode
        return await DictationTranscriber.supportedLocales.first {
            $0.language.languageCode == language
        }
    }

    func start(_ locale: Locale) {
        startupTask = Task {
            do {
                let granted = await AVAudioApplication.requestRecordPermission()
                try Task.checkCancellation()
                guard granted else {
                    end(error: "error_permission")
                    return
                }
                guard let supported = await Self.supportedLocale(locale) else {
                    throw CaptureError.unavailable
                }
                let transcriber = DictationTranscriber(
                    locale: supported, preset: .progressiveLongDictation)
                if let download = try await AssetInventory.assetInstallationRequest(
                    supporting: [transcriber]) {
                    try await download.downloadAndInstall()
                }
                try Task.checkCancellation()
                try await startAudio(transcriber)
            } catch is CancellationError {
                // Stop can cancel a pending permission prompt or model setup.
            } catch {
                end(error: "speech_unavailable")
            }
        }
    }

    private func startAudio(_ transcriber: DictationTranscriber) async throws {
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber]) else {
            throw CaptureError.unavailable
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.prepareToAnalyze(in: format)
        try Task.checkCancellation()
        self.analyzer = analyzer

        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        self.input = input
        resultTask = Task {
            do {
                for try await result in transcriber.results {
                    guard !ended else { return }
                    channel.invokeMethod("result", arguments: [
                        "id": id, "text": String(result.text.characters), "final": result.isFinal,
                    ])
                }
                end()
            } catch {
                end(error: "speech_unavailable")
            }
        }
        try await analyzer.start(inputSequence: stream)
        try Task.checkCancellation()
        guard !ended else { return }

        let audio = AVAudioSession.sharedInstance()
        audioSessionSettings = (audio.category, audio.mode, audio.categoryOptions)
        try audio.setCategory(.record, mode: .measurement)
        try audio.setActive(true)
        let node = engine.inputNode
        let microphoneFormat = node.outputFormat(forBus: 0)
        guard microphoneFormat.sampleRate > 0, microphoneFormat.channelCount > 0,
              let converter = AVAudioConverter(from: microphoneFormat, to: format) else {
            throw CaptureError.unavailable
        }
        let capture = DictationAudioCapture(converter: converter, input: input) { [weak self] decibels in
            Task { @MainActor in
                guard let self, !self.ended, self.hasTap else { return }
                self.channel.invokeMethod("level", arguments: ["id": self.id, "decibels": decibels])
            }
        }
        node.installTap(onBus: 0, bufferSize: 2048, format: microphoneFormat) { buffer, _ in
            capture.append(buffer)
        }
        hasTap = true
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: audio, queue: .main
        ) { [weak self] notification in
            if notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                == AVAudioSession.InterruptionType.began.rawValue {
                Task { @MainActor in self?.end(error: "speech_unavailable") }
            }
        }
        engine.prepare()
        try engine.start()
        channel.invokeMethod("ready", arguments: ["id": id])
    }

    func stop(_ result: @escaping FlutterResult) {
        stopResult = result
        guard let analyzer, hasTap else {
            end()
            return
        }
        releaseAudio()
        finalizationTask = Task {
            do {
                try await analyzer.finalizeAndFinishThroughEndOfInput()
            } catch {
                end()
            }
        }
        timeoutTask = Task {
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if !Task.isCancelled { end() }
        }
    }

    func cancel() { end(notify: false) }

    private func releaseAudio() {
        if hasTap {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        input?.finish()
        input = nil
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
            interruptionObserver = nil
        }
        if let (category, mode, options) = audioSessionSettings {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(category, mode: mode, options: options)
            audioSessionSettings = nil
        }
    }

    private func end(error: String? = nil, notify: Bool = true) {
        guard !ended else { return }
        ended = true
        releaseAudio()
        startupTask?.cancel()
        resultTask?.cancel()
        finalizationTask?.cancel()
        timeoutTask?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
        onEnd()
        if notify {
            var arguments: [String: Any] = ["id": id]
            if let error, stopResult == nil { arguments["error"] = error }
            channel.invokeMethod("ended", arguments: arguments)
        }
        stopResult?(nil)
        stopResult = nil
    }

}

@available(iOS 26.0, *)
private final class DictationAudioCapture: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let input: AsyncStream<AnalyzerInput>.Continuation
    private let onLevel: @Sendable (Double) -> Void
    private var lastLevelAt: TimeInterval = 0

    init(
        converter: AVAudioConverter,
        input: AsyncStream<AnalyzerInput>.Continuation,
        onLevel: @escaping @Sendable (Double) -> Void
    ) {
        self.converter = converter
        self.input = input
        self.onLevel = onLevel
    }

    // AVAudioEngine calls this from one input tap. The converter is only used there.
    func append(_ buffer: AVAudioPCMBuffer) {
        reportLevel(buffer)
        let format = converter.outputFormat
        let frameCount = ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate)
        guard let output = AVAudioPCMBuffer(
            pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount) + 64
        ) else { return }
        var supplied = false
        let status = converter.convert(to: output, error: nil) { _, state in
            if supplied {
                state.pointee = .noDataNow
                return nil
            }
            supplied = true
            state.pointee = .haveData
            return buffer
        }
        if status != .error, output.frameLength > 0 {
            input.yield(AnalyzerInput(buffer: output))
        }
    }

    private func reportLevel(_ buffer: AVAudioPCMBuffer) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastLevelAt >= 0.09,
              buffer.frameLength > 0,
              let samples = buffer.floatChannelData?[0] else { return }
        lastLevelAt = now
        var energy = 0.0
        var count = 0
        for index in stride(from: 0, to: Int(buffer.frameLength), by: 4) {
            let sample = Double(samples[index * buffer.stride])
            energy += sample * sample
            count += 1
        }
        onLevel(10 * log10(max(1e-9, energy / Double(count))))
    }
}
#endif
