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
                    .frame(width: 265)
                    .frame(maxHeight: .infinity)
                rightColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Left Column: Minimalist StandBy Clock (No Glass Box, No Seconds, No Eco Pills)

    private var leftClockColumn: some View {
        TimelineView(.everyMinute) { context in
            Text(Self.hourMinuteFormatter.string(from: context.date))
                .font(.system(size: 86, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .shadow(color: .black.opacity(0.65), radius: 8, x: 0, y: 2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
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
                .foregroundColor(accentForegroundColor)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(accentColor)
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
                    accentColor: accentColor,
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
                        .foregroundColor(accentColor)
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
                        .foregroundColor(accentColor)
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

    private var isAdaptiveActive: Bool {
        hasStandByWallpaper &&
        client.wallpaperConfig.adaptiveThemeEnabled &&
        client.wallpaperConfig.standbyAccentHex != nil
    }

    private var surfaceBaseColor: Color {
        isAdaptiveActive ? Color(hex: client.wallpaperConfig.standbySurfaceHex ?? "#0D1322") : Color(hex: "#0D1322")
    }

    private var tileBaseColor: Color {
        isAdaptiveActive ? Color(hex: client.wallpaperConfig.standbyTileHex ?? "#1E293B") : Color(hex: "#1E293B")
    }

    private var accentColor: Color {
        isAdaptiveActive ? Color(hex: client.wallpaperConfig.standbyAccentHex ?? "#38BDF8") : Color.cyan
    }

    private var accentForegroundColor: Color {
        isAdaptiveActive ? Color.contrastingForeground(forHex: client.wallpaperConfig.standbyAccentHex ?? "#38BDF8") : Color.black
    }

    private var cardBgOpacity: Double {
        hasStandByWallpaper ? min(max(0.10, client.wallpaperConfig.cardOpacity), 0.95) : 1.0
    }

    private var cardSurfaceColor: Color {
        surfaceBaseColor.opacity(cardBgOpacity)
    }

    private var cardBorderColor: Color {
        isAdaptiveActive
            ? accentColor.opacity(0.24)
            : Color.white.opacity(hasStandByWallpaper ? 0.16 : 0.06)
    }

    @ViewBuilder
    private var albumArtView: some View {
        if let uiImg = client.albumArtImage {
            Image(uiImage: uiImg)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                tileBaseColor
                Image(systemName: "music.note")
                    .font(.system(size: 32))
                    .foregroundColor(accentColor)
            }
        }
    }
}
