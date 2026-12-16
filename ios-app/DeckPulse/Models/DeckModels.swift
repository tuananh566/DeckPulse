import Foundation
import SwiftUI

struct PcTelemetry: Codable {
    var cpuLoad: Double = 0
    var cpuTemp: Double = 0
    var gpuLoad: Double = 0
    var gpuTemp: Double = 0
    var ramUsedGb: Double = 0
    var ramTotalGb: Double = 0
    var diskFreeGb: Double = 0
    var diskTotalGb: Double = 0
    var batteryPercent: Int = 0
    var isCharging: Bool = false
    var powerWatts: Double = 0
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
}
