import Combine
import Foundation
import SwiftUI
import UIKit

@MainActor
final class DeviceBatteryMonitor: ObservableObject {
    @Published var levelPercent: Int = 100
    @Published var state: UIDevice.BatteryState = .unknown
    @Published var isLowPowerMode: Bool = false

    private var observers: [NSObjectProtocol] = []

    var isCharging: Bool {
        state == .charging || state == .full
    }

    var stateLabel: String {
        switch state {
        case .charging: return "Đang sạc"
        case .full: return "Pin đầy"
        case .unplugged: return "Đang xả"
        default: return "Không rõ"
        }
    }

    var accentColor: Color {
        switch state {
        case .charging: return .green
        case .full: return .cyan
        default: return levelPercent <= 20 ? .red : .yellow
        }
    }

    var batteryIcon: String {
        if isCharging {
            return "battery.100.bolt"
        }
        return levelPercent <= 25 ? "battery.25" : "battery.75"
    }

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refresh()

        let nc = NotificationCenter.default
        let obs1 = nc.addObserver(forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        let obs2 = nc.addObserver(forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        let obs3 = nc.addObserver(forName: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        observers = [obs1, obs2, obs3]
    }

    deinit {
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func refresh() {
        let raw = UIDevice.current.batteryLevel
        if raw >= 0 {
            levelPercent = min(max(Int((raw * 100).rounded()), 0), 100)
        }
        state = UIDevice.current.batteryState
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
