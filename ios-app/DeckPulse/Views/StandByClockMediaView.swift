import SwiftUI
import UIKit

struct StandByClockMediaView: View {
    @EnvironmentObject var client: DeckSocketClient
    @ObservedObject var powerSaver: PowerSaverManager
    let onOpenMixer: () -> Void

    private static let hourMinuteFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let secondFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "ss"
        return f
    }()

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "EEEE, dd/MM/yyyy"
        return f
    }()

    var body: some View {
        ZStack {
            WallpaperBackgroundView(
                image: client.effectiveStandByWallpaper,
                fallbackColor: Color(hex: "#060911"),
                scaleMode: client.effectiveStandByScaleMode,
                dimOpacity: client.wallpaperConfig.dimOpacity,
                blurRadius: client.wallpaperConfig.blurRadius
            )

            HStack(spacing: 14) {
                leftClockColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                rightColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Left Column: Large StandBy Clock + Eco Controls

    private var leftClockColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(client.status.isConnected ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(client.status.label)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .lineLimit(1)

                HStack(spacing: 3) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 9))
                    Text("Eco")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(.green)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.15))
                .cornerRadius(6)

                Spacer()
            }

            Spacer()

            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                let now = context.date
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Self.hourMinuteFormatter.string(from: now))
                            .font(.system(size: 74, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .shadow(color: .black.opacity(hasStandByWallpaper ? 0.55 : 0), radius: 4, x: 0, y: 1)

                        Text(":\(Self.secondFormatter.string(from: now))")
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.cyan.opacity(0.9))
                            .shadow(color: .black.opacity(hasStandByWallpaper ? 0.55 : 0), radius: 3, x: 0, y: 1)
                    }

                    Text(Self.dateFormatter.string(from: now).capitalized)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Button(action: { powerSaver.autoDimEnabled.toggle() }) {
                    HStack(spacing: 4) {
                        Image(systemName: powerSaver.autoDimEnabled ? "sun.min.fill" : "sun.max.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text(powerSaver.autoDimEnabled ? "Auto-Dim 5p" : "Tắt Auto-Dim")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(powerSaver.autoDimEnabled ? .cyan : .gray)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#111827"))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(powerSaver.autoDimEnabled ? Color.cyan.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 1)
                    )
                }
                .buttonStyle(PlainButtonStyle())

                Button(action: { powerSaver.autoStandByEnabled.toggle() }) {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                        Text(powerSaver.autoStandByEnabled ? "Tự chờ 60s" : "Chờ thủ công")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundColor(powerSaver.autoStandByEnabled ? .green : .gray)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Color(hex: "#111827"))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(powerSaver.autoStandByEnabled ? Color.green.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 1)
                    )
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(14)
        .background(cardSurfaceColor)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(cardBorderColor, lineWidth: 1)
        )
    }

    // MARK: - Right Column: Media Player Card + Large Stream Deck Return Button

    private var rightColumn: some View {
        VStack(spacing: 10) {
            rightMediaCard

            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    powerSaver.exitStandBy()
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("Stream Deck")
                        .font(.system(size: 15, weight: .bold))
                }
                .foregroundColor(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(Color.cyan)
                .cornerRadius(12)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private var rightMediaCard: some View {
        VStack(spacing: 9) {
            HStack {
                Text("Đang phát trên PC")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.gray)
                Spacer()
            }

            HStack(spacing: 12) {
                albumArtView
                    .frame(width: 78, height: 78)
                    .cornerRadius(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(Color.white.opacity(0.14), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 4) {
                    Text(client.mediaState.title.isEmpty ? "Chưa có nhạc đang phát" : client.mediaState.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)

                    Text(client.mediaState.artist.isEmpty ? "Windows Media" : client.mediaState.artist)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            if client.mediaState.durationSec > 1 {
                SmoothSeekSlider(
                    positionSec: client.mediaState.positionSec,
                    durationSec: client.mediaState.durationSec,
                    showTimeLabels: true,
                    onEditingStarted: { client.isSeekingMedia = true },
                    onCommitSeek: { client.commitMediaSeek(to: $0) }
                )
            } else {
                Spacer(minLength: 0)
            }

            HStack(spacing: 32) {
                Button(action: { client.sendMediaControl(command: "prev") }) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                }
                Button(action: { client.sendMediaControl(command: "play_pause") }) {
                    Image(systemName: client.mediaState.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.cyan)
                }
                Button(action: { client.sendMediaControl(command: "next") }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.white)
                }
            }

            HStack(spacing: 8) {
                Button(action: {
                    let next = !client.mediaState.masterMuted
                    client.mediaState.masterMuted = next
                    client.setAudio(target: "master", volume: nil, muted: next)
                }) {
                    Image(systemName: client.mediaState.masterMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 14))
                        .foregroundColor(client.mediaState.masterMuted ? .red : .white)
                }

                SmoothVolumeSlider(
                    volume: client.mediaState.masterVolume,
                    accentColor: .white,
                    onEditingStarted: { client.beginAudioDrag(target: "master") },
                    onDragChanged: { client.updateAudioDrag(target: "master", volume: $0) },
                    onCommitVolume: { client.commitAudioDrag(target: "master", volume: $0) }
                )

                Button(action: onOpenMixer) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.cyan)
                        .padding(7)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(7)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(cardSurfaceColor)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(cardBorderColor, lineWidth: 1)
        )
    }

    private var hasStandByWallpaper: Bool {
        client.effectiveStandByWallpaper != nil
    }

    private var cardBgOpacity: Double {
        hasStandByWallpaper ? min(max(0.10, client.wallpaperConfig.cardOpacity), 0.95) : 1.0
    }

    private var cardSurfaceColor: Color {
        Color(hex: "#0D1322").opacity(cardBgOpacity)
    }

    private var cardBorderColor: Color {
        Color.white.opacity(hasStandByWallpaper ? 0.16 : 0.06)
    }

    @ViewBuilder
    private var albumArtView: some View {
        if let uiImg = client.albumArtImage {
            Image(uiImage: uiImg)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color(hex: "#1E293B")
                Image(systemName: "music.note")
                    .font(.system(size: 32))
                    .foregroundColor(.cyan)
            }
        }
    }
}
