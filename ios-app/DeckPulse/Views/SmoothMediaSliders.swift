import SwiftUI
import UIKit

enum DeckIconCache {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 128
        return c
    }()

    static func image(forBase64 base64: String?) -> UIImage? {
        guard let b64 = base64, !b64.isEmpty else { return nil }
        let key = b64 as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let data = Data(base64Encoded: b64),
              let decoded = UIImage(data: data) else {
            return nil
        }
        cache.setObject(decoded, forKey: key)
        return decoded
    }
}

struct SmoothSeekSlider: View {
    let positionSec: Double
    let durationSec: Double
    var showTimeLabels: Bool = false
    var inlineTimeLabels: Bool = false
    var slimStyle: Bool = false
    var accentColor: Color = .cyan
    let onEditingStarted: () -> Void
    let onCommitSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var draftSec: Double = 0

    var body: some View {
        let safeDuration = max(durationSec, 1)
        let displayedSec = isDragging
            ? min(max(0, draftSec), safeDuration)
            : min(max(0, positionSec), safeDuration)

        if inlineTimeLabels {
            HStack(spacing: 5) {
                Text(formatTime(displayedSec))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.gray)
                    .fixedSize()

                sliderControl(safeDuration: safeDuration, displayedSec: displayedSec)

                Text(formatTime(safeDuration))
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundColor(.gray)
                    .fixedSize()
            }
        } else if showTimeLabels {
            VStack(spacing: 3) {
                sliderControl(safeDuration: safeDuration, displayedSec: displayedSec)

                HStack {
                    Text(formatTime(displayedSec))
                    Spacer()
                    Text(formatTime(safeDuration))
                }
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(.gray)
            }
        } else {
            sliderControl(safeDuration: safeDuration, displayedSec: displayedSec)
        }
    }

    @ViewBuilder
    private func sliderControl(safeDuration: Double, displayedSec: Double) -> some View {
        if slimStyle {
            SlimInteractiveBar(
                progress: safeDuration > 0 ? (displayedSec / safeDuration) : 0,
                tint: accentColor,
                isDragging: isDragging,
                onDragRatio: { ratio in
                    draftSec = ratio * safeDuration
                    if !isDragging {
                        isDragging = true
                        onEditingStarted()
                    }
                },
                onEndRatio: { ratio in
                    let finalVal = ratio * safeDuration
                    draftSec = finalVal
                    isDragging = false
                    onCommitSeek(finalVal)
                }
            )
        } else {
            Slider(
                value: Binding(
                    get: { displayedSec },
                    set: { newVal in
                        let clamped = min(max(0, newVal), safeDuration)
                        draftSec = clamped
                        if !isDragging {
                            isDragging = true
                            onEditingStarted()
                        }
                    }
                ),
                in: 0...safeDuration,
                onEditingChanged: { editing in
                    if editing {
                        if !isDragging {
                            draftSec = min(max(0, positionSec), safeDuration)
                            isDragging = true
                            onEditingStarted()
                        }
                    } else {
                        let finalVal = min(max(0, draftSec), safeDuration)
                        isDragging = false
                        onCommitSeek(finalVal)
                    }
                }
            )
            .accentColor(accentColor)
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

struct SmoothVolumeSlider: View {
    let volume: Float
    var slimStyle: Bool = false
    var accentColor: Color = .white
    let onEditingStarted: () -> Void
    let onDragChanged: (Float) -> Void
    let onCommitVolume: (Float) -> Void

    @State private var isDragging = false
    @State private var draftVolume: Double = 0

    var body: some View {
        let displayedVol = isDragging
            ? min(max(0, draftVolume), 1)
            : min(max(0, Double(volume)), 1)

        if slimStyle {
            SlimInteractiveBar(
                progress: displayedVol,
                tint: accentColor,
                isDragging: isDragging,
                onDragRatio: { ratio in
                    draftVolume = ratio
                    if !isDragging {
                        isDragging = true
                        onEditingStarted()
                    }
                    onDragChanged(Float(ratio))
                },
                onEndRatio: { ratio in
                    draftVolume = ratio
                    isDragging = false
                    onCommitVolume(Float(ratio))
                }
            )
        } else {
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
            .accentColor(accentColor)
        }
    }
}

private struct SlimInteractiveBar: View {
    let progress: Double
    let tint: Color
    let isDragging: Bool
    let onDragRatio: (Double) -> Void
    let onEndRatio: (Double) -> Void

    var body: some View {
        let clamped = min(max(0, progress), 1)
        let trackHeight: CGFloat = isDragging ? 9 : 6

        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.20))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(tint)
                    .frame(
                        width: max(trackHeight, geo.size.width * CGFloat(clamped)),
                        height: trackHeight
                    )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let ratio = Double(min(max(0, value.location.x / max(geo.size.width, 1)), 1))
                        onDragRatio(ratio)
                    }
                    .onEnded { value in
                        let ratio = Double(min(max(0, value.location.x / max(geo.size.width, 1)), 1))
                        onEndRatio(ratio)
                    }
            )
            .animation(.easeOut(duration: 0.14), value: isDragging)
        }
        .frame(height: 24)
    }
}
