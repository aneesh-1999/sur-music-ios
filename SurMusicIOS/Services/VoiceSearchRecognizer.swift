import Foundation
import UIKit
import AVFoundation
import Speech
import Observation

/// Native macOS Voice Search recognizer using AVAudioEngine + SFSpeechRecognizer,
/// with thread-safe nonisolated audio tap, on-device fallback, auto-silence commit,
/// live audio level metering, and System Settings / Dictation helpers.
@MainActor
@Observable
final class VoiceSearchRecognizer {
    private(set) var isListening: Bool = false
    private(set) var audioLevel: Float = 0
    private(set) var liveTranscript: String = ""
    private(set) var errorMessage: String?
    private(set) var needsMicrophoneSettings: Bool = false
    private(set) var needsSpeechSettings: Bool = false

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var silenceTimer: Task<Void, Never>?
    private var maxDurationTimer: Task<Void, Never>?
    private var didFallbackToOnDevice = false
    private var isStoppingIntentionally = false

    private let speechRecognizer: SFSpeechRecognizer? = {
        if let current = SFSpeechRecognizer(locale: Locale.current) {
            return current
        }
        return SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    }()

    func dismissError() {
        errorMessage = nil
        needsMicrophoneSettings = false
        needsSpeechSettings = false
    }

    func openPrivacySettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    func toggleListening(
        onTranscript: @escaping (String) -> Void,
        onCommit: (() -> Void)? = nil
    ) {
        if isListening {
            stopListening()
            if !liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                onCommit?()
            }
        } else {
            startListening(onTranscript: onTranscript, onCommit: onCommit)
        }
    }

    func stopListening() {
        isStoppingIntentionally = true
        silenceTimer?.cancel()
        silenceTimer = nil
        maxDurationTimer?.cancel()
        maxDurationTimer = nil

        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()

        audioEngine = nil
        recognitionRequest = nil
        recognitionTask = nil
        isListening = false
        audioLevel = 0

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func startListening(
        onTranscript: @escaping (String) -> Void,
        onCommit: (() -> Void)?
    ) {
        dismissError()
        liveTranscript = ""
        didFallbackToOnDevice = false

        // Step 1: Verify / request Microphone TCC permission first.
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        switch micStatus {
        case .authorized:
            checkSpeechAuthorizationAndStart(onTranscript: onTranscript, onCommit: onCommit)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if granted {
                        self.checkSpeechAuthorizationAndStart(onTranscript: onTranscript, onCommit: onCommit)
                    } else {
                        self.needsMicrophoneSettings = true
                        self.errorMessage = "Microphone access was denied. Enable Sur Music in System Settings → Privacy & Security → Microphone."
                    }
                }
            }
        case .denied, .restricted:
            needsMicrophoneSettings = true
            errorMessage = "Microphone access is turned off. Enable Sur Music in System Settings → Privacy & Security → Microphone."
        @unknown default:
            checkSpeechAuthorizationAndStart(onTranscript: onTranscript, onCommit: onCommit)
        }
    }

    private func checkSpeechAuthorizationAndStart(
        onTranscript: @escaping (String) -> Void,
        onCommit: (() -> Void)?
    ) {
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        switch speechStatus {
        case .authorized:
            beginAudioCapture(forceOnDevice: false, onTranscript: onTranscript, onCommit: onCommit)
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { [weak self] status in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if status == .authorized {
                        self.beginAudioCapture(forceOnDevice: false, onTranscript: onTranscript, onCommit: onCommit)
                    } else {
                        self.needsSpeechSettings = true
                        self.errorMessage = "Speech Recognition access is required. Enable Sur Music in System Settings → Privacy & Security → Speech Recognition."
                    }
                }
            }
        case .denied, .restricted:
            needsSpeechSettings = true
            errorMessage = "Speech Recognition is turned off. Enable Sur Music in System Settings → Privacy & Security → Speech Recognition."
        @unknown default:
            beginAudioCapture(forceOnDevice: false, onTranscript: onTranscript, onCommit: onCommit)
        }
    }

    private func beginAudioCapture(
        forceOnDevice: Bool,
        onTranscript: @escaping (String) -> Void,
        onCommit: (() -> Void)?
    ) {
        stopListening()
        isStoppingIntentionally = false

        guard let speechRecognizer else {
            errorMessage = "Speech recognition is not supported for your current system language."
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "Could not activate iPhone microphone: \(error.localizedDescription)"
            return
        }

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)

        guard format.sampleRate > 0, format.channelCount > 0 else {
            errorMessage = "No active microphone input device was found on this iPhone."
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        if forceOnDevice && speechRecognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        Self.installNonisolatedAudioTap(on: inputNode, format: format, request: request) { [weak self] level in
            Task { @MainActor [weak self] in
                guard let self, self.isListening else { return }
                self.audioLevel = level
            }
        }

        do {
            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.recognitionRequest = request
            self.isListening = true

            // Safety cap: stop automatically after 15 seconds if left open.
            self.maxDurationTimer = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled, self.isListening else { return }
                let hadSpeech = !self.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                self.stopListening()
                if hadSpeech {
                    onCommit?()
                }
            }

            self.recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
                let transcript = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let errDesc = error?.localizedDescription

                Task { @MainActor [weak self] in
                    guard let self else { return }

                    if let transcript, !transcript.isEmpty {
                        let cleaned = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                        self.liveTranscript = cleaned
                        onTranscript(cleaned)
                        self.scheduleSilenceAutoCommit(onCommit: onCommit)
                    }

                    if isFinal {
                        self.stopListening()
                        if !self.liveTranscript.isEmpty {
                            onCommit?()
                        }
                        return
                    }

                    if let errDesc {
                        guard !self.isStoppingIntentionally else { return }

                        // If server recognition failed and on-device recognition is available, retry on-device automatically.
                        if !forceOnDevice,
                           !self.didFallbackToOnDevice,
                           self.liveTranscript.isEmpty,
                           speechRecognizer.supportsOnDeviceRecognition {
                            self.didFallbackToOnDevice = true
                            self.beginAudioCapture(forceOnDevice: true, onTranscript: onTranscript, onCommit: onCommit)
                            return
                        }

                        let captured = !self.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        self.stopListening()
                        if captured {
                            onCommit?()
                        } else {
                            self.errorMessage = "Voice search couldn't hear speech (\(errDesc)). Check Microphone & Dictation settings or try again."
                        }
                    }
                }
            }
        } catch {
            stopListening()
            errorMessage = "Could not start microphone: \(error.localizedDescription)"
        }
    }

    private func scheduleSilenceAutoCommit(onCommit: (() -> Void)?) {
        silenceTimer?.cancel()
        silenceTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard let self, !Task.isCancelled, self.isListening else { return }
            self.stopListening()
            onCommit?()
        }
    }

    /// Installed from a nonisolated context so CoreAudio's real-time IO thread never triggers
    /// a @MainActor isolation assertion when delivering audio buffers.
    private nonisolated static func installNonisolatedAudioTap(
        on inputNode: AVAudioInputNode,
        format: AVAudioFormat,
        request: SFSpeechAudioBufferRecognitionRequest,
        onLevelUpdate: @escaping @Sendable (Float) -> Void
    ) {
        final class TapThrottle: @unchecked Sendable {
            var counter: Int = 0
        }
        let throttle = TapThrottle()

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)

            throttle.counter += 1
            guard throttle.counter % 4 == 0,
                  let channelData = buffer.floatChannelData?[0] else {
                return
            }
            let frameLength = Int(buffer.frameLength)
            guard frameLength > 0 else { return }

            var sumSquares: Float = 0
            for i in 0..<frameLength {
                let sample = channelData[i]
                sumSquares += sample * sample
            }
            let rms = sqrt(sumSquares / Float(frameLength))
            let normalized = min(max(rms * 8.5, 0), 1)
            onLevelUpdate(normalized)
        }
    }
}
