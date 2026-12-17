import SwiftUI

private struct MarqueeTextWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color
    var speed: Double = 34.0
    var pauseSeconds: Double = 1.3

    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var offset: CGFloat = 0

    private var overflow: CGFloat {
        max(0, textWidth - containerWidth)
    }

    var body: some View {
        let taskKey = "\(text)|\(Int(containerWidth.rounded()))|\(Int(textWidth.rounded()))"

        GeometryReader { geo in
            Color.clear
                .overlay(
                    Text(text)
                        .font(font)
                        .foregroundColor(color)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .background(
                            GeometryReader { textGeo in
                                Color.clear
                                    .preference(key: MarqueeTextWidthKey.self, value: textGeo.size.width)
                            }
                        )
                        .offset(x: overflow > 2 ? offset : 0),
                    alignment: .leading
                )
                .clipped()
                .onAppear {
                    containerWidth = geo.size.width
                }
                .onChange(of: geo.size.width) { newWidth in
                    containerWidth = newWidth
                }
        }
        .onPreferenceChange(MarqueeTextWidthKey.self) { measured in
            textWidth = measured
        }
        .task(id: taskKey) {
            offset = 0
            let extra = overflow
            guard extra > 2, containerWidth > 0 else { return }

            let travelDistance = extra + 6
            let travelDuration = max(1.8, Double(travelDistance) / max(speed, 10.0))
            let pauseNs = UInt64(max(0.2, pauseSeconds) * 1_000_000_000)
            let travelNs = UInt64(travelDuration * 1_000_000_000)

            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: pauseNs)
                if Task.isCancelled { break }

                withAnimation(.linear(duration: travelDuration)) {
                    offset = -travelDistance
                }
                try? await Task.sleep(nanoseconds: travelNs + pauseNs)
                if Task.isCancelled { break }

                withAnimation(.linear(duration: travelDuration)) {
                    offset = 0
                }
                try? await Task.sleep(nanoseconds: travelNs)
            }
        }
    }
}
