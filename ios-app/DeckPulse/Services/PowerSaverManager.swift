import Combine
import Foundation
import UIKit
import UIKit.UIGestureRecognizerSubclass

private final class TouchActivityRecognizer: UIGestureRecognizer {
    var onTouch: (() -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        state = .failed
    }
}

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

    @Published var dimAfterSeconds: TimeInterval {
        didSet {
            UserDefaults.standard.set(dimAfterSeconds, forKey: dimSecondsKey)
        }
    }

    @Published var standByAfterSeconds: TimeInterval {
        didSet {
            UserDefaults.standard.set(standByAfterSeconds, forKey: standBySecondsKey)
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

    private let dimBrightness: CGFloat = 0.10

    private let autoDimKey = "deckpulse.power.autoDim.v1"
    private let autoStandByKey = "deckpulse.power.autoStandBy.v1"
    private let dimSecondsKey = "deckpulse.power.dimSeconds.v1"
    private let standBySecondsKey = "deckpulse.power.standBySeconds.v1"

    private var lastInteractionDate = Date()
    private var savedBrightness: CGFloat?
    private var idleTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private weak var attachedWindow: UIWindow?
    private weak var touchRecognizer: TouchActivityRecognizer?

    init() {
        self.autoDimEnabled = UserDefaults.standard.object(forKey: autoDimKey) as? Bool ?? true
        self.autoStandByEnabled = UserDefaults.standard.object(forKey: autoStandByKey) as? Bool ?? true
        let savedDim = UserDefaults.standard.double(forKey: dimSecondsKey)
        self.dimAfterSeconds = savedDim >= 60 ? savedDim : 300
        let savedStandBy = UserDefaults.standard.double(forKey: standBySecondsKey)
        self.standByAfterSeconds = savedStandBy >= 15 ? savedStandBy : 60
        setupLifecycleObservers()
        startTimer()
    }

    func applyRemoteSettings(
        autoStandByEnabled: Bool,
        standBySeconds: Int,
        autoDimEnabled: Bool,
        dimMinutes: Int
    ) {
        let clampedStandBy = TimeInterval(min(max(15, standBySeconds), 3600))
        let clampedDim = TimeInterval(min(max(1, dimMinutes), 60) * 60)

        if self.autoStandByEnabled != autoStandByEnabled {
            self.autoStandByEnabled = autoStandByEnabled
        }
        if self.standByAfterSeconds != clampedStandBy {
            self.standByAfterSeconds = clampedStandBy
        }
        if self.autoDimEnabled != autoDimEnabled {
            self.autoDimEnabled = autoDimEnabled
        }
        if self.dimAfterSeconds != clampedDim {
            self.dimAfterSeconds = clampedDim
        }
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

    func attachWindowTouchMonitor() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
            ?? scenes.first?.windows.first
        guard let window, window !== attachedWindow else { return }

        if let existing = touchRecognizer {
            existing.view?.removeGestureRecognizer(existing)
        }

        let recognizer = TouchActivityRecognizer(target: nil, action: nil)
        recognizer.onTouch = { [weak self] in
            Task { @MainActor [weak self] in
                self?.registerUserActivity()
            }
        }
        window.addGestureRecognizer(recognizer)
        attachedWindow = window
        touchRecognizer = recognizer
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
                self?.attachWindowTouchMonitor()
                self?.registerUserActivity()
            }
        }

        observers = [resignObs, activeObs]
    }
}
