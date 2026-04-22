import Foundation
import Speech
import AVFoundation

/// Real-time speech recognition using Apple Speech framework
class SpeechRecognitionService: ObservableObject {
    
    @Published var isListening = false
    @Published var transcript = ""
    @Published var isAvailable = false
    
    private let speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    
    // Auto-stop after silence
    private var silenceTimer: Timer?
    private let silenceTimeout: TimeInterval = 2.0
    
    var onTranscriptFinalized: ((String) -> Void)?
    
    init() {
        let lang = AIConfig.responseLanguage == "zh" ? "zh-CN" : "en-US"
        speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: lang))
        isAvailable = speechRecognizer?.isAvailable ?? false
    }
    
    func requestPermission() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                DispatchQueue.main.async {
                    self.isAvailable = status == .authorized
                    continuation.resume(returning: status == .authorized)
                }
            }
        }
    }
    
    func startListening() throws {
        // Cancel any existing task
        stopListening()
        
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            throw SpeechError.notAvailable
        }
        
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        
        recognitionRequest = request
        
        // Configure audio session for recording
        let audioSession = AVAudioSession.sharedInstance()
        try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        
        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }
        
        audioEngine.prepare()
        try audioEngine.start()
        
        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            
            if let result = result {
                DispatchQueue.main.async {
                    self.transcript = result.bestTranscription.formattedString
                    self.resetSilenceTimer()
                }
                
                if result.isFinal {
                    self.finalize()
                }
            }
            
            if let error = error {
                // Don't treat cancellation as an error
                let nsError = error as NSError
                if nsError.domain == "kAFAssistantErrorDomain" && nsError.code == 216 {
                    // User cancelled or silence timeout — normal
                } else {
                    print("Speech recognition error: \(error)")
                }
                self.finalize()
            }
        }
        
        DispatchQueue.main.async {
            self.isListening = true
            self.transcript = ""
        }
        
        resetSilenceTimer()
    }
    
    func stopListening() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        
        audioEngine.inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        
        DispatchQueue.main.async {
            self.isListening = false
        }
    }
    
    private func finalize() {
        let finalText = transcript
        stopListening()
        if !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            onTranscriptFinalized?(finalText)
        }
    }
    
    private func resetSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceTimeout, repeats: false) { [weak self] _ in
            self?.finalize()
        }
    }
}

enum SpeechError: LocalizedError {
    case notAvailable
    case permissionDenied
    
    var errorDescription: String? {
        switch self {
        case .notAvailable: return "Speech recognition not available"
        case .permissionDenied: return "Speech recognition permission denied"
        }
    }
}
