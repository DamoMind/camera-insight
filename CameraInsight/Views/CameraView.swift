import SwiftUI
import AVFoundation
import UIKit

struct CameraView: View {
    @EnvironmentObject var session: SessionManager
    @StateObject private var tts = TTSService.shared
    @State private var showAlert = false
    @State private var alertMessage = ""
    
    var body: some View {
        ZStack {
            // Camera preview background
            CameraPreviewView(session: session.cameraService)
                .ignoresSafeArea()
            
            // Overlay UI
            VStack {
                // Top status bar
                HStack {
                    if session.isAnalyzing {
                        Label("Analyzing...", systemImage: "eye.fill")
                            .font(.caption)
                            .padding(6)
                            .background(.ultraThinMaterial)
                            .cornerRadius(8)
                    }
                    Spacer()
                    // 当 selector 隐藏时，显示当前模式小标签，点击重新展开
                    if !session.showModeSelector {
                        Button {
                            withAnimation(.easeIn(duration: 0.3)) {
                                session.showModeSelector = true
                            }
                        } label: {
                            Label(session.currentMode.displayName, systemImage: "square.grid.2x2")
                                .font(.caption.bold())
                                .padding(6)
                                .background(.ultraThinMaterial)
                                .cornerRadius(8)
                        }
                        .foregroundStyle(.white)
                    }
                    if session.currentSession != nil {
                        Label("\(session.currentSession?.results.count ?? 0) frames", systemImage: "camera.fill")
                            .font(.caption)
                            .padding(6)
                            .background(.ultraThinMaterial)
                            .cornerRadius(8)
                    }
                }
                .padding()
                
                // Mode selector — auto-hides after selection (方案A：淡出)
                if session.showModeSelector {
                    ModeSelectorView()
                        .padding(.top, 8)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        .animation(.easeOut(duration: 0.4), value: session.showModeSelector)
                }
                
                Spacer()
                
                // Latest insight overlay — always show when there's a result
                if let result = session.latestResult,
                   !result.observations.isEmpty || !result.proactiveAlerts.isEmpty {
                    InsightOverlayCard(result: result)
                        .padding(.horizontal)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .animation(.spring(), value: result.id)
                }
                
                // Error message
                if let error = session.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.red.opacity(0.8))
                        .cornerRadius(8)
                        .padding(.horizontal)
                }
                
                // Voice conversation overlay
                if session.speechService.isListening || session.conversationService.isProcessing || !session.conversationService.lastReply.isEmpty {
                    VoiceConversationOverlay()
                        .environmentObject(session)
                        .padding(.horizontal)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                
                // Zoom selector (0.5x / 1x / 2x)
                if session.cameraService.currentPosition == .back {
                    HStack(spacing: 16) {
                        ForEach(["0.5x", "1x", "2x"], id: \.self) { label in
                            Button {
                                session.cameraService.setZoom(label)
                            } label: {
                                Text(label)
                                    .font(.caption.bold())
                                    .foregroundStyle(session.cameraService.currentZoomLabel == label ? .yellow : .white)
                                    .frame(width: 40, height: 40)
                                    .background(session.cameraService.currentZoomLabel == label ? Color.yellow.opacity(0.25) : Color.white.opacity(0.15))
                                    .clipShape(Circle())
                            }
                        }
                    }
                    .padding(.bottom, 12)
                }
                
                // Bottom controls
                HStack(spacing: 40) {
                    // Flip camera
                    Button {
                        session.cancelCurrentAnalysis()
                        session.cameraService.toggleCamera()
                        session.cameraService.currentZoomLabel = "1x"
                    } label: {
                        Image(systemName: "camera.rotate.fill")
                            .font(.title2)
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                    }
                    
                    // Start / Stop recording
                    Button {
                        Task {
                            if session.currentSession == nil {
                                await session.startSession()
                            } else {
                                session.stopSession()
                            }
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(session.currentSession != nil ? .red : .white)
                                .frame(width: 72, height: 72)
                            
                            if session.currentSession != nil {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(.white)
                                    .frame(width: 24, height: 24)
                            }
                        }
                    }
                    
                    // Voice chat (mic) button
                    Button {
                        Task { await startVoiceChat() }
                    } label: {
                        Image(systemName: session.speechService.isListening ? "mic.fill" : "mic")
                            .font(.title2)
                            .foregroundStyle(session.speechService.isListening ? .green : .white)
                            .frame(width: 50, height: 50)
                            .background(.ultraThinMaterial)
                            .background(session.speechService.isListening ? Color.green.opacity(0.3) : Color.clear)
                            .clipShape(Circle())
                    }
                    
                    // TTS auto-read toggle
                    Button {
                        if tts.isAutoReading {
                            tts.toggleAutoRead()
                        } else {
                            tts.toggleAutoRead()
                            speakLatestInsights() // immediately read current insights
                        }
                    } label: {
                        Image(systemName: tts.isAutoReading ? "speaker.wave.3.fill" : "speaker.fill")
                            .font(.title2)
                            .foregroundStyle(tts.isAutoReading ? .orange : .white)
                            .frame(width: 50, height: 50)
                            .background(.ultraThinMaterial)
                            .background(tts.isAutoReading ? Color.orange.opacity(0.3) : Color.clear)
                            .clipShape(Circle())
                    }
                }
                .padding(.bottom, 40)
            }
        }
        .onAppear { updateScreenBrightness() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: session.currentSession == nil) { _ in updateScreenBrightness() }
    }
    
    // Keep screen on while session is active
    func updateScreenBrightness() {
        UIApplication.shared.isIdleTimerDisabled = session.currentSession != nil
    }
    
    func startVoiceChat() async {
        if session.speechService.isListening {
            session.speechService.stopListening()
            return
        }
        
        // Request permission if needed
        let granted = await session.speechService.requestPermission()
        guard granted else {
            alertMessage = "需要语音识别权限才能对话"
            showAlert = true
            return
        }
        
        // Stop TTS if playing
        TTSService.shared.stop()
        
        // Set up callback: when user finishes speaking, send to AI
        session.speechService.onTranscriptFinalized = { [weak session] question in
            guard let session, !question.isEmpty else { return }
            Task { @MainActor in
                let recentResults = session.currentSession?.results.suffix(5).map { $0 } ?? []
                // Capture current frame for context (latest from results)
                let currentFrame: UIImage? = nil // frame is already in recent results
                
                let reply = await session.conversationService.ask(
                    question: question,
                    recentResults: recentResults,
                    currentFrame: nil,
                    mode: session.currentMode
                )
                
                // Speak the reply
                TTSService.shared.speak(reply)
            }
        }
        
        do {
            try session.speechService.startListening()
        } catch {
            alertMessage = "无法启动语音识别: \(error.localizedDescription)"
            showAlert = true
        }
    }
    
    func speakLatestInsights() {
        // Collect recent noteworthy observations (last 3)
        let recentResults = session.currentSession?.results
            .filter { $0.isNoteworthy }
            .suffix(3) ?? []
        
        if recentResults.isEmpty {
            // Read latest result even if not noteworthy
            if let latest = session.latestResult {
                let text = latest.observations.joined(separator: "。")
                tts.speak(text.isEmpty ? (AIConfig.responseLanguage == "zh" ? "暂无观察结果" : "No observations yet") : text)
            } else {
                tts.speak(AIConfig.responseLanguage == "zh" ? "暂无观察结果" : "No observations yet")
            }
            return
        }
        
        let lines = recentResults.flatMap { $0.proactiveAlerts + $0.observations }
        let text = lines.joined(separator: "。")
        tts.speak(text)
    }
}

/// Voice conversation floating overlay
struct VoiceConversationOverlay: View {
    @EnvironmentObject var session: SessionManager
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Listening indicator
            if session.speechService.isListening {
                HStack(spacing: 8) {
                    Circle()
                        .fill(.green)
                        .frame(width: 8, height: 8)
                        .opacity(session.speechService.isListening ? 1 : 0)
                    Text(session.speechService.transcript.isEmpty
                         ? (AIConfig.responseLanguage == "zh" ? "正在听..." : "Listening...")
                         : session.speechService.transcript)
                        .font(.caption)
                        .foregroundStyle(.white)
                        .lineLimit(2)
                }
            }
            
            // Processing indicator
            if session.conversationService.isProcessing {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.7)
                        .tint(.cyan)
                    Text(AIConfig.responseLanguage == "zh" ? "思考中..." : "Thinking...")
                        .font(.caption)
                        .foregroundStyle(.cyan)
                }
            }
            
            // AI reply
            if !session.conversationService.lastReply.isEmpty && !session.speechService.isListening {
                Text(session.conversationService.lastReply)
                    .font(.caption)
                    .foregroundStyle(.white)
                    .lineLimit(4)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.7))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(session.speechService.isListening ? Color.green.opacity(0.5) : Color.cyan.opacity(0.3), lineWidth: 1)
        )
    }
}

/// Camera preview using UIViewRepresentable
struct CameraPreviewView: UIViewRepresentable {
    let session: CameraService
    
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .black
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            if let previewLayer = session.previewLayer {
                previewLayer.frame = uiView.bounds
                if previewLayer.superlayer == nil {
                    uiView.layer.addSublayer(previewLayer)
                }
            }
        }
    }
}

/// Subtle overlay card for proactive alerts
struct InsightOverlayCard: View {
    let result: AnalysisResult
    
    var displayLines: [String] {
        // Alerts first, then observations, max 4 lines
        (result.proactiveAlerts + result.observations).prefix(4).map { $0 }
    }
    
    var accentColor: Color {
        result.isNoteworthy ? .orange : .cyan
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !result.sceneDescription.isEmpty {
                Text(result.sceneDescription)
                    .font(.caption.bold())
                    .foregroundStyle(accentColor)
            }
            ForEach(displayLines, id: \.self) { line in
                Text("• \(line)")
                    .font(.caption)
                    .foregroundStyle(.white)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.black.opacity(0.65))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accentColor.opacity(0.5), lineWidth: 1)
        )
    }
}
