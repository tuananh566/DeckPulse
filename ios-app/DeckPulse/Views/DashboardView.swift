import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject var client: DeckSocketClient

    @StateObject private var powerSaver = PowerSaverManager()
    @StateObject private var deviceBattery = DeviceBatteryMonitor()

    @State private var activeSlideIndex: Int = 0 // 0 = Thông số, 1+ = Stream Deck slides
    @State private var leftCardTab: Int = 0      // 0 = Media, 1 = G-Helper + ATK Mouse
    @State private var showPairingSheet = false
    @State private var showMixerSheet = false
    @State private var activeDetail: StatusDetailKind? = nil

    var body: some View {
        ZStack {
            if powerSaver.isStandByMode {
                StandByClockMediaView(powerSaver: powerSaver) {
                    showMixerSheet = true
                }
                .environmentObject(client)
                .transition(.opacity)
            } else {
                ZStack {
                    WallpaperBackgroundView(
                        image: client.effectiveMainWallpaper,
                        fallbackColor: Color(hex: "#090D16"),
                        scaleMode: client.effectiveMainScaleMode,
                        dimOpacity: client.wallpaperConfig.dimOpacity,
                        blurRadius: client.wallpaperConfig.blurRadius
                    )

                    VStack(spacing: 8) {
                        topStatusBar
                        HStack(spacing: 10) {
                            unifiedLeftCard
                                .frame(width: 245)
                            rightDeckArea
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }

                if let detail = activeDetail {
                    StatusDetailPopup(deviceBattery: deviceBattery, kind: detail) {
                        withAnimation(.easeIn(duration: 0.14)) {
                            activeDetail = nil
                        }
                    }
                    .environmentObject(client)
                    .transition(.opacity)
                }
            }

            if powerSaver.isDimmed {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            powerSaver.handleDimmedWakeTap()
                        }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: powerSaver.isStandByMode)
        .onAppear {
            powerSaver.attachWindowTouchMonitor()
            syncPowerSaverFromConfig(client.wallpaperConfig)
            if client.pairingConfig == nil {
                showPairingSheet = true
            }
            clampSlideIndex()
        }
        .onChange(of: client.wallpaperConfig) { cfg in
            syncPowerSaverFromConfig(cfg)
        }
        .onChange(of: deckSlides.count) { _ in
            clampSlideIndex()
        }
        .onChange(of: powerSaver.isStandByMode) { isStandBy in
            client.setPowerMode(eco: isStandBy)
        }
        .sheet(isPresented: $showPairingSheet) {
            PairingSheet()
                .environmentObject(client)
        }
        .sheet(isPresented: $showMixerSheet) {
            VolumeMixerSheet()
                .environmentObject(client)
        }
    }

    // MARK: - Top Status Bar (StandBy + Always-Visible iPhone & Mouse Battery; PC stats hidden on Overview slide)

    private var topStatusBar: some View {
        HStack(spacing: 4) {
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    powerSaver.enterStandBy(manual: true)
                }
            }) {
                Text("StandBy")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(accentColor)
                    .padding(.vertical, 5)
                    .frame(width: 94)
                    .background(pillSurfaceColor)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(accentColor.opacity(0.38), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())

            Spacer(minLength: 4)

            if activeSlideIndex > 0 {
                let gpuLoad = client.activeGpu?.load ?? client.pcTelemetry.gpuLoad
                let gpuTemp = client.activeGpu?.temp ?? client.pcTelemetry.gpuTemp

                statusPill(
                    kind: .cpu,
                    icon: "cpu",
                    title: "CPU",
                    value: "\(Int(client.pcTelemetry.cpuLoad))% \(Int(client.pcTelemetry.cpuTemp))°",
                    accent: .cyan
                )
                statusPill(
                    kind: .gpu,
                    icon: "rectangle.3.group",
                    title: "GPU",
                    value: "\(Int(gpuLoad))% \(Int(gpuTemp))°",
                    accent: .purple
                )
                statusPill(
                    kind: .ram,
                    icon: "memorychip",
                    title: "RAM",
                    value: String(format: "%.1f/%.0fG", client.pcTelemetry.ramUsedGb, client.pcTelemetry.ramTotalGb),
                    accent: .green
                )
                statusPill(
                    kind: .disk,
                    icon: "internaldrive",
                    title: "Disk",
                    value: String(format: "%.0fG", client.pcTelemetry.diskFreeGb),
                    accent: .blue
                )

                // Combined [Pin Laptop + Pin iPhone] pill
                combinedLaptopIphoneBatteryPill

                // Separate [Pin Chuột] pill
                compactBatteryPill(
                    icon: "magicmouse.fill",
                    isCharging: client.mouse.isCharging,
                    value: client.mouse.connected ? "\(client.mouse.batteryPercent)%" : "--",
                    accent: mousePillAccent
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        leftCardTab = 1
                    }
                }
            }
        }
        .frame(height: 32)
    }

    private var combinedLaptopIphoneBatteryPill: some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.16)) {
                activeDetail = .battery
            }
        }) {
            HStack(spacing: 4) {
                HStack(spacing: 2.5) {
                    Image(systemName: batteryPillIcon)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(batteryPillAccent)
                    Text("\(client.pcTelemetry.batteryPercent)%")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }

                Text("·")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.gray)

                HStack(spacing: 2.5) {
                    Image(systemName: "iphone")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(deviceBattery.accentColor)
                    if deviceBattery.isCharging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(.green)
                    }
                    Text("\(deviceBattery.levelPercent)%")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(cardSurfaceColor)
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(activeDetail == .battery ? batteryPillAccent.opacity(0.8) : cardBorderColor, lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .layoutPriority(1)
    }

    private var batteryPillIcon: String {
        switch client.pcTelemetry.batteryState {
        case "charging": return "battery.100.bolt"
        case "plugged_in": return "bolt.fill"
        default: return "battery.75"
        }
    }

    private var batteryPillAccent: Color {
        switch client.pcTelemetry.batteryState {
        case "charging": return .green
        case "plugged_in": return .cyan
        default: return .yellow
        }
    }

    private var mousePillAccent: Color {
        guard client.mouse.connected else { return .gray }
        if client.mouse.isCharging { return .green }
        return client.mouse.batteryPercent <= 20 ? .red : .green
    }

    private func statusPill(kind: StatusDetailKind, icon: String, title: String, value: String, accent: Color) -> some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.16)) {
                activeDetail = kind
            }
        }) {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(accent)
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundColor(.gray)
                }
                Text(value)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(cardSurfaceColor)
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(activeDetail == kind ? accent.opacity(0.8) : cardBorderColor, lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .layoutPriority(1)
    }

    private func compactBatteryPill(
        icon: String,
        isCharging: Bool,
        value: String,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(accent)
                if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundColor(.green)
                }
                Text(value)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(cardSurfaceColor)
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(cardBorderColor, lineWidth: 1)
            )
        }
        .buttonStyle(PlainButtonStyle())
        .layoutPriority(1)
    }

    // MARK: - Unified Left Card (2 Swipeable Pages: Media · G-Helper + ATK Mouse)

    private var unifiedLeftCard: some View {
        VStack(spacing: 8) {
            TabView(selection: $leftCardTab) {
                mediaPlayerSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .tag(0)
                combinedHardwareSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .tag(1)
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))

            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { idx in
                    let active = idx == leftCardTab
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            leftCardTab = idx
                        }
                    }) {
                        if active {
                            Capsule()
                                .fill(accentColor)
                                .frame(width: 16, height: 5)
                        } else {
                            Circle()
                                .fill(Color.white.opacity(0.28))
                                .frame(width: 5, height: 5)
                        }
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
            .frame(height: 10)
        }
        .padding(11)
        .background(cardSurfaceColor)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(cardBorderColor, lineWidth: 1)
        )
    }

    private var combinedHardwareSection: some View {
        VStack(spacing: 8) {
            ghelperSection
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)

            Rectangle()
                .fill(Color.white.opacity(0.10))
                .frame(height: 1)

            atkMouseSection
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        }
        .padding(.vertical, 2)
    }

    private var mediaPlayerSection: some View {
        VStack(spacing: 8) {
            HStack {
                Text("Đang phát trên PC")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.gray)
                Spacer()
            }

            HStack(spacing: 10) {
                albumArtView
                    .frame(width: 60, height: 60)
                    .cornerRadius(9)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(client.mediaState.title.isEmpty ? "Không có nhạc đang phát" : client.mediaState.title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(2)
                    Text(client.mediaState.artist.isEmpty ? "Windows Media" : client.mediaState.artist)
                        .font(.system(size: 11.5))
                        .foregroundColor(.gray)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 2)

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

            Spacer(minLength: 2)

            HStack(spacing: 24) {
                Button(action: { client.sendMediaControl(command: "prev") }) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 17))
                }
                Button(action: { client.sendMediaControl(command: "play_pause") }) {
                    Image(systemName: client.mediaState.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(accentColor)
                }
                Button(action: { client.sendMediaControl(command: "next") }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 17))
                }
            }
            .foregroundColor(.white)
            .buttonStyle(PlainButtonStyle())

            Spacer(minLength: 2)

            HStack(spacing: 6) {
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
                    accentColor: .white,
                    onEditingStarted: { client.beginAudioDrag(target: "master") },
                    onDragChanged: { client.updateAudioDrag(target: "master", volume: $0) },
                    onCommitVolume: { client.commitAudioDrag(target: "master", volume: $0) }
                )

                Button(action: { showMixerSheet = true }) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(accentColor)
                        .padding(6)
                        .background(Color.white.opacity(0.08))
                        .cornerRadius(6)
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.vertical, 2)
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
                    .font(.system(size: 22))
                    .foregroundColor(accentColor)
            }
        }
    }

    private var ghelperSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Circle()
                    .fill(client.ghelper.running ? Color.green : Color.red)
                    .frame(width: 7, height: 7)
                Text(client.ghelper.running ? "G-Helper đang chạy" : "G-Helper chưa mở")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                Spacer()
            }

            Text("Chế độ hiệu năng")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.gray)

            HStack(spacing: 5) {
                ForEach(["Silent", "Balanced", "Turbo"], id: \.self) { mode in
                    let active = client.ghelper.performanceMode.caseInsensitiveCompare(mode) == .orderedSame
                    Button(action: {
                        client.ghelper.performanceMode = mode
                        client.setGHelper(performanceMode: mode, chargeLimit: nil)
                    }) {
                        Text(mode)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(active ? accentForegroundColor : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(active ? accentColor : pillSurfaceColor)
                            .cornerRadius(7)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }

            Text("Giới hạn sạc pin: \(client.ghelper.chargeLimit)%")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.gray)

            HStack(spacing: 5) {
                ForEach([60, 80, 100], id: \.self) { limit in
                    let active = client.ghelper.chargeLimit == limit
                    Button(action: {
                        client.ghelper.chargeLimit = limit
                        client.setGHelper(performanceMode: nil, chargeLimit: limit)
                    }) {
                        Text("\(limit)%")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(active ? .black : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(active ? Color.green : pillSurfaceColor)
                            .cornerRadius(7)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
    }

    private var atkMouseSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(client.mouse.name)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Spacer()
                Text(client.mouse.connectionMode)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.cyan)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.cyan.opacity(0.15))
                    .cornerRadius(5)
            }

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: client.mouse.isCharging ? "battery.100.bolt" : "battery.75")
                        .font(.system(size: 12))
                        .foregroundColor(client.mouse.batteryPercent <= 20 ? .red : .green)
                    Text(client.mouse.connected ? "\(client.mouse.batteryPercent)%" : "--")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                }

                Spacer()

                Text("\(String(client.mouse.pollingRateHz)) Hz")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.orange)

                Text(client.mouse.isSleeping ? "Sleep" : (client.mouse.connected ? "Active" : "Offline"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(client.mouse.connected ? .green : .gray)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(pillSurfaceColor)
            .cornerRadius(7)

            Text("DPI hiện tại: \(String(client.mouse.dpi))")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.gray)

            HStack(spacing: 5) {
                ForEach(Array(client.mouse.dpiStages.enumerated()), id: \.offset) { index, dpiVal in
                    let active = client.mouse.dpi == dpiVal || client.mouse.dpiStage == index
                    Button(action: {
                        client.mouse.dpiStage = index
                        client.mouse.dpi = dpiVal
                        client.setMouseDpi(stage: index, dpi: dpiVal)
                    }) {
                        Text(String(dpiVal))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundColor(active ? .black : .white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(active ? Color.orange : pillSurfaceColor)
                            .cornerRadius(7)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
    }

    // MARK: - Right Panel (Slide 0: Thông số · Slides 1+: Auto-Paginated Stream Deck)

    private var colCount: Int { max(client.deckConfig.columns, 3) }
    private var rowCount: Int { max(client.deckConfig.rows, 2) }

    private var deckSlides: [DeckSlide] {
        let perPage = colCount * rowCount
        var result: [DeckSlide] = []

        if client.deckConfig.pages.isEmpty {
            result.append(DeckSlide(
                id: "fallback-0",
                pageId: "__fallback__",
                pageName: "Chính",
                subPageIndex: 0,
                subPageCount: 1,
                items: [.pcConnection]
            ))
            return result
        }

        for (pageIdx, page) in client.deckConfig.pages.enumerated() {
            let sorted = page.buttons.sorted(by: { $0.index < $1.index })
            var pageItems: [DeckTileItem] = sorted.map { .button($0) }
            if pageIdx == 0 {
                pageItems.insert(.pcConnection, at: 0)
            }

            if pageItems.isEmpty {
                result.append(DeckSlide(
                    id: "\(page.id)-0",
                    pageId: page.id,
                    pageName: page.name,
                    subPageIndex: 0,
                    subPageCount: 1,
                    items: []
                ))
                continue
            }

            let chunks = stride(from: 0, to: pageItems.count, by: perPage).map {
                Array(pageItems[$0..<min($0 + perPage, pageItems.count)])
            }
            for (subIdx, chunk) in chunks.enumerated() {
                result.append(DeckSlide(
                    id: "\(page.id)-\(subIdx)",
                    pageId: page.id,
                    pageName: page.name,
                    subPageIndex: subIdx,
                    subPageCount: chunks.count,
                    items: chunk
                ))
            }
        }
        return result
    }

    private var currentDeckSlide: DeckSlide? {
        guard activeSlideIndex > 0 else { return nil }
        let idx = activeSlideIndex - 1
        guard idx >= 0, idx < deckSlides.count else { return nil }
        return deckSlides[idx]
    }

    private var rightDeckArea: some View {
        let totalSlides = 1 + deckSlides.count

        return VStack(spacing: 7) {
            // Page tabs: Thông số (Slide 0) + Stream Deck pages (Slides 1+)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            activeSlideIndex = 0
                        }
                    }) {
                        let isOverviewSelected = activeSlideIndex == 0
                        Text("Thông số")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(isOverviewSelected ? accentForegroundColor : .white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(isOverviewSelected ? accentColor : pillSurfaceColor)
                            .cornerRadius(8)
                    }

                    ForEach(client.deckConfig.pages) { page in
                        let isSelected = currentDeckSlide?.pageId == page.id
                        let subLabel: String = {
                            if isSelected, let cur = currentDeckSlide, cur.subPageCount > 1 {
                                return "\(page.name) · \(cur.subPageIndex + 1)/\(cur.subPageCount)"
                            }
                            return page.name
                        }()
                        Button(action: {
                            if let targetIdx = deckSlides.firstIndex(where: { $0.pageId == page.id }) {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    activeSlideIndex = targetIdx + 1
                                }
                            }
                        }) {
                            Text(subLabel)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(isSelected ? accentForegroundColor : .white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 5)
                                .background(isSelected ? accentColor : pillSurfaceColor)
                                .cornerRadius(8)
                        }
                    }
                }
            }
            .frame(height: 28)

            // Swipeable Slides: Slide 0 (Overview) + Slides 1+ (Stream Deck Grids)
            let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 7), count: colCount)
            let spacingY: CGFloat = 7

            GeometryReader { geo in
                let tileHeight = max(60, (geo.size.height - CGFloat(rowCount - 1) * spacingY) / CGFloat(rowCount))
                let glassOpacity = min(0.92, max(0.42, cardBgOpacity + 0.18))

                TabView(selection: $activeSlideIndex) {
                    TelemetryOverviewGridView(
                        deviceBattery: deviceBattery,
                        surfaceColor: surfaceBaseColor,
                        tileColor: tileBaseColor,
                        accentColor: accentColor,
                        borderColor: cardBorderColor,
                        tileGlassOpacity: glassOpacity,
                        hasWallpaper: hasMainWallpaper,
                        onSelectDetail: { detailKind in
                            withAnimation(.easeOut(duration: 0.16)) {
                                activeDetail = detailKind
                            }
                        },
                        onSelectMouse: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                leftCardTab = 1
                            }
                        }
                    )
                    .padding(.horizontal, 1)
                    .tag(0)

                    ForEach(Array(deckSlides.enumerated()), id: \.element.id) { idx, slide in
                        LazyVGrid(columns: gridColumns, spacing: spacingY) {
                            ForEach(slide.items) { item in
                                switch item {
                                case .pcConnection:
                                    PcConnectionTileButton(
                                        pcName: client.status.label,
                                        isConnected: client.status.isConnected,
                                        tileHeight: tileHeight,
                                        hasWallpaper: hasMainWallpaper,
                                        adaptiveSurface: isAdaptiveActive ? surfaceBaseColor : nil,
                                        adaptiveTile: isAdaptiveActive ? tileBaseColor : nil,
                                        adaptiveAccent: isAdaptiveActive ? accentColor : nil,
                                        tileGlassOpacity: glassOpacity
                                    ) {
                                        let generator = UIImpactFeedbackGenerator(style: .medium)
                                        generator.impactOccurred()
                                        showPairingSheet = true
                                    }
                                case .button(let btn):
                                    DeckTileButton(
                                        button: btn,
                                        tileHeight: tileHeight,
                                        hasWallpaper: hasMainWallpaper,
                                        adaptiveSurface: isAdaptiveActive ? surfaceBaseColor : nil,
                                        adaptiveTile: isAdaptiveActive ? tileBaseColor : nil,
                                        adaptiveAccent: isAdaptiveActive ? accentColor : nil,
                                        tileGlassOpacity: glassOpacity
                                    ) {
                                        let generator = UIImpactFeedbackGenerator(style: .medium)
                                        generator.impactOccurred()
                                        client.pressDeckButton(pageId: slide.pageId, buttonId: btn.id)
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 1)
                        .tag(idx + 1)
                    }
                }
                .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            }

            // Page dots indicator
            if totalSlides > 1 {
                HStack(spacing: 6) {
                    ForEach(0..<totalSlides, id: \.self) { idx in
                        let active = idx == activeSlideIndex
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                activeSlideIndex = idx
                            }
                        }) {
                            if active {
                                Capsule()
                                    .fill(accentColor)
                                    .frame(width: 16, height: 5)
                            } else {
                                Circle()
                                    .fill(Color.white.opacity(0.28))
                                    .frame(width: 5, height: 5)
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
                .frame(height: 10)
            }
        }
        .padding(10)
        .background(cardSurfaceColor)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(cardBorderColor, lineWidth: 1)
        )
    }

    private var hasMainWallpaper: Bool {
        client.effectiveMainWallpaper != nil
    }

    private var isAdaptiveActive: Bool {
        hasMainWallpaper &&
        client.wallpaperConfig.adaptiveThemeEnabled &&
        client.wallpaperConfig.mainAccentHex != nil
    }

    private var surfaceBaseColor: Color {
        isAdaptiveActive ? Color(hex: client.wallpaperConfig.mainSurfaceHex ?? "#141B2D") : Color(hex: "#141B2D")
    }

    private var tileBaseColor: Color {
        isAdaptiveActive ? Color(hex: client.wallpaperConfig.mainTileHex ?? "#1E293B") : Color(hex: "#1E293B")
    }

    private var accentColor: Color {
        isAdaptiveActive ? Color(hex: client.wallpaperConfig.mainAccentHex ?? "#38BDF8") : Color.cyan
    }

    private var accentForegroundColor: Color {
        isAdaptiveActive ? Color.contrastingForeground(forHex: client.wallpaperConfig.mainAccentHex ?? "#38BDF8") : Color.black
    }

    private var cardBgOpacity: Double {
        hasMainWallpaper ? min(max(0.10, client.wallpaperConfig.cardOpacity), 0.95) : 1.0
    }

    private var cardSurfaceColor: Color {
        surfaceBaseColor.opacity(cardBgOpacity)
    }

    private var pillSurfaceColor: Color {
        tileBaseColor.opacity(hasMainWallpaper ? max(0.35, cardBgOpacity) : 1.0)
    }

    private var cardBorderColor: Color {
        isAdaptiveActive
            ? accentColor.opacity(0.24)
            : Color.white.opacity(hasMainWallpaper ? 0.14 : 0.06)
    }

    private func syncPowerSaverFromConfig(_ cfg: WallpaperConfigMessage) {
        powerSaver.applyRemoteSettings(
            autoStandByEnabled: cfg.autoStandByEnabled,
            standBySeconds: cfg.autoStandBySeconds,
            autoDimEnabled: cfg.autoDimEnabled,
            dimMinutes: cfg.autoDimMinutes
        )
    }

    private func clampSlideIndex() {
        let maxSlide = deckSlides.count
        if activeSlideIndex < 0 {
            activeSlideIndex = 0
        } else if activeSlideIndex > maxSlide {
            activeSlideIndex = maxSlide
        }
    }
}

private enum DeckTileItem: Identifiable, Equatable {
    case pcConnection
    case button(DeckButton)

    var id: String {
        switch self {
        case .pcConnection: return "__pc_connection__"
        case .button(let b): return b.id
        }
    }
}

private struct DeckSlide: Identifiable, Equatable {
    let id: String
    let pageId: String
    let pageName: String
    let subPageIndex: Int
    let subPageCount: Int
    let items: [DeckTileItem]
}

private struct PcConnectionTileButton: View {
    let pcName: String
    let isConnected: Bool
    let tileHeight: CGFloat
    let hasWallpaper: Bool
    let adaptiveSurface: Color?
    let adaptiveTile: Color?
    let adaptiveAccent: Color?
    let tileGlassOpacity: Double
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.12)) { isPressed = true }
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.easeIn(duration: 0.12)) { isPressed = false }
            }
        }) {
            let useUniformGlass = adaptiveTile != nil && adaptiveSurface != nil
            let iconTint: Color = useUniformGlass ? (adaptiveAccent ?? .cyan) : (isConnected ? .green : .orange)

            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "laptopcomputer")
                        .font(.system(size: min(tileHeight * 0.28, 22), weight: .semibold))
                        .foregroundColor(iconTint)

                    Circle()
                        .fill(isConnected ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)
                        .offset(x: 4, y: -2)
                }

                Text(pcName)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .padding(.horizontal, 4)
            .background(
                LinearGradient(
                    gradient: Gradient(colors: tileColors()),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        useUniformGlass
                            ? (adaptiveAccent ?? Color.white).opacity(0.35)
                            : (isConnected ? Color.green.opacity(0.45) : Color.orange.opacity(0.55)),
                        lineWidth: 1
                    )
            )
            .scaleEffect(isPressed ? 0.93 : 1.0)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func tileColors() -> [Color] {
        if let adaptiveTile, let adaptiveSurface {
            return [
                adaptiveTile.opacity(tileGlassOpacity),
                adaptiveSurface.opacity(min(0.92, tileGlassOpacity + 0.10))
            ]
        }
        return [
            Color(hex: "#1E293B").opacity(hasWallpaper ? 0.86 : 0.96),
            Color(hex: "#0F172A").opacity(hasWallpaper ? 0.84 : 0.96)
        ]
    }
}

private struct DeckTileButton: View {
    let button: DeckButton
    let tileHeight: CGFloat
    let hasWallpaper: Bool
    let adaptiveSurface: Color?
    let adaptiveTile: Color?
    let adaptiveAccent: Color?
    let tileGlassOpacity: Double
    let action: () -> Void

    @State private var isPressed = false

    var body: some View {
        Button(action: {
            withAnimation(.easeOut(duration: 0.12)) { isPressed = true }
            action()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                withAnimation(.easeIn(duration: 0.12)) { isPressed = false }
            }
        }) {
            let baseColor = Color(hex: button.colorHex)
            let uiImg = DeckIconCache.image(forBase64: button.iconImageBase64)
            let hasAppIcon = uiImg != nil
            let useUniformGlass = adaptiveTile != nil && adaptiveSurface != nil
            let symbolColor: Color = useUniformGlass ? (adaptiveAccent ?? .white) : .white

            VStack(spacing: 5) {
                if let uiImg {
                    Image(uiImage: uiImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: min(tileHeight * 0.48, 36), height: min(tileHeight * 0.48, 36))
                        .cornerRadius(7)
                } else {
                    Image(systemName: button.icon.isEmpty ? "bolt.fill" : button.icon)
                        .font(.system(size: min(tileHeight * 0.28, 22), weight: .semibold))
                        .foregroundColor(symbolColor)
                }

                Text(button.label)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .padding(.horizontal, 4)
            .background(
                LinearGradient(
                    gradient: Gradient(colors: tileGradientColors(
                        baseColor: baseColor,
                        hasAppIcon: hasAppIcon
                    )),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        useUniformGlass
                            ? (adaptiveAccent ?? Color.white).opacity(0.30)
                            : Color.white.opacity(0.22),
                        lineWidth: 1
                    )
            )
            .scaleEffect(isPressed ? 0.93 : 1.0)
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func tileGradientColors(baseColor: Color, hasAppIcon: Bool) -> [Color] {
        if let adaptiveTile, let adaptiveSurface {
            return [
                adaptiveTile.opacity(tileGlassOpacity),
                adaptiveSurface.opacity(min(0.92, tileGlassOpacity + 0.10))
            ]
        }
        return hasAppIcon
            ? [baseColor.opacity(hasWallpaper ? 0.84 : 0.85), Color(hex: "#0F172A").opacity(hasWallpaper ? 0.82 : 0.92)]
            : [baseColor.opacity(hasWallpaper ? 0.88 : 0.95), baseColor.opacity(hasWallpaper ? 0.58 : 0.65)]
    }
}
