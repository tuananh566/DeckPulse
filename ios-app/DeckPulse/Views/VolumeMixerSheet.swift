import SwiftUI

struct VolumeMixerSheet: View {
    @EnvironmentObject var client: DeckSocketClient
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 12) {
                    // Master Volume
                    SmoothMixerRow(
                        title: "Âm lượng tổng (Master)",
                        icon: client.mediaState.masterMuted ? "speaker.slash.fill" : "speaker.wave.3.fill",
                        volume: client.mediaState.masterVolume,
                        isMuted: client.mediaState.masterMuted,
                        onEditingStarted: { client.beginAudioDrag(target: "master") },
                        onDragChanged: { client.updateAudioDrag(target: "master", volume: $0) },
                        onCommitVolume: { client.commitAudioDrag(target: "master", volume: $0) },
                        onToggleMute: {
                            let next = !client.mediaState.masterMuted
                            client.mediaState.masterMuted = next
                            client.setAudio(target: "master", volume: nil, muted: next)
                        }
                    )

                    if client.mediaState.sessions.isEmpty {
                        Text("Không có ứng dụng nào đang phát âm thanh trên Windows.")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .padding(.top, 16)
                    } else {
                        ForEach(client.mediaState.sessions) { session in
                            SmoothMixerRow(
                                title: session.name,
                                icon: session.muted ? "speaker.slash" : "app.badge.fill",
                                volume: session.volume,
                                isMuted: session.muted,
                                onEditingStarted: { client.beginAudioDrag(target: session.id) },
                                onDragChanged: { client.updateAudioDrag(target: session.id, volume: $0) },
                                onCommitVolume: { client.commitAudioDrag(target: session.id, volume: $0) },
                                onToggleMute: {
                                    client.setAudio(target: session.id, volume: nil, muted: !session.muted)
                                }
                            )
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(hex: "#0F172A").ignoresSafeArea())
            .navigationTitle("Volume Mixer (Từng ứng dụng)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }
}

private struct SmoothMixerRow: View {
    let title: String
    let icon: String
    let volume: Float
    let isMuted: Bool
    let onEditingStarted: () -> Void
    let onDragChanged: (Float) -> Void
    let onCommitVolume: (Float) -> Void
    let onToggleMute: () -> Void

    @State private var isDragging = false
    @State private var draftVolume: Double = 0

    var body: some View {
        let displayedVol = isDragging
            ? min(max(0, draftVolume), 1)
            : min(max(0, Double(volume)), 1)

        HStack(spacing: 12) {
            Button(action: onToggleMute) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(isMuted ? .red : .cyan)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int(displayedVol * 100))%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(.gray)
                }

                Slider(
                    value: Binding(
                        get: { displayedVol },
                        set: { newVal in
                            let clamped = min(max(0, newVal), 1)
                            draftVolume = clamped
                            if !isDragging {
                                isDragging = true
                                onEditingStarted()
                            }
                            onDragChanged(Float(clamped))
                        }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if editing {
                            if !isDragging {
                                draftVolume = min(max(0, Double(volume)), 1)
                                isDragging = true
                                onEditingStarted()
                            }
                        } else {
                            let finalVal = Float(min(max(0, draftVolume), 1))
                            isDragging = false
                            onCommitVolume(finalVal)
                        }
                    }
                )
                .accentColor(isMuted ? .gray : .cyan)
            }
        }
        .padding(12)
        .background(Color(hex: "#1E293B"))
        .cornerRadius(10)
    }
}
