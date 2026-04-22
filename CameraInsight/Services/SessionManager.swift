import Foundation
import UIKit
import UserNotifications

/// Orchestrates camera capture, AI analysis, and session management
@MainActor
class SessionManager: ObservableObject {
    
    @Published var currentSession: ObservationSession?
    @Published var allSessions: [ObservationSession] = []
    @Published var latestResult: AnalysisResult?
    @Published var isAnalyzing = false
    @Published var lastError: String?
    
    let cameraService = CameraService()
    let aiService = AIVisionService(provider: .azureGPT4oMini)
    let speechService = SpeechRecognitionService()
    lazy var conversationService = ConversationService(aiService: aiService)
    private var analysisTask: Task<Void, Never>?
    
    @Published var showModeSelector: Bool = true

    private var framesSinceSessionStart: Int = 0
    private var lastInsightTime: Date = .distantPast

    @Published var currentMode: AnalysisMode = .bystander {
        didSet {
            UserDefaults.standard.set(currentMode.rawValue, forKey: "analysis_mode")
            // 切模式时重置帧计数和冷却
            framesSinceSessionStart = 0
            lastInsightTime = .distantPast
            // 更新抓帧频率
            cameraService.captureInterval = currentMode.captureInterval
            // 方案A：选中后0.3s淡出隐藏（动画在View层处理）
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.showModeSelector = false
            }
        }
    }
    @Published var referenceImage: UIImage? = nil  // for personFinder mode
    
    // Settings
    @Published var selectedProvider: AIProvider = .azureGPT4oMini {
        didSet {
            aiService.provider = selectedProvider
            UserDefaults.standard.set(selectedProvider.rawValue, forKey: "ai_provider")
        }
    }
    @Published var captureInterval: TimeInterval = 5.0 {
        didSet {
            cameraService.captureInterval = captureInterval
            UserDefaults.standard.set(captureInterval, forKey: "capture_interval")
        }
    }
    @Published var alertsEnabled: Bool = true {
        didSet { UserDefaults.standard.set(alertsEnabled, forKey: "alerts_enabled") }
    }
    
    private let thumbnailDir: URL
    
    init() {
        // Load settings
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        thumbnailDir = docs.appendingPathComponent("thumbnails")
        try? FileManager.default.createDirectory(at: thumbnailDir, withIntermediateDirectories: true)
        
        captureInterval = UserDefaults.standard.double(forKey: "capture_interval").nonZero ?? 5.0
        alertsEnabled = UserDefaults.standard.bool(forKey: "alerts_enabled")
        if let saved = UserDefaults.standard.string(forKey: "ai_provider"),
           let p = AIProvider(rawValue: saved) {
            selectedProvider = p
            aiService.provider = p
        }
        if let saved = UserDefaults.standard.string(forKey: "analysis_mode"),
           let m = AnalysisMode(rawValue: saved) {
            currentMode = m
        }
        
        loadSessions()
        setupCameraCallback()
        requestNotificationPermission()
    }
    
    private func setupCameraCallback() {
        cameraService.onFrameCaptured = { [weak self] image in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Cancel any in-flight analysis (runs on MainActor, safe)
                self.analysisTask?.cancel()
                self.analysisTask = Task { await self.processFrame(image) }
            }
        }
    }
    
    func startSession() async {
        let hasPermission = await cameraService.checkPermission()
        guard hasPermission else {
            lastError = "Camera permission denied. Please enable in Settings."
            return
        }
        
        var session = ObservationSession()
        currentSession = session
        framesSinceSessionStart = 0
        lastInsightTime = .distantPast
        // 用当前模式的专属频率
        cameraService.captureInterval = currentMode.captureInterval
        cameraService.startCapture()
    }
    
    func cancelCurrentAnalysis() {
        analysisTask?.cancel()
        analysisTask = nil
        isAnalyzing = false
        latestResult = nil  // clear stale result immediately
    }
    
    func stopSession() {
        cameraService.stopCapture()
        if var session = currentSession {
            session.endTime = Date()
            allSessions.insert(session, at: 0)
            saveSessions()
            currentSession = nil
        }
    }
    
    private func processFrame(_ image: UIImage) async {
        guard !Task.isCancelled else { return }
        framesSinceSessionStart += 1

        // 还没积累足够帧，不输出 insight（仍然分析，只是静默）
        let readyToInsight = framesSinceSessionStart >= currentMode.minFramesBeforeInsight
        // 冷却期内不输出 insight
        let cooledDown = Date().timeIntervalSince(lastInsightTime) >= currentMode.insightCooldown

        isAnalyzing = true
        defer { isAnalyzing = false }
        
        do {
            var result = try await aiService.analyzeFrame(image, mode: currentMode, referenceImage: referenceImage)
            guard !Task.isCancelled else { return }
            
            // Save thumbnail
            let thumbName = "\(result.id.uuidString).jpg"
            let thumbURL = thumbnailDir.appendingPathComponent(thumbName)
            if let thumbData = image.jpegData(compressionQuality: 0.3) {
                try? thumbData.write(to: thumbURL)
            }
            
            // Reconstruct with thumbnail path
            result = AnalysisResult(
                id: result.id,
                timestamp: result.timestamp,
                sceneDescription: result.sceneDescription,
                observations: result.observations,
                proactiveAlerts: result.proactiveAlerts,
                thumbnailPath: thumbURL.path
            )
            
            currentSession?.results.append(result)

            // ��有积累足够帧 + 冷却结束后才输出 insight
            if readyToInsight && cooledDown && result.isNoteworthy {
                lastInsightTime = Date()
                latestResult = result

                // Auto TTS
                let ttsText = (result.proactiveAlerts + result.observations)
                    .filter { !$0.isEmpty }
                    .joined(separator: "。")
                TTSService.shared.onNewResult(ttsText)

                // Proactive alert
                if alertsEnabled {
                    sendNotification(alert: result.proactiveAlerts.first ?? "Something noteworthy detected")
                }
            } else if readyToInsight && cooledDown && !result.isNoteworthy {
                // 非重要结果也更新显示，但不触发 TTS/通知
                latestResult = result
            }
            
            lastError = nil
        } catch let error as NSError where error.code == 429 {
            // Quietly back off on rate limit
            cameraService.captureInterval = min(captureInterval * 2, 60)
        } catch {
            lastError = error.localizedDescription
        }
    }
    
    private func sendNotification(alert: String) {
        let content = UNMutableNotificationContent()
        content.title = "👁 Camera Insight"
        content.body = alert
        content.sound = .default
        
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
    
    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    
    // MARK: - Persistence
    
    private func saveSessions() {
        guard let data = try? JSONEncoder().encode(allSessions) else { return }
        UserDefaults.standard.set(data, forKey: "sessions")
    }
    
    private func loadSessions() {
        guard let data = UserDefaults.standard.data(forKey: "sessions"),
              let sessions = try? JSONDecoder().decode([ObservationSession].self, from: data)
        else { return }
        allSessions = sessions
    }
    
    func clearAllSessions() {
        allSessions = []
        currentSession = nil
        saveSessions()
        // Clear thumbnails
        try? FileManager.default.removeItem(at: thumbnailDir)
        try? FileManager.default.createDirectory(at: thumbnailDir, withIntermediateDirectories: true)
    }
}

private extension Double {
    var nonZero: Double? { self == 0 ? nil : self }
}
