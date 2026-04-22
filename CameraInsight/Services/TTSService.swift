import AVFoundation

enum TTSEngine: String, CaseIterable, Identifiable {
    case system = "iOS 原生"
    case azure = "Azure Neural"
    var id: String { rawValue }
}

/// Text-to-speech service — supports iOS native AVSpeech and Azure Neural TTS
class TTSService: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = TTSService()
    
    @Published var isSpeaking = false
    @Published var isAutoReading = false  // continuous auto-read mode
    @Published var engine: TTSEngine = .system
    @Published var speedMultiplier: Float = 1.0  // 1.0 / 1.5 / 2.0
    
    private let synthesizer = AVSpeechSynthesizer()
    private var audioPlayer: AVAudioPlayer?
    private var azureTask: Task<Void, Never>?
    private var speakQueue: [String] = []
    private var isProcessingQueue = false
    
    // Azure Speech config (from Secrets.plist via AIConfig)
    private var azureKey: String { AIConfig.azureTTSKey }
    private var azureRegion: String { AIConfig.azureTTSRegion }
    private var azureVoiceZh = "zh-CN-XiaoxiaoNeural"
    private var azureVoiceEn = "en-US-JennyNeural"
    
    override init() {
        super.init()
        synthesizer.delegate = self
        // 监听音频中断（来电、Siri等），中断结束后自动恢复
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        if type == .ended {
            // 中断结束，如果是 auto-read 模式且有待播内容，继续播放
            let optionsValue = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            if options.contains(.shouldResume) && isAutoReading && !isProcessingQueue {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.isSpeaking = false
                    self.processQueue()
                }
            }
        } else if type == .began {
            // 中断开始，停掉当前播放（但保留队列）
            _stopAudio()
        }
    }
    
    func speak(_ text: String) {
        _stopAudio()  // stop current audio only, don't reset queue state
        isSpeaking = true
        
        switch engine {
        case .system:
            speakWithSystem(text)
        case .azure:
            azureTask = Task { await speakWithAzure(text) }
        }
    }
    
    func toggleAutoRead() {
        isAutoReading.toggle()
        if !isAutoReading { stop() }
    }
    
    /// Called when a new result arrives.
    /// 策略：队列最多保留 1 条 pending insight（最新的）。
    /// 当前正在播报的不打断，但 pending 槽里只保留最新一条，丢弃旧的。
    /// 这样用户听完当前播报后，立刻播最新 insight，不会越积越旧。
    func onNewResult(_ text: String) {
        guard isAutoReading, !text.isEmpty else { return }
        // 替换队列中所有 pending（保留最新，丢弃积压）
        speakQueue.removeAll()
        speakQueue.append(text)
        if !isProcessingQueue {
            processQueue()
        }
    }
    
    private func processQueue() {
        guard isAutoReading, !speakQueue.isEmpty else {
            isProcessingQueue = false  // queue empty, safe to reset
            return
        }
        isProcessingQueue = true  // set before speak to block re-entry
        let text = speakQueue.removeFirst()
        speak(text)
    }
    
    func stop() {
        speakQueue.removeAll()
        isProcessingQueue = false  // only called from user-initiated stop
        _stopAudio()
    }
    
    private func _stopAudio() {
        azureTask?.cancel()
        azureTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }
    
    // MARK: - iOS Native
    private func speakWithSystem(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        let langCode = AIConfig.responseLanguage == "zh" ? "zh-CN" : "en-US"
        utterance.voice = AVSpeechSynthesisVoice(language: langCode)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85 * speedMultiplier
        utterance.pitchMultiplier = 1.05
        utterance.volume = 1.0
        
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        synthesizer.speak(utterance)
    }
    
    // MARK: - Azure Neural TTS
    private func speakWithAzure(_ text: String) async {
        let lang = AIConfig.responseLanguage
        let voice = lang == "zh" ? azureVoiceZh : azureVoiceEn
        
        let ssml = """
        <speak version='1.0' xml:lang='\(lang == "zh" ? "zh-CN" : "en-US")'>
          <voice name='\(voice)'>\(text.escapingXML())</voice>
        </speak>
        """
        
        guard let url = URL(string: "https://\(azureRegion).tts.speech.microsoft.com/cognitiveservices/v1") else {
            await MainActor.run { isSpeaking = false }
            return
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/ssml+xml", forHTTPHeaderField: "Content-Type")
        request.setValue("audio-16khz-128kbitrate-mono-mp3", forHTTPHeaderField: "X-Microsoft-OutputFormat")
        request.setValue(azureKey, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
        request.httpBody = ssml.data(using: .utf8)
        request.timeoutInterval = 15
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard !Task.isCancelled else { return }
            
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
                try? AVAudioSession.sharedInstance().setActive(true)
                
                await MainActor.run {
                    do {
                        self.audioPlayer = try AVAudioPlayer(data: data, fileTypeHint: "mp3")
                        self.audioPlayer?.delegate = self as? AVAudioPlayerDelegate
                        self.audioPlayer?.play()
                    } catch {
                        // Fallback to system TTS
                        self.speakWithSystem(text)
                    }
                }
                
                // Wait for playback to finish
                let duration = await MainActor.run { self.audioPlayer?.duration ?? 0 }
                try? await Task.sleep(nanoseconds: UInt64((duration + 0.5) * 1_000_000_000))
                await MainActor.run { self.isSpeaking = false }
            } else {
                // Azure failed, fallback to system
                await MainActor.run { self.speakWithSystem(text) }
            }
        } catch {
            await MainActor.run {
                if !Task.isCancelled {
                    self.speakWithSystem(text)
                } else {
                    self.isSpeaking = false
                }
            }
        }
    }
    
    // MARK: - AVSpeechSynthesizerDelegate
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.isSpeaking = false
            self.processQueue() // read next in queue
        }
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async {
            self.isSpeaking = false
            // Don't process queue on cancel (user stopped)
        }
    }
}

private extension String {
    func escapingXML() -> String {
        self
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "'", with: "&apos;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
