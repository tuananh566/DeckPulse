import Foundation
import SwiftUI

struct ProcessUsageItem: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String = ""
    var cpuPercent: Double = 0
    var ramMb: Double = 0
}

struct DiskDriveItem: Codable, Identifiable, Equatable {
    var id: String { name }
    var name: String = ""
    var label: String = ""
    var usedGb: Double = 0
    var freeGb: Double = 0
    var totalGb: Double = 0
    var tempC: Double? = nil
}

struct SsdTempItem: Codable, Identifiable, Equatable {
    var id: String = ""
    var name: String = ""
    var tempC: Double = 0
}

struct GpuTelemetryItem: Codable, Identifiable, Equatable {
    var id: String = ""
    var name: String = ""
    var shortName: String = ""
    var isDiscrete: Bool = false
    var load: Double = 0
    var temp: Double = 0
    var hotSpotTemp: Double? = nil
    var coreClockMhz: Double = 0
    var memoryClockMhz: Double = 0
    var powerWatts: Double = 0
    var vramUsedGb: Double = 0
    var vramTotalGb: Double = 0
    var fanRpm: Int = 0
}

struct BatteryPowerSample: Equatable {
    var watts: Double
    var state: String
}

struct PcTelemetry: Codable {
    var cpuLoad: Double = 0
    var cpuTemp: Double = 0
    var cpuName: String = ""
    var cpuClockGhz: Double = 0
    var cpuPowerWatts: Double = 0
    var cpuCoreLoads: [Double] = []
    var topCpuProcesses: [ProcessUsageItem] = []

    var gpuLoad: Double = 0
    var gpuTemp: Double = 0
    var gpuName: String = ""
    var gpuCoreClockMhz: Double = 0
    var gpuMemoryClockMhz: Double = 0
    var gpuPowerWatts: Double = 0
    var gpuVramUsedGb: Double = 0
    var gpuVramTotalGb: Double = 0
    var gpuFanRpm: Int = 0
    var gpus: [GpuTelemetryItem] = []

    var ramUsedGb: Double = 0
    var ramAvailableGb: Double = 0
    var ramTotalGb: Double = 0
    var topRamProcesses: [ProcessUsageItem] = []

    var diskFreeGb: Double = 0
    var diskTotalGb: Double = 0
    var ssdMaxTempC: Double? = nil
    var drives: [DiskDriveItem] = []
    var ssds: [SsdTempItem] = []

    var batteryPercent: Int = 0
    var isCharging: Bool = false
    var isPluggedIn: Bool = false
    var batteryState: String = "discharging"
    var powerWatts: Double = 0
    var batteryHealthPercent: Int? = nil
    var batteryVoltageV: Double? = nil
    var batteryRemainingMinutes: Int? = nil

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        cpuLoad = try c.decodeIfPresent(Double.self, forKey: .cpuLoad) ?? 0
        cpuTemp = try c.decodeIfPresent(Double.self, forKey: .cpuTemp) ?? 0
        cpuName = try c.decodeIfPresent(String.self, forKey: .cpuName) ?? ""
        cpuClockGhz = try c.decodeIfPresent(Double.self, forKey: .cpuClockGhz) ?? 0
        cpuPowerWatts = try c.decodeIfPresent(Double.self, forKey: .cpuPowerWatts) ?? 0
        cpuCoreLoads = try c.decodeIfPresent([Double].self, forKey: .cpuCoreLoads) ?? []
        topCpuProcesses = try c.decodeIfPresent([ProcessUsageItem].self, forKey: .topCpuProcesses) ?? []

        gpuLoad = try c.decodeIfPresent(Double.self, forKey: .gpuLoad) ?? 0
        gpuTemp = try c.decodeIfPresent(Double.self, forKey: .gpuTemp) ?? 0
        gpuName = try c.decodeIfPresent(String.self, forKey: .gpuName) ?? ""
        gpuCoreClockMhz = try c.decodeIfPresent(Double.self, forKey: .gpuCoreClockMhz) ?? 0
        gpuMemoryClockMhz = try c.decodeIfPresent(Double.self, forKey: .gpuMemoryClockMhz) ?? 0
        gpuPowerWatts = try c.decodeIfPresent(Double.self, forKey: .gpuPowerWatts) ?? 0
        gpuVramUsedGb = try c.decodeIfPresent(Double.self, forKey: .gpuVramUsedGb) ?? 0
        gpuVramTotalGb = try c.decodeIfPresent(Double.self, forKey: .gpuVramTotalGb) ?? 0
        gpuFanRpm = try c.decodeIfPresent(Int.self, forKey: .gpuFanRpm) ?? 0
        gpus = try c.decodeIfPresent([GpuTelemetryItem].self, forKey: .gpus) ?? []

        ramUsedGb = try c.decodeIfPresent(Double.self, forKey: .ramUsedGb) ?? 0
        ramAvailableGb = try c.decodeIfPresent(Double.self, forKey: .ramAvailableGb) ?? 0
        ramTotalGb = try c.decodeIfPresent(Double.self, forKey: .ramTotalGb) ?? 0
        topRamProcesses = try c.decodeIfPresent([ProcessUsageItem].self, forKey: .topRamProcesses) ?? []

        diskFreeGb = try c.decodeIfPresent(Double.self, forKey: .diskFreeGb) ?? 0
        diskTotalGb = try c.decodeIfPresent(Double.self, forKey: .diskTotalGb) ?? 0
        ssdMaxTempC = try c.decodeIfPresent(Double.self, forKey: .ssdMaxTempC)
        drives = try c.decodeIfPresent([DiskDriveItem].self, forKey: .drives) ?? []
        ssds = try c.decodeIfPresent([SsdTempItem].self, forKey: .ssds) ?? []

        batteryPercent = try c.decodeIfPresent(Int.self, forKey: .batteryPercent) ?? 0
        isCharging = try c.decodeIfPresent(Bool.self, forKey: .isCharging) ?? false
        isPluggedIn = try c.decodeIfPresent(Bool.self, forKey: .isPluggedIn) ?? false
        batteryState = try c.decodeIfPresent(String.self, forKey: .batteryState) ?? (isCharging ? "charging" : "discharging")
        powerWatts = try c.decodeIfPresent(Double.self, forKey: .powerWatts) ?? 0
        batteryHealthPercent = try c.decodeIfPresent(Int.self, forKey: .batteryHealthPercent)
        batteryVoltageV = try c.decodeIfPresent(Double.self, forKey: .batteryVoltageV)
        batteryRemainingMinutes = try c.decodeIfPresent(Int.self, forKey: .batteryRemainingMinutes)
    }
}

struct GHelperState: Codable {
    var running: Bool = false
    var performanceMode: String = "Balanced"
    var chargeLimit: Int = 80
}

struct MouseState: Codable {
    var connected: Bool = false
    var name: String = "ATK Mouse"
    var batteryPercent: Int = 0
    var isCharging: Bool = false
    var connectionMode: String = "2.4GHz"
    var isSleeping: Bool = false
    var dpi: Int = 1600
    var dpiStage: Int = 2
    var dpiStages: [Int] = [800, 1600, 3200, 6400]
    var pollingRateHz: Int = 1000
    var source: String = "none"
}

struct TelemetryMessage: Codable {
    var type: String
    var pc: PcTelemetry
    var ghelper: GHelperState
    var mouse: MouseState
}

struct AudioSessionItem: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var volume: Float
    var muted: Bool
}

struct MediaStateMessage: Codable {
    var type: String = "media_state"
    var title: String = ""
    var artist: String = ""
    var appName: String = ""
    var isPlaying: Bool = false
    var positionSec: Double = 0
    var durationSec: Double = 0
    var albumArtBase64: String?
    var masterVolume: Float = 0.5
    var masterMuted: Bool = false
    var sessions: [AudioSessionItem] = []
}

struct DeckButton: Codable, Identifiable, Equatable {
    var id: String
    var index: Int
    var label: String
    var icon: String
    var iconImageBase64: String? = nil
    var colorHex: String
    var actionType: String
    var actionPayload: String
}

struct DeckPage: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var buttons: [DeckButton]
}

struct DeckConfigMessage: Codable {
    var type: String = "deck_config"
    var columns: Int = 5
    var rows: Int = 3
    var pages: [DeckPage] = []
}

struct WallpaperConfigMessage: Codable, Equatable {
    var type: String = "wallpaper_config"
    var mainHash: String? = nil
    var standbyHash: String? = nil
    var useSameForStandBy: Bool = true
    var mainScaleMode: String = "fill"
    var standbyScaleMode: String = "fill"
    var dimOpacity: Double = 0.25
    var cardOpacity: Double = 0.55
    var blurRadius: Double = 0.0
    var adaptiveThemeEnabled: Bool = true
    var mainSurfaceHex: String? = nil
    var mainTileHex: String? = nil
    var mainAccentHex: String? = nil
    var standbySurfaceHex: String? = nil
    var standbyTileHex: String? = nil
    var standbyAccentHex: String? = nil
    var autoStandByEnabled: Bool = true
    var autoStandBySeconds: Int = 60
    var autoDimEnabled: Bool = true
    var autoDimMinutes: Int = 5

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "wallpaper_config"
        mainHash = try c.decodeIfPresent(String.self, forKey: .mainHash)
        standbyHash = try c.decodeIfPresent(String.self, forKey: .standbyHash)
        useSameForStandBy = try c.decodeIfPresent(Bool.self, forKey: .useSameForStandBy) ?? true
        mainScaleMode = try c.decodeIfPresent(String.self, forKey: .mainScaleMode) ?? "fill"
        standbyScaleMode = try c.decodeIfPresent(String.self, forKey: .standbyScaleMode) ?? "fill"
        dimOpacity = try c.decodeIfPresent(Double.self, forKey: .dimOpacity) ?? 0.25
        cardOpacity = try c.decodeIfPresent(Double.self, forKey: .cardOpacity) ?? 0.55
        blurRadius = try c.decodeIfPresent(Double.self, forKey: .blurRadius) ?? 0.0
        adaptiveThemeEnabled = try c.decodeIfPresent(Bool.self, forKey: .adaptiveThemeEnabled) ?? true
        mainSurfaceHex = try c.decodeIfPresent(String.self, forKey: .mainSurfaceHex)
        mainTileHex = try c.decodeIfPresent(String.self, forKey: .mainTileHex)
        mainAccentHex = try c.decodeIfPresent(String.self, forKey: .mainAccentHex)
        standbySurfaceHex = try c.decodeIfPresent(String.self, forKey: .standbySurfaceHex)
        standbyTileHex = try c.decodeIfPresent(String.self, forKey: .standbyTileHex)
        standbyAccentHex = try c.decodeIfPresent(String.self, forKey: .standbyAccentHex)
        autoStandByEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoStandByEnabled) ?? true
        autoStandBySeconds = try c.decodeIfPresent(Int.self, forKey: .autoStandBySeconds) ?? 60
        autoDimEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoDimEnabled) ?? true
        autoDimMinutes = try c.decodeIfPresent(Int.self, forKey: .autoDimMinutes) ?? 5
    }
}

struct AuthResultMessage: Codable {
    var type: String
    var ok: Bool
    var pcName: String?
    var error: String?
}

struct MessageTypeEnvelope: Codable {
    var type: String
}

struct PairingConfig: Codable, Equatable {
    var hosts: [String]
    var port: Int
    var token: String
    var pcName: String
}

struct DiscoveredHost: Identifiable, Equatable {
    var id: String { "\(name)-\(host):\(port)" }
    var name: String
    var host: String
    var port: Int
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (37, 99, 235)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }

    static func contrastingForeground(forHex hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6 else { return .black }
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF)
        let g = Double((int >> 8) & 0xFF)
        let b = Double(int & 0xFF)
        let luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        return luminance > 0.58 ? .black : .white
    }
}
