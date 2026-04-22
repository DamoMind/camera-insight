import SwiftUI

struct TimelineView: View {
    @EnvironmentObject var session: SessionManager
    
    var allResults: [AnalysisResult] {
        let sessionResults = session.currentSession?.results ?? []
        let historicalResults = session.allSessions.flatMap { $0.results }
        return (sessionResults + historicalResults).sorted { $0.timestamp > $1.timestamp }
    }
    
    var body: some View {
        NavigationView {
            Group {
                if allResults.isEmpty {
                    ContentUnavailableView(
                        "No Observations Yet",
                        systemImage: "eye.slash",
                        description: Text("Start a session to let Camera Insight observe and learn from what you do.")
                    )
                } else {
                    List {
                        ForEach(allResults) { result in
                            TimelineEntryRow(result: result)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Timeline")
            .toolbar {
                if !allResults.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear", role: .destructive) {
                            session.clearAllSessions()
                        }
                    }
                }
            }
        }
    }
}

struct TimelineEntryRow: View {
    let result: AnalysisResult
    
    var thumbnail: UIImage? {
        guard let path = result.thumbnailPath else { return nil }
        return UIImage(contentsOfFile: path)
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Thumbnail
            Group {
                if let thumb = thumbnail {
                    Image(uiImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle()
                        .fill(.gray.opacity(0.3))
                        .overlay(Image(systemName: "camera").foregroundStyle(.gray))
                }
            }
            .frame(width: 60, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(result.timestamp, style: .time)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    
                    if result.isNoteworthy {
                        Label("Alert", systemImage: "bell.fill")
                            .font(.caption2.bold())
                            .foregroundStyle(.orange)
                    }
                }
                
                Text(result.sceneDescription)
                    .font(.subheadline)
                    .lineLimit(2)
                
                // Show proactive alerts prominently
                ForEach(result.proactiveAlerts, id: \.self) { alert in
                    Text("⚡️ \(alert)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
                
                // Show regular observations more subtly
                if !result.observations.isEmpty {
                    Text(result.observations.prefix(2).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }
}
