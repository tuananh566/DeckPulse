import SwiftUI

enum StatusDetailKind: String, Identifiable, Equatable {
    case cpu
    case gpu
    case ram
    case disk
    case battery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: return "Chi tiết CPU"
        case .gpu: return "Chi tiết GPU"
        case .ram: return "Chi tiết RAM"
        case .disk: return "Chi tiết Ổ đĩa (Disk)"
        case .battery: return "Chi tiết Pin (Laptop & iPhone)"
        }
    }

    var icon: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "rectangle.3.group"
        case .ram: return "memorychip"
        case .disk: return "internaldrive"
        case .battery: return "battery.100.bolt"
        }
    }

    var accent: Color {
        switch self {
        case .cpu: return .cyan
        case .gpu: return .purple
        case .ram: return .green
        case .disk: return .blue
        case .battery: return .yellow
        }
    }
}

struct StatusDetailPopup: View {
    @EnvironmentObject var client: DeckSocketClient
    @ObservedObject var deviceBattery: DeviceBatteryMonitor
    let kind: StatusDetailKind
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.62)
                .ignoresSafeArea()
                .onTapGesture { onDismiss() }

            VStack(spacing: 10) {
                headerBar

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 10) {
                        switch kind {
                        case .cpu:
                            cpuDetailContent
                        case .gpu:
                            gpuDetailContent
                        case .ram:
                            ramDetailContent
                        case .disk:
                            diskDetailContent
                        case .battery:
                            batteryDetailContent
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
            .padding(14)
            .frame(maxWidth: 530, maxHeight: 350)
            .background(Color(hex: "#0F172A"))
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(kind.accent.opacity(0.45), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(0.55), radius: 22, x: 0, y: 8)
            .padding(.horizontal, 16)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: kind.icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(kind.accent)
            Text(kind.title)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)

            Spacer()

            if kind == .cpu || kind == .ram {
                Button(action: {
                    client.sendSystemAction(command: "open_taskmgr")
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 11, weight: .bold))
                        Text("Mở Task Manager")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(kind.accent)
                    .cornerRadius(8)
                }
            }

            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.gray)
            }
        }
    }

    // MARK: - CPU Detail

    private var cpuDetailContent: some View {
        let pc = client.pcTelemetry
        return VStack(alignment: .leading, spacing: 8) {
            if !pc.cpuName.isEmpty {
                Text(pc.cpuName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.cyan)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                metricBox(title: "Mức tải", value: String(format: "%.1f%%", pc.cpuLoad), accent: .cyan)
                metricBox(title: "Nhiệt độ", value: pc.cpuTemp > 0 ? String(format: "%.0f°C", pc.cpuTemp) : "--", accent: .orange)
                metricBox(title: "Xung nhịp", value: pc.cpuClockGhz > 0 ? String(format: "%.2f GHz", pc.cpuClockGhz) : "--", accent: .blue)
                metricBox(title: "Công suất", value: pc.cpuPowerWatts > 0 ? String(format: "%.1f W", pc.cpuPowerWatts) : "--", accent: .yellow)
            }

            HStack(spacing: 8) {
                SparklineCard(
                    title: "Tải CPU (60s)",
                    valueText: "\(Int(pc.cpuLoad))%",
                    data: client.cpuLoadHistory,
                    fixedMax: 100,
                    accent: .cyan
                )
                SparklineCard(
                    title: "Nhiệt độ CPU (60s)",
                    valueText: pc.cpuTemp > 0 ? "\(Int(pc.cpuTemp))°C" : "--",
                    data: client.cpuTempHistory,
                    fixedMax: 100,
                    accent: .orange
                )
            }

            if !pc.cpuCoreLoads.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Tải từng nhân (\(pc.cpuCoreLoads.count) cores)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.gray)

                    let cols = Array(repeating: GridItem(.flexible(), spacing: 6), count: min(max(pc.cpuCoreLoads.count, 4), 8))
                    LazyVGrid(columns: cols, spacing: 5) {
                        ForEach(Array(pc.cpuCoreLoads.enumerated()), id: \.offset) { idx, load in
                            VStack(spacing: 2) {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Color.white.opacity(0.08))
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(load > 80 ? Color.red : (load > 50 ? Color.orange : Color.cyan))
                                            .frame(width: geo.size.width * CGFloat(min(max(load, 0), 100) / 100.0))
                                    }
                                }
                                .frame(height: 6)

                                Text("C\(idx + 1) \(Int(load))%")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(.gray)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(9)
                .background(Color(hex: "#141B2D"))
                .cornerRadius(10)
            }

            topProcessesCard(
                title: "Top 5 ứng dụng ăn CPU",
                items: pc.topCpuProcesses,
                showCpuPrimary: true
            )
        }
    }

    // MARK: - GPU Detail

    private var gpuDetailContent: some View {
        let pc = client.pcTelemetry
        let gpus = pc.gpus
        let selectedGpu: GpuTelemetryItem? = client.activeGpu

        let gpuId = selectedGpu?.id ?? ""
        let gpuName = selectedGpu?.name ?? pc.gpuName
        let gpuLoad = selectedGpu?.load ?? pc.gpuLoad
        let gpuTemp = selectedGpu?.temp ?? pc.gpuTemp
        let gpuHotSpot = selectedGpu?.hotSpotTemp
        let gpuPower = selectedGpu?.powerWatts ?? pc.gpuPowerWatts
        let gpuFan = selectedGpu?.fanRpm ?? pc.gpuFanRpm
        let gpuCoreClk = selectedGpu?.coreClockMhz ?? pc.gpuCoreClockMhz
        let gpuMemClk = selectedGpu?.memoryClockMhz ?? pc.gpuMemoryClockMhz
        let vramUsed = selectedGpu?.vramUsedGb ?? pc.gpuVramUsedGb
        let vramTotal = selectedGpu?.vramTotalGb ?? pc.gpuVramTotalGb
        let vramRatio = vramTotal > 0 ? min(max(vramUsed / vramTotal, 0), 1) : 0

        let loadHist = (!gpuId.isEmpty ? client.gpuLoadHistories[gpuId] : nil) ?? client.gpuLoadHistory
        let tempHist = (!gpuId.isEmpty ? client.gpuTempHistories[gpuId] : nil) ?? client.gpuTempHistory

        return VStack(alignment: .leading, spacing: 8) {
            if gpus.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(gpus) { gpu in
                            let active = gpu.id == selectedGpu?.id
                            Button(action: {
                                client.selectedGpuId = gpu.id
                            }) {
                                HStack(spacing: 5) {
                                    Text(gpu.shortName)
                                        .font(.system(size: 11, weight: .bold))
                                    Text("\(Int(gpu.load))%")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .opacity(0.85)
                                }
                                .foregroundColor(active ? .black : .white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(active ? Color.purple : Color(hex: "#141B2D"))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(active ? Color.purple : Color.white.opacity(0.1), lineWidth: 1)
                                )
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                }
            }

            if !gpuName.isEmpty {
                HStack(spacing: 6) {
                    Text(gpuName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.purple)
                        .lineLimit(1)
                    if let hot = gpuHotSpot, hot > 0 {
                        Spacer()
                        Text(String(format: "HotSpot %.0f°C", hot))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(.orange)
                    }
                }
            }

            HStack(spacing: 8) {
                metricBox(title: "Mức tải", value: String(format: "%.1f%%", gpuLoad), accent: .purple)
                metricBox(title: "Nhiệt độ", value: gpuTemp > 0 ? String(format: "%.0f°C", gpuTemp) : "--", accent: .orange)
                metricBox(title: "Công suất", value: gpuPower > 0 ? String(format: "%.1f W", gpuPower) : "--", accent: .yellow)
                metricBox(title: "Quạt GPU", value: gpuFan > 0 ? "\(gpuFan) RPM" : "--", accent: .cyan)
            }

            HStack(spacing: 8) {
                metricBox(title: "Core Clock", value: gpuCoreClk > 0 ? "\(Int(gpuCoreClk)) MHz" : "--", accent: .blue)
                metricBox(title: "Mem Clock", value: gpuMemClk > 0 ? "\(Int(gpuMemClk)) MHz" : "--", accent: .green)
                if vramTotal == 0 && vramUsed > 0 {
                    metricBox(title: "VRAM đã dùng", value: String(format: "%.2f GB", vramUsed), accent: .purple)
                }
            }

            if vramTotal > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("VRAM đang dùng")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.gray)
                        Spacer()
                        Text(String(format: "%.2f / %.1f GB (%.0f%%)", vramUsed, vramTotal, vramRatio * 100))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white.opacity(0.08))
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.purple)
                                .frame(width: geo.size.width * CGFloat(vramRatio))
                        }
                    }
                    .frame(height: 8)
                }
                .padding(9)
                .background(Color(hex: "#141B2D"))
                .cornerRadius(10)
            }

            HStack(spacing: 8) {
                SparklineCard(
                    title: "Tải GPU (60s)",
                    valueText: "\(Int(gpuLoad))%",
                    data: loadHist,
                    fixedMax: 100,
                    accent: .purple
                )
                SparklineCard(
                    title: "Nhiệt độ GPU (60s)",
                    valueText: gpuTemp > 0 ? "\(Int(gpuTemp))°C" : "--",
                    data: tempHist,
                    fixedMax: 100,
                    accent: .orange
                )
            }
        }
    }

    // MARK: - RAM Detail

    private var ramDetailContent: some View {
        let pc = client.pcTelemetry
        let ratio = pc.ramTotalGb > 0 ? min(max(pc.ramUsedGb / pc.ramTotalGb, 0), 1) : 0

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                metricBox(title: "Đã dùng", value: String(format: "%.1f GB", pc.ramUsedGb), accent: .green)
                metricBox(title: "Còn trống", value: String(format: "%.1f GB", pc.ramAvailableGb), accent: .cyan)
                metricBox(title: "Tổng RAM", value: String(format: "%.0f GB", pc.ramTotalGb), accent: .blue)
                metricBox(title: "Tỷ lệ", value: String(format: "%.0f%%", ratio * 100), accent: .yellow)
            }

            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.08))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(ratio > 0.85 ? Color.red : Color.green)
                            .frame(width: geo.size.width * CGFloat(ratio))
                    }
                }
                .frame(height: 8)
            }
            .padding(9)
            .background(Color(hex: "#141B2D"))
            .cornerRadius(10)

            SparklineCard(
                title: "Mức dùng RAM 60 giây gần nhất",
                valueText: String(format: "%.0f%%", ratio * 100),
                data: client.ramPercentHistory,
                fixedMax: 100,
                accent: .green
            )

            topProcessesCard(
                title: "Top 5 ứng dụng ăn RAM",
                items: pc.topRamProcesses,
                showCpuPrimary: false
            )
        }
    }

    // MARK: - Disk Detail

    private var diskDetailContent: some View {
        let pc = client.pcTelemetry
        return VStack(alignment: .leading, spacing: 8) {
            if !pc.ssds.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "thermometer")
                            .foregroundColor(.orange)
                        Text("Nhiệt độ tất cả SSD (\(pc.ssds.count) ổ)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.gray)
                        Spacer()
                    }

                    ForEach(pc.ssds) { ssd in
                        HStack(spacing: 8) {
                            Image(systemName: "internaldrive")
                                .font(.system(size: 11))
                                .foregroundColor(.blue)
                            Text(ssd.name)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Spacer()
                            Text(String(format: "%.0f°C", ssd.tempC))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(ssd.tempC > 65 ? .red : .orange)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((ssd.tempC > 65 ? Color.red : Color.orange).opacity(0.16))
                                .cornerRadius(5)
                        }
                    }
                }
                .padding(10)
                .background(Color(hex: "#141B2D"))
                .cornerRadius(10)
            } else if let temp = pc.ssdMaxTempC {
                HStack {
                    Image(systemName: "thermometer")
                        .foregroundColor(.orange)
                    Text("Nhiệt độ SSD cao nhất:")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.gray)
                    Text(String(format: "%.0f°C", temp))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(temp > 65 ? .red : .orange)
                    Spacer()
                }
                .padding(9)
                .background(Color(hex: "#141B2D"))
                .cornerRadius(10)
            }

            if pc.drives.isEmpty {
                Text("Đang chờ dữ liệu phân vùng ổ đĩa từ Windows...")
                    .font(.system(size: 12))
                    .foregroundColor(.gray)
                    .padding(12)
            } else {
                ForEach(pc.drives) { drive in
                    let ratio = drive.totalGb > 0 ? min(max(drive.usedGb / drive.totalGb, 0), 1) : 0
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: "internaldrive.fill")
                                .foregroundColor(.blue)
                            Text("\(drive.name) (\(drive.label))")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.white)
                            Spacer()
                            if let dTemp = drive.tempC {
                                Text(String(format: "%.0f°C", dTemp))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundColor(.orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.15))
                                    .cornerRadius(5)
                            }
                            Text(String(format: "Trống %.1f / %.0f GB", drive.freeGb, drive.totalGb))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.cyan)
                        }

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.white.opacity(0.08))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(ratio > 0.9 ? Color.red : Color.blue)
                                    .frame(width: geo.size.width * CGFloat(ratio))
                            }
                        }
                        .frame(height: 8)

                        HStack {
                            Text(String(format: "Đã dùng: %.1f GB (%.0f%%)", drive.usedGb, ratio * 100))
                                .font(.system(size: 10))
                                .foregroundColor(.gray)
                            Spacer()
                        }
                    }
                    .padding(10)
                    .background(Color(hex: "#141B2D"))
                    .cornerRadius(10)
                }
            }
        }
    }

    // MARK: - Battery Detail

    private var batteryDetailContent: some View {
        let pc = client.pcTelemetry

        let stateLabel: String
        let stateColor: Color
        let chartColor: Color
        let timeStr: String
        let signedWattText: String

        switch pc.batteryState {
        case "charging":
            stateLabel = "Đang sạc"
            stateColor = .green
            chartColor = .green
            timeStr = "Đang nạp"
            signedWattText = pc.powerWatts > 0 ? String(format: "+%.1f W", abs(pc.powerWatts)) : "0.0 W"
        case "plugged_in":
            stateLabel = "Cắm nguồn"
            stateColor = .cyan
            chartColor = .cyan
            timeStr = "Đang giữ mức"
            signedWattText = "0.0 W"
        default:
            stateLabel = "Đang xả"
            stateColor = .yellow
            chartColor = .yellow
            signedWattText = pc.powerWatts > 0 ? String(format: "-%.1f W", abs(pc.powerWatts)) : "0.0 W"
            if let mins = pc.batteryRemainingMinutes, mins > 0 {
                let h = mins / 60
                let m = mins % 60
                timeStr = h > 0 ? "\(h)g \(m)p" : "\(m) phút"
            } else {
                timeStr = "--"
            }
        }

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                metricBox(title: "Mức pin", value: "\(pc.batteryPercent)%", accent: stateColor)
                metricBox(title: "Trạng thái", value: stateLabel, accent: stateColor)
                metricBox(title: "Công suất", value: signedWattText, accent: chartColor)
                metricBox(title: "Thời gian còn", value: timeStr, accent: .blue)
            }

            HStack(spacing: 8) {
                metricBox(
                    title: "Độ chai / Health",
                    value: pc.batteryHealthPercent != nil ? "\(pc.batteryHealthPercent!)%" : "--",
                    accent: .green
                )
                metricBox(
                    title: "Điện áp (Voltage)",
                    value: pc.batteryVoltageV != nil ? String(format: "%.2f V", pc.batteryVoltageV!) : "--",
                    accent: .purple
                )
                metricBox(
                    title: "Giới hạn G-Helper",
                    value: "\(client.ghelper.chargeLimit)%",
                    accent: .cyan
                )
            }

            BipolarBatteryChartCard(
                samples: client.batteryPowerHistory,
                currentText: signedWattText,
                currentColor: chartColor
            )

            // iPhone Battery Section
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "iphone")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(deviceBattery.accentColor)
                    Text("Pin iPhone")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                    if deviceBattery.isLowPowerMode {
                        Text("Tiết kiệm pin")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(.yellow)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.yellow.opacity(0.16))
                            .cornerRadius(5)
                    }
                    Spacer()
                    Text("\(deviceBattery.levelPercent)% · \(deviceBattery.stateLabel)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(deviceBattery.accentColor)
                }

                GeometryReader { geo in
                    let ratio = min(max(Double(deviceBattery.levelPercent) / 100.0, 0), 1)
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.white.opacity(0.08))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(deviceBattery.accentColor)
                            .frame(width: geo.size.width * CGFloat(ratio))
                    }
                }
                .frame(height: 8)
            }
            .padding(10)
            .background(Color(hex: "#141B2D"))
            .cornerRadius(10)
        }
    }

    // MARK: - Shared Components

    private func metricBox(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.gray)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundColor(accent)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(Color(hex: "#141B2D"))
        .cornerRadius(9)
    }

    private func topProcessesCard(title: String, items: [ProcessUsageItem], showCpuPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.gray)

            if items.isEmpty {
                Text("Đang thu thập dữ liệu tiến trình...")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, proc in
                    HStack {
                        Text("\(idx + 1). \(proc.name)")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .lineLimit(1)
                        Spacer()
                        if showCpuPrimary {
                            Text(String(format: "%.1f%% CPU", proc.cpuPercent))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.cyan)
                            Text(String(format: "· %.0f MB", proc.ramMb))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.gray)
                        } else {
                            Text(proc.ramMb >= 1024
                                ? String(format: "%.2f GB", proc.ramMb / 1024.0)
                                : String(format: "%.0f MB", proc.ramMb))
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.green)
                            Text(String(format: "· %.1f%% CPU", proc.cpuPercent))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.gray)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(9)
        .background(Color(hex: "#141B2D"))
        .cornerRadius(10)
    }
}

private struct SparklineCard: View {
    let title: String
    let valueText: String
    let data: [Double]
    let fixedMax: Double?
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.gray)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(accent)
            }

            GeometryReader { geo in
                let points = normalizedPoints(in: geo.size)
                if points.count >= 2 {
                    ZStack {
                        Path { path in
                            path.move(to: CGPoint(x: points[0].x, y: geo.size.height))
                            for pt in points {
                                path.addLine(to: pt)
                            }
                            path.addLine(to: CGPoint(x: points.last!.x, y: geo.size.height))
                            path.closeSubpath()
                        }
                        .fill(
                            LinearGradient(
                                gradient: Gradient(colors: [accent.opacity(0.35), accent.opacity(0.02)]),
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        Path { path in
                            path.move(to: points[0])
                            for pt in points.dropFirst() {
                                path.addLine(to: pt)
                            }
                        }
                        .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                } else {
                    Text("Đang ghi dữ liệu...")
                        .font(.system(size: 10))
                        .foregroundColor(.gray)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 54)
        }
        .padding(9)
        .background(Color(hex: "#141B2D"))
        .cornerRadius(10)
    }

    private func normalizedPoints(in size: CGSize) -> [CGPoint] {
        guard data.count >= 2, size.width > 0, size.height > 0 else { return [] }
        let maxVal = max(fixedMax ?? ((data.max() ?? 1) * 1.15), 1.0)
        let minVal = 0.0
        let span = max(maxVal - minVal, 1.0)

        return data.enumerated().map { idx, val in
            let x = size.width * CGFloat(idx) / CGFloat(data.count - 1)
            let norm = min(max((val - minVal) / span, 0), 1)
            let y = size.height * (1.0 - CGFloat(norm))
            return CGPoint(x: x, y: y)
        }
    }
}

private struct BipolarBatteryChartCard: View {
    let samples: [BatteryPowerSample]
    let currentText: String
    let currentColor: Color

    private var axisMax: Double {
        let maxAbs = samples.map { abs($0.watts) }.max() ?? 0
        let padded = max(20.0, maxAbs * 1.15)
        return ceil(padded / 5.0) * 5.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Công suất sạc / xả (60s)")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.gray)

                HStack(spacing: 6) {
                    legendDot(color: .green, label: "+Sạc")
                    legendDot(color: .cyan, label: "Cắm")
                    legendDot(color: .yellow, label: "-Xả")
                }

                Spacer()

                Text(currentText)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(currentColor)
            }

            HStack(spacing: 6) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("+\(Int(axisMax))W")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.green.opacity(0.85))
                    Spacer()
                    Text("0W")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.gray)
                    Spacer()
                    Text("-\(Int(axisMax))W")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundColor(.yellow.opacity(0.85))
                }
                .frame(width: 36, height: 74)

                GeometryReader { geo in
                    let w = geo.size.width
                    let h = geo.size.height
                    let midY = h / 2.0

                    ZStack {
                        // Dashed 0W axis
                        Path { p in
                            p.move(to: CGPoint(x: 0, y: midY))
                            p.addLine(to: CGPoint(x: w, y: midY))
                        }
                        .stroke(Color.white.opacity(0.24), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))

                        if samples.count >= 2 && w > 0 && h > 0 {
                            ForEach(1..<samples.count, id: \.self) { idx in
                                let s0 = samples[idx - 1]
                                let s1 = samples[idx]
                                let x0 = w * CGFloat(idx - 1) / CGFloat(samples.count - 1)
                                let x1 = w * CGFloat(idx) / CGFloat(samples.count - 1)
                                let p0 = CGPoint(x: x0, y: yForWatts(s0.watts, midY: midY))
                                let p1 = CGPoint(x: x1, y: yForWatts(s1.watts, midY: midY))

                                if (s0.watts > 0 && s1.watts < 0) || (s0.watts < 0 && s1.watts > 0) {
                                    let t = abs(s0.watts) / (abs(s0.watts) + abs(s1.watts))
                                    let crossX = x0 + (x1 - x0) * CGFloat(t)
                                    let crossPt = CGPoint(x: crossX, y: midY)
                                    let c0 = colorForSample(s0)
                                    let c1 = colorForSample(s1)

                                    segmentFillPath(pStart: p0, pEnd: crossPt, midY: midY)
                                        .fill(c0.opacity(0.28))
                                    segmentLinePath(pStart: p0, pEnd: crossPt)
                                        .stroke(c0, style: StrokeStyle(lineWidth: 2, lineCap: .round))

                                    segmentFillPath(pStart: crossPt, pEnd: p1, midY: midY)
                                        .fill(c1.opacity(0.28))
                                    segmentLinePath(pStart: crossPt, pEnd: p1)
                                        .stroke(c1, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                } else {
                                    let segColor = colorForPair(s0, s1)
                                    segmentFillPath(pStart: p0, pEnd: p1, midY: midY)
                                        .fill(segColor.opacity(0.26))
                                    segmentLinePath(pStart: p0, pEnd: p1)
                                        .stroke(segColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                }
                            }
                        } else {
                            Text("Đang ghi dữ liệu...")
                                .font(.system(size: 10))
                                .foregroundColor(.gray)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                }
                .frame(height: 74)
            }
        }
        .padding(9)
        .background(Color(hex: "#141B2D"))
        .cornerRadius(10)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.gray)
        }
    }

    private func yForWatts(_ watts: Double, midY: CGFloat) -> CGFloat {
        let clamped = min(max(watts / axisMax, -1.0), 1.0)
        return midY * (1.0 - CGFloat(clamped))
    }

    private func colorForSample(_ s: BatteryPowerSample) -> Color {
        switch s.state {
        case "charging": return .green
        case "discharging": return .yellow
        default: return .cyan
        }
    }

    private func colorForPair(_ s0: BatteryPowerSample, _ s1: BatteryPowerSample) -> Color {
        if s1.state == "charging" || s0.state == "charging" {
            return (s0.watts > 0 || s1.watts > 0 || s1.state == "charging") ? .green : .cyan
        }
        if s1.state == "discharging" || s0.state == "discharging" {
            return (s0.watts < 0 || s1.watts < 0 || s1.state == "discharging") ? .yellow : .cyan
        }
        return .cyan
    }

    private func segmentFillPath(pStart: CGPoint, pEnd: CGPoint, midY: CGFloat) -> Path {
        Path { p in
            p.move(to: CGPoint(x: pStart.x, y: midY))
            p.addLine(to: pStart)
            p.addLine(to: pEnd)
            p.addLine(to: CGPoint(x: pEnd.x, y: midY))
            p.closeSubpath()
        }
    }

    private func segmentLinePath(pStart: CGPoint, pEnd: CGPoint) -> Path {
        Path { p in
            p.move(to: pStart)
            p.addLine(to: pEnd)
        }
    }
}
