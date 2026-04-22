import Foundation
import UIKit

/// Manages voice conversation with AI, using recent analysis context
class ConversationService: ObservableObject {
    
    @Published var isProcessing = false
    @Published var lastReply = ""
    @Published var conversationHistory: [(role: String, text: String)] = []
    
    private let maxHistoryTurns = 5
    private let aiService: AIVisionService
    
    init(aiService: AIVisionService) {
        self.aiService = aiService
    }
    
    /// Send user's spoken question to AI with recent analysis context
    func ask(
        question: String,
        recentResults: [AnalysisResult],
        currentFrame: UIImage?,
        mode: AnalysisMode
    ) async -> String {
        await MainActor.run { isProcessing = true }
        defer { Task { @MainActor in isProcessing = false } }
        
        // Build context from recent analysis results
        let analysisContext = recentResults.suffix(3).map { result in
            "[\(result.timestamp.formatted(.dateTime.hour().minute().second()))] " +
            "场景: \(result.sceneDescription) | " +
            "观察: \(result.observations.joined(separator: "; ")) | " +
            "提醒: \(result.proactiveAlerts.joined(separator: "; "))"
        }.joined(separator: "\n")
        
        let conversationContext = conversationHistory.suffix(maxHistoryTurns * 2).map {
            "\($0.role == "user" ? "用户" : "AI"): \($0.text)"
        }.joined(separator: "\n")
        
        let lang = AIConfig.responseLanguage
        let langInstruction = lang == "zh" ? "请用中文自然口语回答，简洁直接。" : "Reply in natural spoken English, be concise."
        
        let systemPrompt = """
        You are Camera Insight's voice assistant. The user is having a real-time conversation with you while you observe their environment through the camera.
        
        Recent observations from the camera:
        \(analysisContext.isEmpty ? "(no recent observations)" : analysisContext)
        
        \(conversationContext.isEmpty ? "" : "Previous conversation:\n\(conversationContext)\n")
        
        Rules:
        - Answer based on what you've observed AND the current camera frame if provided
        - Be conversational, warm, and brief (1-3 sentences max for voice)
        - If asked about something you can see in the frame, describe it
        - If asked about something you haven't observed, say so honestly
        - \(langInstruction)
        
        IMPORTANT: Respond with PLAIN TEXT only (no JSON, no markdown). This will be spoken aloud via TTS.
        """
        
        // Build the API request manually for conversation (not the standard JSON analysis)
        let (baseURL, apiKey, model) = providerConfig()
        
        var userContent: [[String: Any]] = []
        
        // Add current camera frame if available
        if let frame = currentFrame,
           let imageData = frame.jpegData(compressionQuality: 0.5) {
            let base64 = imageData.base64EncodedString()
            userContent.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(base64)"]])
        }
        
        userContent.append(["type": "text", "text": question])
        
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ],
            "temperature": 0.7,
            "max_tokens": 256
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
            request.timeoutInterval = 15
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = json["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let reply = message["content"] as? String
            else {
                let fallback = lang == "zh" ? "抱歉，我没有听清楚，请再说一次。" : "Sorry, I didn't catch that. Could you repeat?"
                return fallback
            }
            
            let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            
            // Update conversation history
            await MainActor.run {
                conversationHistory.append((role: "user", text: question))
                conversationHistory.append((role: "assistant", text: trimmed))
                lastReply = trimmed
                
                // Keep history bounded
                if conversationHistory.count > maxHistoryTurns * 2 {
                    conversationHistory.removeFirst(2)
                }
            }
            
            return trimmed
            
        } catch {
            let fallback = lang == "zh" ? "网络连接出了问题，请稍后再试。" : "Network issue, please try again."
            return fallback
        }
    }
    
    func clearHistory() {
        conversationHistory.removeAll()
        lastReply = ""
    }
    
    private func providerConfig() -> (String, String, String) {
        switch aiService.provider {
        case .vertexGeminiFlash:    return (AIConfig.vertexBaseURL, AIConfig.vertexAPIKey, AIConfig.vertexGeminiFlashModel)
        case .vertexGeminiFlash31:  return (AIConfig.vertexBaseURL, AIConfig.vertexAPIKey, AIConfig.vertexGeminiFlash31Model)
        case .azureGPT4o:           return (AIConfig.azureBaseURL, AIConfig.azureAPIKey, AIConfig.azureGPT4oModel)
        case .azureGPT4oMini:       return (AIConfig.azureBaseURL, AIConfig.azureAPIKey, AIConfig.azureGPT4oMiniModel)
        }
    }
}
