import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var session: SessionManager
    @State private var showClearConfirm = false
    @State private var selectedLanguage: String = AIConfig.responseLanguage
    @State private var connectionStatus: ConnectionStatus = .idle
    @State private var ttsEngine: TTSEngine = TTSService.shared.engine
    @State private var ttsSpeed: Float = TTSService.shared.speedMultiplier
    
    enum ConnectionStatus {
        case idle, testing, success, failure(String)
        
        var label: String {
            switch self {
            case .idle: return "测试连接"
            case .testing: return "测试中..."
            case .success: return "✅ 连接正常"
            case .failure(let msg): return "❌ \(msg)"
            }
        }
        
        var color: Color {
            switch self {
            case .idle: return .accentColor
            case .testing: return .secondary
            case .success: return .green
            case .failure: return .red
            }
        }
    }
    
    let intervalOptions: [(label: String, value: TimeInterval)] = [
        ("3秒", 3),
        ("5秒", 5),
        ("10秒", 10),
        ("30秒", 30),
        ("1分钟", 60)
    ]
    
    let languageOptions: [(label: String, value: String)] = [
        ("中文", "zh"),
        ("English", "en")
    ]
    
    var body: some View {
        NavigationView {
            Form {
                // AI Model
                Section {
                    Picker("AI 模型", selection: $session.selectedProvider) {
                        ForEach(AIProvider.allCases) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    .pickerStyle(.menu)
                    
                    // Connection Test Button
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            if case .testing = connectionStatus {
                                ProgressView().scaleEffect(0.8)
                            }
                            Text(connectionStatus.label)
                                .foregroundColor(connectionStatus.color)
                        }
                    }
                    .disabled({ if case .testing = connectionStatus { return true }; return false }())
                    
                } header: {
                    Text("AI 模型")
                } footer: {
                    Text("Vertex Gemini 3.1 Flash Lite — 速度快，支持图像分析。Azure GPT-4o — OpenAI 模型备选。")
                }
                
                // TTS Engine
                Section {
                    Picker("朗读引擎", selection: $ttsEngine) {
                        ForEach(TTSEngine.allCases) { e in
                            Text(e.rawValue).tag(e)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: ttsEngine) { newVal in
                        TTSService.shared.engine = newVal
                    }
                    Picker("朗读速度", selection: $ttsSpeed) {
                        Text("1x").tag(Float(1.0))
                        Text("1.5x").tag(Float(1.5))
                        Text("2x").tag(Float(2.0))
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: ttsSpeed) { newVal in
                        TTSService.shared.speedMultiplier = newVal
                    }
                } header: {
                    Text("语音朗读")
                } footer: {
                    Text("Azure Neural 音质更自然（小晓/Jenny），iOS 原生无需网络。")
                }
                
                // Language
                Section {
                    Picker("回复语言", selection: $selectedLanguage) {
                        ForEach(languageOptions, id: \.value) { opt in
                            Text(opt.label).tag(opt.value)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedLanguage) { newVal in
                        AIConfig.responseLanguage = newVal
                    }
                } header: {
                    Text("显示语言")
                } footer: {
                    Text("AI 的观察和提醒将用所选语言呈现。")
                }
                
                // Capture interval
                Section("观察频率") {
                    Picker("每隔", selection: $session.captureInterval) {
                        ForEach(intervalOptions, id: \.value) { option in
                            Text(option.label).tag(option.value)
                        }
                    }
                    .pickerStyle(.menu)
                    
                    Text("频率越高 = 洞察越多，但 API 消耗和电量也更多。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                // Notifications
                Section("提醒") {
                    Toggle("主动提醒", isOn: $session.alertsEnabled)
                    
                    if session.alertsEnabled {
                        Text("只有发现真正有趣的事情时才会通知你。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                // Stats
                Section("会话统计") {
                    LabeledContent("总会话数", value: "\(session.allSessions.count)")
                    LabeledContent("总观察数", value: "\(session.allSessions.flatMap { $0.results }.count)")
                    LabeledContent("总提醒数", value: "\(session.allSessions.flatMap { $0.results }.filter { $0.isNoteworthy }.count)")
                }
                
                // Data management
                Section("数据") {
                    Button("清除所有会话", role: .destructive) {
                        showClearConfirm = true
                    }
                }
                
                // RTMP 推流配置
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("推流地址（复制到 Action 5 Pro）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack {
                            Text("\(AIConfig.rtmpAddress)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = "\(AIConfig.rtmpAddress)"
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption)
                            }
                        }
                        .padding(10)
                        .background(Color(uiColor: .secondarySystemBackground))
                        .cornerRadius(8)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("🎥 Action 5 Pro 推流")
                } footer: {
                    Text("在 DJI Mimo → 直播设置 → 自定义推流中填入以上地址，服务器将自动分析画面并通过 AirPods 播报。")
                }

                // About
                Section("关于") {
                    LabeledContent("版本", value: "1.0.0")
                    Text("Camera Insight — 一个旁观者 AI，注意你自己注意不到的事。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("设置")
            .confirmationDialog("清除所有会话？", isPresented: $showClearConfirm) {
                Button("全部清除", role: .destructive) {
                    session.clearAllSessions()
                }
            } message: {
                Text("这将永久删除所有观察会话和缩略图。")
            }
        }
    }
    
    func testConnection() async {
        connectionStatus = .testing
        
        let baseURL: String
        let apiKey: String
        let model: String
        
        switch session.selectedProvider {
        case .vertexGeminiFlash:
            baseURL = AIConfig.vertexBaseURL
            apiKey = AIConfig.vertexAPIKey
            model = AIConfig.vertexGeminiFlashModel
        case .vertexGeminiFlash31:
            baseURL = AIConfig.vertexBaseURL
            apiKey = AIConfig.vertexAPIKey
            model = AIConfig.vertexGeminiFlash31Model
        case .azureGPT4o:
            baseURL = AIConfig.azureBaseURL
            apiKey = AIConfig.azureAPIKey
            model = AIConfig.azureGPT4oModel
        case .azureGPT4oMini:
            baseURL = AIConfig.azureBaseURL
            apiKey = AIConfig.azureAPIKey
            model = AIConfig.azureGPT4oMiniModel
        }
        
        let body: [String: Any] = [
            "model": model,
            "messages": [["role": "user", "content": "hi"]],
            "max_tokens": 5
        ]
        
        do {
            var request = URLRequest(url: URL(string: "\(baseURL)/chat/completions")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            if baseURL.contains("azure") {
                request.setValue(apiKey, forHTTPHeaderField: "api-key")
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.timeoutInterval = 10
            
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 200 {
                connectionStatus = .success
            } else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                connectionStatus = .failure("HTTP \(code)")
            }
        } catch {
            connectionStatus = .failure(error.localizedDescription)
        }
        
        // Reset after 3 seconds
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        if case .success = connectionStatus { connectionStatus = .idle }
        if case .failure = connectionStatus { connectionStatus = .idle }
    }
}
