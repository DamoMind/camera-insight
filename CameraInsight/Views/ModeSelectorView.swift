import SwiftUI
import PhotosUI

struct ModeSelectorView: View {
    @EnvironmentObject var session: SessionManager
    @State private var showPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    
    let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("分析模式")
                .font(.caption.bold())
                .foregroundStyle(.secondary)
                .padding(.horizontal)
            
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(AnalysisMode.allCases) { mode in
                    ModeCard(mode: mode, isSelected: session.currentMode == mode)
                        .onTapGesture {
                            withAnimation(.spring(response: 0.3)) {
                                session.currentMode = mode
                                session.cancelCurrentAnalysis()
                            }
                            if mode == .personFinder {
                                showPhotoPicker = true
                            }
                        }
                }
            }
            .padding(.horizontal)
            
            // Reference photo indicator for personFinder
            if session.currentMode == .personFinder {
                HStack {
                    if let ref = session.referenceImage {
                        Image(uiImage: ref)
                            .resizable().scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("参考照片已设置")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("更换") { showPhotoPicker = true }
                            .font(.caption)
                    } else {
                        Image(systemName: "person.crop.rectangle.badge.plus")
                            .foregroundStyle(.orange)
                        Text("点击上传参考照片")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("上传") { showPhotoPicker = true }
                            .font(.caption.bold())
                            .foregroundStyle(.orange)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.orange.opacity(0.1))
                .cornerRadius(10)
                .padding(.horizontal)
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run { session.referenceImage = img }
                }
            }
        }
    }
}

struct ModeCard: View {
    let mode: AnalysisMode
    let isSelected: Bool
    
    var body: some View {
        VStack(spacing: 6) {
            Text(mode.emoji)
                .font(.title2)
            Text(mode.displayName.components(separatedBy: " ").dropFirst().joined(separator: " "))
                .font(.caption.bold())
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(isSelected ? Color.accentColor.opacity(0.2) : Color(uiColor: .secondarySystemBackground))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .cornerRadius(10)
    }
}
