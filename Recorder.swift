import Foundation
import AVFoundation
import Speech

/// Trådsikker holder til det aktuelle genkendelses-request, så lydtråden kan sende buffere.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func set(_ new: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); request = new; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let r = request; lock.unlock()
        r?.append(buffer)
    }

    func endAudio() {
        lock.lock(); let r = request; lock.unlock()
        r?.endAudio()
    }
}

@MainActor
final class Recorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var liveText = ""
    @Published var errorMessage: String?

    private let engine = AVAudioEngine()
    private let box = RequestBox()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "da-DK"))
    private var task: SFSpeechRecognitionTask?
    private var currentID = UUID()
    private var committed = ""
    private var partial = ""
    private var segmentTimer: Timer?
    private var segmentStart = Date()
    private var stopping = false
    private var failures = 0

    var fullText: String {
        [committed, partial].filter { !$0.isEmpty }.joined(separator: " ")
    }

    nonisolated private static func permissions() async -> Bool {
        let speechOK = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization { status in
                c.resume(returning: status == .authorized)
            }
        }
        guard speechOK else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    func start() async {
        guard !isRecording else { return }
        committed = ""
        partial = ""
        liveText = ""
        errorMessage = nil
        stopping = false
        failures = 0

        guard await Self.permissions() else {
            errorMessage = "Giv adgang til mikrofon og talegenkendelse i Indstillinger."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "Dansk talegenkendelse er ikke tilgængelig lige nu (kræver internet)."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [])
            try session.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            let box = self.box
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                box.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isRecording = true
            beginSegment()
        } catch {
            errorMessage = "Kunne ikke starte optagelse: \(error.localizedDescription)"
        }
    }

    /// Stopper og returnerer den samlede tekst.
    @discardableResult
    func stop() async -> String {
        guard isRecording else { return fullText }
        stopping = true
        segmentTimer?.invalidate()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        box.endAudio()
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        currentID = UUID()
        task?.cancel()
        task = nil
        box.set(nil)
        commitPartial()
        isRecording = false
        liveText = fullText
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        return fullText
    }

    func cancel() {
        segmentTimer?.invalidate()
        currentID = UUID()
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        task?.cancel()
        task = nil
        box.set(nil)
        isRecording = false
        committed = ""
        partial = ""
        liveText = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func reset() {
        committed = ""
        partial = ""
        liveText = ""
        errorMessage = nil
    }

    // MARK: - Segmenter (Apple begrænser ét request til ca. 1 minut)

    private func beginSegment() {
        guard let recognizer, isRecording, !stopping else { return }
        let id = UUID()
        currentID = id

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        box.set(request)
        segmentStart = Date()
        partial = ""

        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            Task { @MainActor in
                self?.handle(id: id, text: text, isFinal: isFinal, failed: failed)
            }
        }

        segmentTimer?.invalidate()
        segmentTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.rotateSegment() }
        }
    }

    private func rotateSegment() {
        guard isRecording, !stopping else { return }
        let old = task
        commitPartial()
        beginSegment()
        old?.cancel()
    }

    private func handle(id: UUID, text: String?, isFinal: Bool, failed: Bool) {
        guard id == currentID else { return }

        if let text, !text.isEmpty {
            partial = text
            failures = 0
            liveText = fullText
        }

        guard isFinal || failed else { return }
        commitPartial()
        liveText = fullText

        guard isRecording, !stopping else { return }
        if failed, Date().timeIntervalSince(segmentStart) < 1 {
            failures += 1
        }
        if failures >= 3 {
            errorMessage = "Talegenkendelsen stoppede. Tjek internetforbindelsen."
            Task { await stop() }
            return
        }
        beginSegment()
    }

    private func commitPartial() {
        guard !partial.isEmpty else { return }
        committed = committed.isEmpty ? partial : committed + " " + partial
        partial = ""
    }
}
