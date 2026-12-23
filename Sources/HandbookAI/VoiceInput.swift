import AVFoundation
import CoreAudio
import HandbookCore
import Speech

/// Turns speech into a question. The microphone is only on between start and finish or cancel.
@MainActor
final class VoiceInput: ObservableObject {
    enum Phase { case idle, starting, listening, finishing }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var transcript = ""
    @Published var problem: String?
    /// Which chat box is listening.
    @Published private(set) var owner: UUID?

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var joiner = TranscriptJoiner()
    private var timer: Task<Void, Never>?
    private var run = UUID()
    private var stopsItself = true
    private var finishWhenReady = false
    private var deliver: ((String) -> Void)?

    var isActive: Bool { phase != .idle }
    func isListening(for owner: UUID) -> Bool { isActive && self.owner == owner }

    /// `stopsItself`: send after a pause (mic button), rather than when a key is released.
    func start(for owner: UUID, hints: [String], stopsItself: Bool, deliver: @escaping (String) -> Void) {
        cancel()
        let run = UUID()
        self.run = run
        self.owner = owner
        self.deliver = deliver
        self.stopsItself = stopsItself
        finishWhenReady = false
        joiner = TranscriptJoiner()
        transcript = ""
        problem = nil
        phase = .starting
        Task {
            let refusal = await Self.askPermission()
            guard self.run == run else { return }
            if let refusal { fail(refusal); return }
            do { try listen(hints: hints, run: run) } catch {
                fail((error as? VoiceError)?.message ?? "The microphone couldn't be started. \(error.localizedDescription)")
            }
        }
    }

    /// Stop listening and hand over what was heard.
    func finish() {
        switch phase {
        case .starting: finishWhenReady = true
        case .listening:
            phase = .finishing
            stopAudio()
            // The last words can take a moment to settle, but don't wait long.
            after(1.5) { $0.complete() }
        default: break
        }
    }

    func cancel() {
        run = UUID()
        timer?.cancel()
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        deliver = nil
        owner = nil
        phase = .idle
    }

    // MARK: Listening

    private struct VoiceError: Error { let message: String }

    private func listen(hints: [String], run: UUID) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), recognizer.isAvailable else {
            throw VoiceError(message: "Speech recognition isn't available right now.")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .search
        request.addsPunctuation = true
        request.contextualStrings = hints
        // Keep speech on this Mac whenever it can be.
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request

        if let file = ProcessInfo.processInfo.environment["HANDBOOKAI_AUDIO"] {
            try Self.feed(file: URL(fileURLWithPath: file), to: request) // testing, without the microphone
        } else {
            let engine = AVAudioEngine()
            self.engine = engine
            try Self.connect(engine, to: request)
        }
        task = Self.recognize(with: recognizer, request) { [weak self] text, isFinal, failed in
            guard let self, self.run == run else { return }
            self.heard(text, isFinal: isFinal, failed: failed)
        }
        phase = .listening
        if finishWhenReady { finish() } else if stopsItself { after(8) { $0.complete() } }
    }

    private func heard(_ text: String?, isFinal: Bool, failed: Bool) {
        if let text {
            let before = joiner.text
            joiner.add(text)
            transcript = joiner.text
            if stopsItself, phase == .listening, transcript != before { after(1.6) { $0.finish() } }
        }
        if isFinal || failed { complete() }
    }

    private func complete() {
        let text = joiner.text
        let deliver = deliver
        cancel()
        if text.isEmpty { problem = "I didn't catch that. Try again." } else { deliver?(text) }
    }

    private func fail(_ message: String) {
        cancel()
        problem = message
    }

    private func stopAudio() {
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        request?.endAudio()
    }

    private func after(_ seconds: Double, _ action: @escaping (VoiceInput) -> Void) {
        timer?.cancel()
        let run = run
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.run == run else { return }
            action(self)
        }
    }

    // MARK: System callbacks, which arrive on other threads

    private nonisolated static func askPermission() async -> String? {
        let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard speech == .authorized else {
            return "Speech recognition is off for HandbookAI. Turn it on in System Settings, Privacy & Security, Speech Recognition."
        }
        if ProcessInfo.processInfo.environment["HANDBOOKAI_AUDIO"] != nil { return nil }
        guard await AVCaptureDevice.requestAccess(for: .audio) else {
            return "The microphone is off for HandbookAI. Turn it on in System Settings, Privacy & Security, Microphone."
        }
        return nil
    }

    private nonisolated static func recognize(with recognizer: SFSpeechRecognizer, _ request: SFSpeechRecognitionRequest,
                                              update: @escaping @MainActor (String?, Bool, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString, isFinal = result?.isFinal ?? false, failed = error != nil
            Task { @MainActor in update(text, isFinal, failed) }
        }
    }

    private nonisolated static func connect(_ engine: AVAudioEngine, to request: SFSpeechAudioBufferRecognitionRequest) throws {
        let input = engine.inputNode
        if var device = builtInInsteadOfPhone(), let unit = input.audioUnit {
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                 &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceError(message: "No microphone was found.") }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            throw error
        }
    }

    private nonisolated static func feed(file: URL, to request: SFSpeechAudioBufferRecognitionRequest) throws {
        let audio = try AVAudioFile(forReading: file)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(audio.length)) else { return }
        try audio.read(into: buffer)
        request.append(buffer)
    }

    /// macOS can quietly pick a nearby iPhone as the microphone. When it has, use the Mac's own.
    private nonisolated static func builtInInsteadOfPhone() -> AudioDeviceID? {
        func read<T: FixedWidthInteger>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, _ value: T) -> T? {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var value = value, size = UInt32(MemoryLayout<T>.size)
            return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        func transport(_ id: AudioDeviceID) -> UInt32 {
            read(id, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, UInt32(0)) ?? 0
        }
        guard let usual = read(system, kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, AudioDeviceID(0)),
              [kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless].contains(transport(usual))
        else { return nil }

        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return nil }
        return ids.first { id in
            guard transport(id) == kAudioDeviceTransportTypeBuiltIn else { return false }
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var bytes = UInt32(0)
            return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr && bytes > 0
        }
    }
}
