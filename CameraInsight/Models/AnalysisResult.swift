import Foundation
import UIKit

/// Represents a single AI analysis of a captured camera frame
struct AnalysisResult: Identifiable, Codable {
    let id: UUID
    let timestamp: Date
    let sceneDescription: String
    let observations: [String]
    /// Only non-empty when something genuinely noteworthy is detected (the "tap on shoulder" moments)
    let proactiveAlerts: [String]
    /// Path to the saved thumbnail image
    let thumbnailPath: String?
    
    var isNoteworthy: Bool {
        !proactiveAlerts.isEmpty
    }
    
    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        sceneDescription: String,
        observations: [String],
        proactiveAlerts: [String] = [],
        thumbnailPath: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sceneDescription = sceneDescription
        self.observations = observations
        self.proactiveAlerts = proactiveAlerts
        self.thumbnailPath = thumbnailPath
    }
}

/// Represents an active observation session
struct ObservationSession: Identifiable, Codable {
    let id: UUID
    let startTime: Date
    var endTime: Date?
    var results: [AnalysisResult]
    
    var duration: TimeInterval {
        (endTime ?? Date()).timeIntervalSince(startTime)
    }
    
    var noteworthyCount: Int {
        results.filter { $0.isNoteworthy }.count
    }
    
    init(id: UUID = UUID(), startTime: Date = Date()) {
        self.id = id
        self.startTime = startTime
        self.results = []
    }
}
