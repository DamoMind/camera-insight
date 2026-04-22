import Foundation
import UIKit

/// Handles AI vision analysis via multiple providers (Vertex Gemini / Azure GPT-4o)
class AIVisionService {
    
    var provider: AIProvider
    
    init(provider: AIProvider = .vertexGeminiFlash) {
        self.provider = provider
    }
    
    func analyzeFrame(_ image: UIImage, mode: AnalysisMode = .bystander, referenceImage: UIImage? = nil) async throws -> AnalysisResult {
        let (baseURL, apiKey, model): (String, String, String) = {
            switch provider {
            case .vertexGeminiFlash:    return (AIConfig.vertexBaseURL, AIConfig.vertexAPIKey, AIConfig.vertexGeminiFlashModel)
            case .vertexGeminiFlash31:  return (AIConfig.vertexBaseURL, AIConfig.vertexAPIKey, AIConfig.vertexGeminiFlash31Model)
            case .azureGPT4o:           return (AIConfig.azureBaseURL, AIConfig.azureAPIKey, AIConfig.azureGPT4oModel)
            case .azureGPT4oMini:       return (AIConfig.azureBaseURL, AIConfig.azureAPIKey, AIConfig.azureGPT4oMiniModel)
            }
        }()
        return try await analyzeWithOpenAICompatible(
            image: image, baseURL: baseURL, apiKey: apiKey, model: model,
            mode: mode, referenceImage: referenceImage
        )
    }
    
    /// Unified OpenAI-compatible chat completions call (works for both Vertex proxy and Azure)
    private func analyzeWithOpenAICompatible(
        image: UIImage,
        baseURL: String,
        apiKey: String,
        model: String,
        mode: AnalysisMode = .bystander,
        referenceImage: UIImage? = nil
    ) async throws -> AnalysisResult {
        guard let imageData = image.jpegData(compressionQuality: 0.6) else {
            throw AIError.imageEncodingFailed
        }
        let base64 = imageData.base64EncodedString()
        let lang = AIConfig.responseLanguage
        
        // Build user content parts
        var userContent: [[String: Any]] = []
        
        // Reference image for person finder mode
        if mode == .personFinder, let refImg = referenceImage,
           let refData = refImg.jpegData(compressionQuality: 0.6) {
            let refB64 = refData.base64EncodedString()
            userContent.append(["type": "text", "text": lang == "zh" ? "这是参考照片（目标人物）：" : "This is the reference photo (target person):"])
            userContent.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(refB64)"]])
            userContent.append(["type": "text", "text": lang == "zh" ? "这是当前摄像头画面，请找出画面中是否有与参考照片相似的人：" : "This is the current camera frame. Find if the target person is visible:"])
        }
        
        userContent.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(base64)"]])
        userContent.append(["type": "text", "text": mode.userPrompt(language: lang)])
        
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": mode.systemPrompt(language: lang, referenceImageBase64: nil)],
                ["role": "user", "content": userContent]
            ],
            "response_format": ["type": "json_object"],
            "temperature": 0.4,
            "max_tokens": 512
        ]
        
        var request = URLRequest(url: URL(string: "\(baseURL)/chat/completions")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        // Azure also needs api-key header
        if baseURL.contains("azure") {
            request.setValue(apiKey, forHTTPHeaderField: "api-key")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.timeoutInterval = 20
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let http = response as? HTTPURLResponse else { throw AIError.invalidResponse }
        if http.statusCode == 429 { throw AIError.rateLimited }
        guard http.statusCode == 200 else { throw AIError.apiError(statusCode: http.statusCode) }
        
        return try parseOpenAIResponse(data: data)
    }
    
    private func parseOpenAIResponse(data: Data) throws -> AnalysisResult {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String,
              let innerData = content.data(using: .utf8),
              let inner = try JSONSerialization.jsonObject(with: innerData) as? [String: Any]
        else { throw AIError.parseError }
        
        return AnalysisResult(
            sceneDescription: inner["scene_description"] as? String ?? "",
            observations: inner["observations"] as? [String] ?? [],
            proactiveAlerts: inner["proactive_alerts"] as? [String] ?? []
        )
    }
}

enum AIError: LocalizedError {
    case imageEncodingFailed
    case invalidResponse
    case rateLimited
    case apiError(statusCode: Int)
    case parseError
    
    var errorDescription: String? {
        switch self {
        case .imageEncodingFailed: return "Failed to encode camera frame"
        case .invalidResponse: return "Invalid API response"
        case .rateLimited: return "Rate limited — slowing down"
        case .apiError(let code): return "API error \(code)"
        case .parseError: return "Failed to parse AI response"
        }
    }
}
