import Combine
import Foundation
import UIKit

@MainActor
final class PowerSaverManager: ObservableObject {
    @Published var autoDimEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoDimEnabled, forKey: autoDimKey)
            if !autoDimEnabled {
                restoreBrightness()
            }
        }
    }

    @Published var autoStandByEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoStandByEnabled, forKey: autoStandByKey)
        }
    }

    enum StandByOrigin: Equatable {
        case none
        case automatic
        case manual
    }

    @Published var isDimmed: Bool = false
    @Published var isStandByMode: Bool = false
    @Published var standByOrigin: StandByOrigin = .none

    private let dimAfterSeconds: TimeInterval = 300
    private let standByAfterSeconds: TimeInterval = 60
    private let dimBrightness: CGFloat = 0.10

    private let autoDimKey = "deckpulse.power.autoDim.v1"
    private let autoStandByKey = "deckpulse.power.autoStandBy.v1"

    private var lastInteractionDate = Date()
    private var savedBrightness: CGFloat?
    private var idleTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        self.autoDimEnabled = UserDefaults.standard.object(forKey: autoDimKey) as? Bool ?? true
        self.autoStandByEnabled = UserDefaults.standard.object(forKey: autoStandByKey) as? Bool ?? true
        setupLifecycleObservers()
        startTimer()
    }

    deinit {
        idleTimer?.invalidate()
        for obs in observers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func registerUserActivity() {
        lastInteractionDate = Date()
        if isDimmed {
            restoreBrightness()
        }
    }

    func enterStandBy(manual: Bool = true) {
        lastInteractionDate = Date()
        standByOrigin = manual ? .manual : .automatic
        isStandByMode = true
    }

    func exitStandBy() {
        registerUserActivity()
        standByOrigin = .none
        isStandByMode = false
    }

    func handleDimmedWakeTap() {
        registerUserActivity()
    }

    func restoreBrightness() {
        if let saved = savedBrightness {
            UIScreen.main.brightness = saved
            savedBrightness = nil
        }
        isDimmed = false
    }

    private func startTimer() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateIdleState()
            }
        }
    }

    private func evaluateIdleState() {
        let elapsed = Date().timeIntervalSince(lastInteractionDate)

        if autoStandByEnabled && !isStandByMode && elapsed >= standByAfterSeconds {
            standByOrigin = .automatic
            isStandByMode = true
        }

        if autoDimEnabled && !isDimmed && elapsed >= dimAfterSeconds {
            let current = UIScreen.main.brightness
            if current > dimBrightness + 0.02 {
                savedBrightness = current
                UIScreen.main.brightness = dimBrightness
            }
            isDimmed = true
        }
    }

    private func setupLifecycleObservers() {
        let resignObs = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.restoreBrightness()
            }
        }

        let activeObs = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.registerUserActivity()
            }
        }

        observers = [resignObs, activeObs]
    }
}
