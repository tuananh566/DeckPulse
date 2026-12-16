import SwiftUI

struct VolumeMixerSheet: View {
    @EnvironmentObject var client: DeckSocketClient
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 12) {
                    // Master Volume
                    mixerRow(
                        title: "Âm lượng tổng (Master)",
                        icon: client.mediaState.masterMuted ? "speaker.slash.fill" : "speaker.wave.3.fill",
                        volume: Binding(
                            get: { Double(client.mediaState.masterVolume) },
                            set: { val in
                                client.mediaState.masterVolume = Float(val)
                                client.setAudio(target: "master", volume: Float(val), muted: nil)
                            }
                        ),
                        isMuted: client.mediaState.masterMuted,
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
                            mixerRow(
                                title: session.name,
                                icon: session.muted ? "speaker.slash" : "app.badge.fill",
                                volume: Binding(
                                    get: { Double(session.volume) },
                                    set: { val in
                                        client.setAudio(target: session.id, volume: Float(val), muted: nil)
                                    }
                                ),
                                isMuted: session.muted,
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

    private func mixerRow(
        title: String,
        icon: String,
        volume: Binding<Double>,
        isMuted: Bool,
        onToggleMute: @escaping () -> Void
    ) -> some View {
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
                    Text("\(Int(volume.wrappedValue * 100))%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(.gray)
                }

                Slider(value: volume, in: 0...1)
                    .accentColor(isMuted ? .gray : .cyan)
            }
        }
        .padding(12)
        .background(Color(hex: "#1E293B"))
        .cornerRadius(10)
    }
}
