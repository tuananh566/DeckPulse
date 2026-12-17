import SwiftUI

struct TelemetryOverviewGridView: View {
    @EnvironmentObject var client: DeckSocketClient
    @ObservedObject var deviceBattery: DeviceBatteryMonitor

    let surfaceColor: Color
    let tileColor: Color
    let accentColor: Color
    let borderColor: Color
    let tileGlassOpacity: Double
    let hasWallpaper: Bool
    let onSelectDetail: (StatusDetailKind) -> Void
    let onSelectMouse: () -> Void

    var body: some View {
        let pc = client.pcTelemetry
        let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        let spacingY: CGFloat = 8

        GeometryReader { geo in
            let tileHeight = max(84, (geo.size.height - spacingY) / 2)

            LazyVGrid(columns: gridColumns, spacing: spacingY) {
                cpuTile(pc: pc, height: tileHeight)
                gpuTile(pc: pc, height: tileHeight)
                ramTile(pc: pc, height: tileHeight)
                diskTile(pc: pc, height: tileHeight)
                laptopBatteryTile(pc: pc, height: tileHeight)
                peripheralsBatteryTile(height: tileHeight)
            }
        }
    }

    // MARK: - 6 Overview Tiles

    private func cpuTile(pc: PcTelemetry, height: CGFloat) -> some View {
        overviewCard(height: height, kind: .cpu) {
            tileHeader(icon: "cpu", title: "CPU", iconColor: .cyan)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(pc.cpuLoad))%")
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Text("\(Int(pc.cpuTemp))°C")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(pc.cpuTemp >= 85 ? .orange : .cyan)
            }

            Text(cpuSubtitle(pc: pc))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.gray)
                .lineLimit(1)

            Spacer(minLength: 2)

            MiniOverviewSparkline(values: client.cpuLoadHistory, color: .cyan, maxValue: 100)
                .frame(height: 24)
        }
    }

    private func gpuTile(pc: PcTelemetry, height: CGFloat) -> some View {
        let active = client.activeGpu
        let title = active?.shortName.isEmpty == false ? active!.shortName : "GPU"
        let load = active?.load ?? pc.gpuLoad
        let temp = active?.temp ?? pc.gpuTemp
        let power = active?.powerWatts ?? pc.gpuPowerWatts
        let vramUsed = active?.vramUsedGb ?? pc.gpuVramUsedGb
        let vramTotal = active?.vramTotalGb ?? pc.gpuVramTotalGb
        let history = client.activeGpuLoadHistory

        return overviewCard(height: height, kind: .gpu) {
            tileHeader(icon: "rectangle.3.group", title: title, iconColor: .purple)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(load))%")
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Text("\(Int(temp))°C")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(temp >= 85 ? .orange : .purple)
            }

            Text(gpuSubtitle(vramUsed: vramUsed, vramTotal: vramTotal, powerWatts: power, gpuCount: pc.gpus.count))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.gray)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Spacer(minLength: 2)

            MiniOverviewSparkline(values: history, color: .purple, maxValue: 100)
                .frame(height: 24)
        }
    }

    private func ramTile(pc: PcTelemetry, height: CGFloat) -> some View {
        let pct = pc.ramTotalGb > 0 ? min(max(pc.ramUsedGb / pc.ramTotalGb, 0), 1) : 0

        return overviewCard(height: height, kind: .ram) {
            tileHeader(icon: "memorychip", title: "RAM", iconColor: .green, badge: "\(Int(pct * 100))%")

            Text(String(format: "%.1f / %.0f G", pc.ramUsedGb, pc.ramTotalGb))
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(String(format: "Còn trống %.1f GB", pc.ramAvailableGb))
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.gray)
                .lineLimit(1)

            Spacer(minLength: 2)

            MiniOverviewSparkline(values: client.ramPercentHistory, color: pct > 0.85 ? .orange : .green, maxValue: 100)
                .frame(height: 24)
        }
    }

    private func diskTile(pc: PcTelemetry, height: CGFloat) -> some View {
        let total = max(pc.diskTotalGb, 1)
        let used = max(0, pc.diskTotalGb - pc.diskFreeGb)
        let ratio = min(max(used / total, 0), 1)

        return overviewCard(height: height, kind: .disk) {
            tileHeader(
                icon: "internaldrive",
                title: "Ổ cứng",
                iconColor: .blue,
                badge: pc.ssds.isEmpty && pc.ssdMaxTempC != nil ? String(format: "%.0f°C", pc.ssdMaxTempC!) : nil
            )

            Text(String(format: "%.0fG trống", pc.diskFreeGb))
                .font(.system(size: 17, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if !pc.ssds.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(pc.ssds.prefix(3)) { ssd in
                        HStack(spacing: 4) {
                            Text(ssd.name)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundColor(.white.opacity(0.75))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer(minLength: 2)
                            Text(String(format: "%.0f°C", ssd.tempC))
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(ssd.tempC > 65 ? .red : .orange)
                                .fixedSize()
                        }
                    }
                }
            } else {
                Text(String(format: "Tổng %.0f GB (%d ổ)", pc.diskTotalGb, max(pc.drives.count, 1)))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            progressBar(ratio: ratio, color: ratio > 0.9 ? .red : .blue)
        }
    }

    private func laptopBatteryTile(pc: PcTelemetry, height: CGFloat) -> some View {
        let pctRatio = min(max(Double(pc.batteryPercent) / 100.0, 0), 1)
        let headerIcon: String
        let ringIcon: String
        let tint: Color
        let statusStr: String

        switch pc.batteryState {
        case "charging":
            headerIcon = "battery.100.bolt"
            ringIcon = "bolt.fill"
            tint = .green
            statusStr = pc.powerWatts > 0 ? String(format: "Sạc +%.0fW", abs(pc.powerWatts)) : "Đang sạc"
        case "plugged_in":
            headerIcon = "bolt.fill"
            ringIcon = "bolt.fill"
            tint = .cyan
            statusStr = "Cắm nguồn"
        default:
            headerIcon = "battery.75"
            ringIcon = "battery.75"
            tint = pc.batteryPercent <= 20 ? .red : .yellow
            statusStr = pc.powerWatts > 0 ? String(format: "Xả -%.0fW", abs(pc.powerWatts)) : "Đang xả"
        }

        return overviewCard(height: height, kind: .battery) {
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: headerIcon)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(tint)
                        Text("Pin Laptop")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                    }

                    Text("\(pc.batteryPercent)%")
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)

                    Text(statusStr)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(tint)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                CircularBatteryGauge(
                    progress: pctRatio,
                    color: tint,
                    icon: ringIcon,
                    size: 36,
                    lineWidth: 4
                )
            }

            Spacer(minLength: 2)

            MiniBipolarBatteryChart(samples: client.batteryPowerHistory)
                .frame(height: 26)
        }
    }

    private func peripheralsBatteryTile(height: CGFloat) -> some View {
        let iphoneRatio = min(max(Double(deviceBattery.levelPercent) / 100.0, 0), 1)
        let mouseColor: Color = client.mouse.connected
            ? (client.mouse.batteryPercent <= 20 ? .red : .green)
            : .gray
        let mouseRatio = client.mouse.connected
            ? min(max(Double(client.mouse.batteryPercent) / 100.0, 0), 1)
            : 0.0

        return VStack(spacing: 0) {
            // Top half: iPhone battery
            Button(action: { onSelectDetail(.battery) }) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("iPhone")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                        Text("\(deviceBattery.levelPercent)%")
                            .font(.system(size: 19, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    CircularBatteryGauge(
                        progress: iphoneRatio,
                        color: deviceBattery.accentColor,
                        icon: deviceBattery.isCharging ? "bolt.fill" : "iphone",
                        size: 34,
                        lineWidth: 4
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            Rectangle()
                .fill(Color.white.opacity(0.09))
                .frame(height: 1)

            // Bottom half: ATK Mouse battery
            Button(action: onSelectMouse) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Chuột")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.gray)
                            .lineLimit(1)
                        Text(client.mouse.connected ? "\(client.mouse.batteryPercent)%" : "--")
                            .font(.system(size: 19, weight: .bold, design: .monospaced))
                            .foregroundColor(client.mouse.connected ? .white : .gray)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 2)

                    CircularBatteryGauge(
                        progress: mouseRatio,
                        color: mouseColor,
                        icon: client.mouse.isCharging ? "bolt.fill" : "magicmouse.fill",
                        size: 34,
                        lineWidth: 4
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, maxHeight: height)
        .frame(height: height)
        .background(
            LinearGradient(
                gradient: Gradient(colors: [
                    tileColor.opacity(hasWallpaper ? tileGlassOpacity : 0.92),
                    surfaceColor.opacity(hasWallpaper ? min(0.92, tileGlassOpacity + 0.08) : 0.98)
                ]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(borderColor, lineWidth: 1)
        )
    }

    // MARK: - Helpers

    private func overviewCard<Content: View>(
        height: CGFloat,
        kind: StatusDetailKind,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: { onSelectDetail(kind) }) {
            VStack(alignment: .leading, spacing: 3) {
                content()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: height)
            .background(
                LinearGradient(
                    gradient: Gradient(colors: [
                        tileColor.opacity(hasWallpaper ? tileGlassOpacity : 0.92),
                        surfaceColor.opacity(hasWallpaper ? min(0.92, tileGlassOpacity + 0.08) : 0.98)
                    ]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(borderColor, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func tileHeader(icon: String, title: String, iconColor: Color, badge: String? = nil) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(iconColor)
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.white.opacity(0.9))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 2)
            if let badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(iconColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(iconColor.opacity(0.16))
                    .cornerRadius(4)
            }
        }
    }

    private func progressBar(ratio: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.white.opacity(0.10))
                RoundedRectangle(cornerRadius: 3)
                    .fill(color)
                    .frame(width: max(4, geo.size.width * CGFloat(ratio)))
            }
        }
        .frame(height: 6)
    }

    private func cpuSubtitle(pc: PcTelemetry) -> String {
        var parts: [String] = []
        if pc.cpuClockGhz > 0 {
            parts.append(String(format: "%.1f GHz", pc.cpuClockGhz))
        }
        if pc.cpuPowerWatts > 0 {
            parts.append(String(format: "%.0f W", pc.cpuPowerWatts))
        }
        return parts.isEmpty ? "Tải & Nhiệt độ" : parts.joined(separator: " · ")
    }

    private func gpuSubtitle(vramUsed: Double, vramTotal: Double, powerWatts: Double, gpuCount: Int) -> String {
        var parts: [String] = []
        if vramTotal > 0 {
            parts.append(String(format: "VRAM %.1f/%.0fG", vramUsed, vramTotal))
        }
        if powerWatts > 0 {
            parts.append(String(format: "%.0f W", powerWatts))
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        if gpuCount > 1 {
            return "Chạm để chọn GPU"
        }
        return "GPU Telemetry"
    }
}

private struct CircularBatteryGauge: View {
    let progress: Double
    let color: Color
    let icon: String
    var size: CGFloat = 34
    var lineWidth: CGFloat = 4

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: lineWidth)

            Circle()
                .trim(from: 0, to: CGFloat(clamped))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            Image(systemName: icon)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundColor(color)
        }
        .frame(width: size, height: size)
    }
}

private struct MiniOverviewSparkline: View {
    let values: [Double]
    let color: Color
    let maxValue: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts = values.count >= 2 ? values : [0.0, 0.0]

            ZStack {
                Path { path in
                    for (idx, val) in pts.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(max(pts.count - 1, 1))
                        let ratio = min(max(val / max(maxValue, 1), 0), 1)
                        let y = h - ratio * (h - 2) - 1
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: h))
                            path.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        gradient: Gradient(colors: [color.opacity(0.32), color.opacity(0.02)]),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                Path { path in
                    for (idx, val) in pts.enumerated() {
                        let x = w * CGFloat(idx) / CGFloat(max(pts.count - 1, 1))
                        let ratio = min(max(val / max(maxValue, 1), 0), 1)
                        let y = h - ratio * (h - 2) - 1
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
        .background(Color.white.opacity(0.04))
        .cornerRadius(5)
    }
}

private struct MiniBipolarBatteryChart: View {
    let samples: [BatteryPowerSample]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let pts: [BatteryPowerSample] = samples.count >= 2
                ? samples
                : [BatteryPowerSample(watts: 0, state: "plugged_in"), BatteryPowerSample(watts: 0, state: "plugged_in")]
            let peak = max(pts.map { abs($0.watts) }.max() ?? 0, 20.0)
            let midY = h / 2.0
            let halfH = max(4, (h - 4) / 2.0)

            ZStack {
                // 0W center baseline
                Path { p in
                    p.move(to: CGPoint(x: 0, y: midY))
                    p.addLine(to: CGPoint(x: w, y: midY))
                }
                .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                // Per-segment colored curve
                ForEach(0..<(pts.count - 1), id: \.self) { idx in
                    let p0 = pointFor(idx: idx, sample: pts[idx], total: pts.count, width: w, midY: midY, halfH: halfH, peak: peak)
                    let p1 = pointFor(idx: idx + 1, sample: pts[idx + 1], total: pts.count, width: w, midY: midY, halfH: halfH, peak: peak)
                    let segColor = colorFor(state: pts[idx + 1].state)

                    Path { seg in
                        seg.move(to: p0)
                        seg.addLine(to: p1)
                    }
                    .stroke(segColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .background(Color.white.opacity(0.04))
        .cornerRadius(5)
    }

    private func pointFor(
        idx: Int,
        sample: BatteryPowerSample,
        total: Int,
        width: CGFloat,
        midY: CGFloat,
        halfH: CGFloat,
        peak: Double
    ) -> CGPoint {
        let x = width * CGFloat(idx) / CGFloat(max(total - 1, 1))
        let clampedRatio = min(max(sample.watts / peak, -1.0), 1.0)
        let y = midY - CGFloat(clampedRatio) * halfH
        return CGPoint(x: x, y: y)
    }

    private func colorFor(state: String) -> Color {
        switch state {
        case "charging": return .green
        case "plugged_in": return .cyan
        default: return .yellow
        }
    }
}
