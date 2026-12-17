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
        let vramUsed = active?.vramUsedGb ?? pc.gpuVramUsedGb
        let vramTotal = active?.vramTotalGb ?? pc.gpuVramTotalGb
        let history = client.activeGpuLoadHistory

        return overviewCard(height: height, kind: .gpu) {
            tileHeader(
                icon: "rectangle.3.group",
                title: title,
                iconColor: .purple,
                badge: pc.gpus.count > 1 ? "\(pc.gpus.count) GPU" : nil
            )

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(load))%")
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                Text("\(Int(temp))°C")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(temp >= 85 ? .orange : .purple)
            }

            Text(vramTotal > 0 ? String(format: "VRAM %.1f/%.0f GB", vramUsed, vramTotal) : "Chạm để chọn / xem GPU")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundColor(.gray)
                .lineLimit(1)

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

        let ssdTempsSummary: String = {
            if !pc.ssds.isEmpty {
                return pc.ssds.map { String(format: "%.0f°", $0.tempC) }.joined(separator: " · ")
            }
            if let maxT = pc.ssdMaxTempC {
                return String(format: "%.0f°C", maxT)
            }
            return ""
        }()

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

            if !ssdTempsSummary.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "thermometer")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.orange)
                    Text("SSD: \(ssdTempsSummary)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            } else {
                Text(String(format: "Tổng %.0f GB (%d ổ)", pc.diskTotalGb, max(pc.drives.count, 1)))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(.gray)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            progressBar(ratio: ratio, color: ratio > 0.9 ? .red : .blue)
        }
    }

    private func laptopBatteryTile(pc: PcTelemetry, height: CGFloat) -> some View {
        let pctRatio = min(max(Double(pc.batteryPercent) / 100.0, 0), 1)
        let icon: String
        let tint: Color
        let statusStr: String

        switch pc.batteryState {
        case "charging":
            icon = "battery.100.bolt"
            tint = .green
            statusStr = pc.powerWatts > 0 ? String(format: "Đang sạc +%.0fW", abs(pc.powerWatts)) : "Đang sạc"
        case "plugged_in":
            icon = "bolt.fill"
            tint = .cyan
            statusStr = "Cắm nguồn"
        default:
            icon = "battery.75"
            tint = pc.batteryPercent <= 20 ? .red : .yellow
            statusStr = pc.powerWatts > 0 ? String(format: "Đang xả -%.0fW", abs(pc.powerWatts)) : "Đang xả"
        }

        return overviewCard(height: height, kind: .battery) {
            tileHeader(icon: icon, title: "Pin Laptop", iconColor: tint)

            Text("\(pc.batteryPercent)%")
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundColor(.white)

            Text(statusStr)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundColor(tint)
                .lineLimit(1)

            Spacer(minLength: 4)

            progressBar(ratio: pctRatio, color: tint)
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

        return VStack(spacing: 5) {
            // Top half: iPhone battery
            Button(action: { onSelectDetail(.battery) }) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: "iphone")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(deviceBattery.accentColor)
                        Text("iPhone")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white.opacity(0.9))
                        if deviceBattery.isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.green)
                        }
                        Spacer(minLength: 2)
                        Text("\(deviceBattery.levelPercent)%")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(deviceBattery.accentColor)
                    }
                    progressBar(ratio: iphoneRatio, color: deviceBattery.accentColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            Rectangle()
                .fill(Color.white.opacity(0.09))
                .frame(height: 1)

            // Bottom half: ATK Mouse battery
            Button(action: onSelectMouse) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Image(systemName: "magicmouse.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(mouseColor)
                        Text("Chuột")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white.opacity(0.9))
                        if client.mouse.isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.green)
                        }
                        Spacer(minLength: 2)
                        Text(client.mouse.connected ? "\(client.mouse.batteryPercent)%" : "--")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundColor(mouseColor)
                    }
                    progressBar(ratio: mouseRatio, color: mouseColor)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
        }
        .padding(10)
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
