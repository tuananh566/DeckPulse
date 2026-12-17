import SwiftUI
import UIKit

struct StandByClockMediaView: View {
    @EnvironmentObject var client: DeckSocketClient
    @ObservedObject var powerSaver: PowerSaverManager
    let onOpenMixer: () -> Void

    private static let fullTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "HH:mm:ss"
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

            VStack(spacing: 12) {
                centeredClockView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomDockRow
                    .frame(height: 96)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Centered Clock (HH:mm:ss same size + compact date, floating over wallpaper)

    private var centeredClockView: some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            VStack(spacing: 6) {
                Text(Self.fullTimeFormatter.string(from: context.date))
                    .font(.system(size: 86, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .shadow(color: .black.opacity(0.72), radius: 10, x: 0, y: 2)

                Text(Self.dateFormatter.string(from: context.date).capitalized)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(1)
                    .shadow(color: .black.opacity(0.65), radius: 5, x: 0, y: 1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
    }

    // MARK: - Bottom Dock: Compact Media Player (left) + Glass/Accent-Border Stream Deck (right)

    private var bottomDockRow: some View {
        HStack(spacing: 10) {
            compactMediaCard
                .frame(maxWidth: .infinity)
                .frame(height: 96)

            streamDeckButton
                .frame(width: 115, height: 96)
        }
    }

    private var compactMediaCard: some View {
        HStack(spacing: 10) {
            albumArtView
                .frame(width: 76, height: 76)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )

            VStack(spacing: 6) {
                // Symmetrical 2-Column Layout: [Title + Seek] | [Playback above Volume]
                HStack(spacing: 12) {
                    // Left column: Marquee Title, Artist, and slim inline Seek bar
                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeText(
                            text: client.mediaState.title.isEmpty ? "Chưa có nhạc đang phát" : client.mediaState.title,
                            font: .system(size: 14, weight: .bold),
                            color: .white
                        )
                        .frame(height: 18)

                        Text(client.mediaState.artist.isEmpty ? "Windows Media" : client.mediaState.artist)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.white.opacity(0.68))
                            .lineLimit(1)

                        Spacer(minLength: 2)

                        if client.mediaState.durationSec > 1 {
                            SmoothSeekSlider(
                                positionSec: client.mediaState.positionSec,
                                durationSec: client.mediaState.durationSec,
                                inlineTimeLabels: true,
                                slimStyle: true,
                                accentColor: accentColor,
                                onEditingStarted: { client.isSeekingMedia = true },
                                onCommitSeek: { client.commitMediaSeek(to: $0) }
                            )
                            .frame(height: 24)
                        } else {
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity)

                    // Right column: Playback centered above slim Volume + Mixer
                    VStack(spacing: 2) {
                        HStack(spacing: 22) {
                            Button(action: { client.sendMediaControl(command: "prev") }) {
                                Image(systemName: "backward.fill")
                                    .font(.system(size: 16))
                                    .foregroundColor(.white)
                            }
                            Button(action: { client.sendMediaControl(command: "play_pause") }) {
                                Image(systemName: client.mediaState.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                    .font(.system(size: 30))
                                    .foregroundColor(accentColor)
                            }
                            Button(action: { client.sendMediaControl(command: "next") }) {
                                Image(systemName: "forward.fill")
                                    .font(.system(size: 16))
                                    .foregroundColor(.white)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .buttonStyle(PlainButtonStyle())

                        Spacer(minLength: 2)

                        HStack(spacing: 8) {
                            Button(action: {
                                let next = !client.mediaState.masterMuted
                                client.mediaState.masterMuted = next
                                client.setAudio(target: "master", volume: nil, muted: next)
                            }) {
                                Image(systemName: client.mediaState.masterMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(client.mediaState.masterMuted ? .red : .white)
                            }
                            .buttonStyle(PlainButtonStyle())

                            SmoothVolumeSlider(
                                volume: client.mediaState.masterVolume,
                                slimStyle: true,
                                accentColor: .white,
                                onEditingStarted: { client.beginAudioDrag(target: "master") },
                                onDragChanged: { client.updateAudioDrag(target: "master", volume: $0) },
                                onCommitVolume: { client.commitAudioDrag(target: "master", volume: $0) }
                            )

                            Button(action: onOpenMixer) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(accentColor)
                                    .padding(6)
                                    .background(Color.white.opacity(0.08))
                                    .cornerRadius(6)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                        .frame(height: 24)
                    }
                    .frame(width: 156)
                }
            }
        }
        .padding(10)
        .background(cardSurfaceColor)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(cardBorderColor, lineWidth: 1)
        )
    }

    private var streamDeckButton: some View {
        Button(action: {
            withAnimation(.easeInOut(duration: 0.2)) {
                powerSaver.exitStandBy()
            }
        }) {
            VStack(spacing: 6) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(accentColor)
                Text("Stream Deck")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            .frame(width: 115, height: 96)
            .background(cardSurfaceColor)
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(accentColor.opacity(0.85), lineWidth: 1.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    // MARK: - Theme Helpers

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
                    .font(.system(size: 30))
                    .foregroundColor(accentColor)
            }
        }
    }
}
