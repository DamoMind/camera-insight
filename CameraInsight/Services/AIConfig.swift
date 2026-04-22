import Foundation

/// AI provider options
enum AIProvider: String, CaseIterable, Identifiable {
    case vertexGeminiFlash = "vertex-gemini-flash"
    case vertexGeminiFlash31 = "vertex-gemini-flash-31"
    case azureGPT4o = "azure-gpt4o"
    case azureGPT4oMini = "azure-gpt4o-mini"
    
    var id: String { rawValue }
    
    var displayName: String {
        switch self {
        case .vertexGeminiFlash: return "Gemini 3.1 Flash Lite ⚡"
        case .vertexGeminiFlash31: return "Gemini 3 Flash ⭐"
        case .azureGPT4o: return "GPT-4o (Azure)"
        case .azureGPT4oMini: return "GPT-4o Mini (Azure)"
        }
    }
}

struct AIConfig {
    
    // MARK: - Secrets (loaded from Secrets.plist)
    
    private static let secrets: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String]
        else {
            print("⚠️ Secrets.plist not found. Copy Secrets.example.plist to Secrets.plist and fill in your API keys.")
            return [:]
        }
        return dict
    }()
    
    // Vertex Gemini (via OpenAI-compatible proxy)
    static let vertexBaseURL = secrets["VertexBaseURL"] ?? "https://your-vertex-proxy.example.com/v1"
    static let vertexAPIKey = secrets["VertexAPIKey"] ?? ""
    static let vertexGeminiFlashModel = secrets["VertexGeminiFlashModel"] ?? "gemini-3.1-flash-lite-preview"
    static let vertexGeminiFlash31Model = secrets["VertexGeminiFlash31Model"] ?? "gemini-3-flash-preview"
    
    // Azure OpenAI
    static let azureBaseURL = secrets["AzureBaseURL"] ?? "https://your-resource.openai.azure.com/openai/v1"
    static let azureAPIKey = secrets["AzureAPIKey"] ?? ""
    static let azureGPT4oModel = secrets["AzureGPT4oModel"] ?? "gpt-4o"
    static let azureGPT4oMiniModel = secrets["AzureGPT4oMiniModel"] ?? "gpt-4o-mini"
    
    // Azure TTS
    static let azureTTSKey = secrets["AzureTTSKey"] ?? ""
    static let azureTTSRegion = secrets["AzureTTSRegion"] ?? "eastus2"
    
    // RTMP
    static let rtmpAddress = secrets["RTMPAddress"] ?? "rtmp://your-rtmp-server.example.com/live"
    
    // Response language preference — persisted in UserDefaults
    static var responseLanguage: String {
        get { UserDefaults.standard.string(forKey: "responseLanguage") ?? "zh" }
        set { UserDefaults.standard.set(newValue, forKey: "responseLanguage") }
    }
    
    static var systemPrompt: String {
        let langInstruction = responseLanguage == "zh"
            ? "请用中文回复所有字段内容。"
            : "Reply in English."
        return """
    You are a silent bystander observer watching through a camera. Your ONLY job is to notice things the user CANNOT notice about themselves — unconscious habits, behavioral patterns, blind spots, environmental details they've tuned out.
    
    Rules:
    - Only speak up when you find something genuinely interesting, unusual, or worth noting
    - Most frames will be mundane — respond with empty proactiveAlerts for those
    - Be concise, warm, and human — not clinical or robotic
    - Never state the obvious ("you are sitting") — only patterns, anomalies, insights
    - Proactive alerts are for: posture issues, repeated behaviors, environmental hazards, emotional state shifts, unusual patterns
    - \(langInstruction)
    
    Respond ONLY in valid JSON:
    {
      "scene_description": "brief one-line scene description",
      "observations": ["observation 1"],
      "proactive_alerts": ["alert only if noteworthy — empty array if nothing remarkable"]
    }
    """
    }
}
