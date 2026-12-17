import Combine
import Foundation
import UIKit

@MainActor
final class DeckSocketClient: ObservableObject {
    enum ConnectionStatus: Equatable {
        case unconfigured
        case connecting
        case connected(String)
        case error(String)

        var label: String {
            switch self {
            case .unconfigured: return "Chưa ghép nối"
            case .connecting: return "Đang kết nối..."
            case .connected(let name): return name
            case .error(let msg): return "Lỗi: \(msg)"
            }
        }

        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }
    }

    @Published var status: ConnectionStatus = .unconfigured
    @Published var pcTelemetry = PcTelemetry()
    @Published var ghelper = GHelperState()
    @Published var mouse = MouseState()
    @Published var mediaState = MediaStateMessage()
    @Published var albumArtImage: UIImage? = nil
    @Published var deckConfig = DeckConfigMessage()
    @Published var wallpaperConfig = WallpaperStore.loadConfig()
    @Published var mainWallpaperImage: UIImage? = nil
    @Published var standbyWallpaperImage: UIImage? = nil
    @Published var pairingConfig: PairingConfig?
    @Published var selectedGpuId: String = "" {
        didSet {
            UserDefaults.standard.set(selectedGpuId, forKey: selectedGpuKey)
        }
    }

    var activeGpu: GpuTelemetryItem? {
        let gpus = pcTelemetry.gpus
        if !selectedGpuId.isEmpty, let match = gpus.first(where: { $0.id == selectedGpuId }) {
            return match
        }
        return gpus.first(where: { $0.isDiscrete }) ?? gpus.first
    }

    var activeGpuLoadHistory: [Double] {
        if let gpu = activeGpu, let hist = gpuLoadHistories[gpu.id], !hist.isEmpty {
            return hist
        }
        return gpuLoadHistory
    }

    var activeGpuTempHistory: [Double] {
        if let gpu = activeGpu, let hist = gpuTempHistories[gpu.id], !hist.isEmpty {
            return hist
        }
        return gpuTempHistory
    }

    var effectiveMainWallpaper: UIImage? {
        mainWallpaperImage
    }

    var effectiveStandByWallpaper: UIImage? {
        wallpaperConfig.useSameForStandBy ? mainWallpaperImage : standbyWallpaperImage
    }

    var effectiveMainScaleMode: String {
        wallpaperConfig.mainScaleMode
    }

    var effectiveStandByScaleMode: String {
        wallpaperConfig.useSameForStandBy ? wallpaperConfig.mainScaleMode : wallpaperConfig.standbyScaleMode
    }

    var isSeekingMedia: Bool = false

    // 60-second rolling telemetry history
    @Published var cpuLoadHistory: [Double] = []
    @Published var cpuTempHistory: [Double] = []
    @Published var gpuLoadHistory: [Double] = []
    @Published var gpuTempHistory: [Double] = []
    @Published var gpuLoadHistories: [String: [Double]] = [:]
    @Published var gpuTempHistories: [String: [Double]] = [:]
    @Published var ramPercentHistory: [Double] = []
    @Published var batteryPowerHistory: [BatteryPowerSample] = []

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var reconnectTask: Task<Void, Never>?
    private var hostTryIndex = 0
    private var activeHost: String? = nil
    private var shouldRun = false
    private var isEcoMode = false
    private var loadedMainHash: String? = nil
    private var loadedStandbyHash: String? = nil
    private var wallpaperTasks: [String: Task<Void, Never>] = [:]

    private var mediaSyncDate = Date()
    private var mediaSyncBasePos: Double = 0
    private var mediaTickTimer: Timer?
    private var lastAlbumArtBase64: String? = nil
    private var seekProtectionUntil: Date = .distantPast
    private var lastSeekTargetSec: Double? = nil
    private var lastAudioSendTimes: [String: Date] = [:]
    private var audioProtectionUntil: [String: Date] = [:]

    private let storageKey = "deckpulse.pairing.v1"
    private let selectedGpuKey = "deckpulse.selectedGpuId.v1"

    init() {
        self.selectedGpuId = UserDefaults.standard.string(forKey: selectedGpuKey) ?? ""
        loadSavedPairing()
        loadCachedWallpapersOnLaunch()
        startMediaTickTimer()
        if pairingConfig != nil {
            connect()
        }
    }

    deinit {
        mediaTickTimer?.invalidate()
    }

    func applyPairing(_ config: PairingConfig) {
        pairingConfig = config
        savePairing(config)
        hostTryIndex = 0
        connect()
    }

    func clearPairing() {
        disconnect()
        pairingConfig = nil
        UserDefaults.standard.removeObject(forKey: storageKey)
        status = .unconfigured
    }

    func connect() {
        guard let config = pairingConfig, !config.hosts.isEmpty else {
            status = .unconfigured
            return
        }

        shouldRun = true
        reconnectTask?.cancel()
        webSocketTask?.cancel(with: .goingAway, reason: nil)

        let host = config.hosts[hostTryIndex % config.hosts.count]
        hostTryIndex += 1
        activeHost = host

        guard let url = URL(string: "ws://\(host):\(config.port)/ws") else {
            status = .error("URL không hợp lệ")
            return
        }

        status = .connecting
        let session = URLSession(configuration: .default)
        urlSession = session
        let task = session.webSocketTask(with: url)
        webSocketTask = task
        task.resume()

        sendAuth(token: config.token)
        listen(task: task)
    }

    func disconnect() {
        shouldRun = false
        reconnectTask?.cancel()
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
    }

    private func sendAuth(token: String) {
        let payload: [String: Any] = [
            "type": "auth",
            "token": token,
            "deviceName": UIDevice.current.name
        ]
        sendJson(payload)
    }

    private func listen(task: URLSessionWebSocketTask) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message {
                        self.handleIncoming(text)
                    } else if case .data(let data) = message,
                              let text = String(data: data, encoding: .utf8) {
                        self.handleIncoming(text)
                    }
                    self.listen(task: task)
                case .failure(let error):
                    self.handleDisconnect(reason: error.localizedDescription)
                }
            }
        }
    }

    private func handleDisconnect(reason: String) {
        if case .error = status {
            // Keep existing error message if auth failed
        } else {
            status = .error("Mất kết nối")
        }

        guard shouldRun else { return }
        reconnectTask?.cancel()
        reconnectTask = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, self.shouldRun else { return }
            self.connect()
        }
    }

    private func handleIncoming(_ text: String) {
        guard let data = text.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(MessageTypeEnvelope.self, from: data) else {
            return
        }

        let decoder = JSONDecoder()
        switch envelope.type {
        case "auth_result":
            if let res = try? decoder.decode(AuthResultMessage.self, from: data) {
                if res.ok {
                    status = .connected(res.pcName ?? pairingConfig?.pcName ?? "Windows PC")
                    if isEcoMode {
                        sendJson(["type": "power_mode", "mode": "eco"])
                    }
                } else {
                    shouldRun = false
                    status = .error(res.error ?? "Sai Token")
                }
            }
        case "telemetry":
            if let msg = try? decoder.decode(TelemetryMessage.self, from: data) {
                pcTelemetry = msg.pc
                ghelper = msg.ghelper
                mouse = msg.mouse

                appendHistory(&cpuLoadHistory, value: msg.pc.cpuLoad)
                appendHistory(&cpuTempHistory, value: msg.pc.cpuTemp)
                appendHistory(&gpuLoadHistory, value: msg.pc.gpuLoad)
                appendHistory(&gpuTempHistory, value: msg.pc.gpuTemp)
                for gpu in msg.pc.gpus {
                    var loads = gpuLoadHistories[gpu.id] ?? []
                    appendHistory(&loads, value: gpu.load)
                    gpuLoadHistories[gpu.id] = loads

                    var temps = gpuTempHistories[gpu.id] ?? []
                    appendHistory(&temps, value: gpu.temp)
                    gpuTempHistories[gpu.id] = temps
                }
                let ramPct = msg.pc.ramTotalGb > 0 ? (msg.pc.ramUsedGb / msg.pc.ramTotalGb * 100.0) : 0
                appendHistory(&ramPercentHistory, value: ramPct)

                let signedWatts: Double
                switch msg.pc.batteryState {
                case "charging":
                    signedWatts = abs(msg.pc.powerWatts)
                case "discharging":
                    signedWatts = -abs(msg.pc.powerWatts)
                default:
                    signedWatts = 0.0
                }
                appendHistory(&batteryPowerHistory, value: BatteryPowerSample(watts: signedWatts, state: msg.pc.batteryState))
            }
        case "media_state":
            if var msg = try? decoder.decode(MediaStateMessage.self, from: data) {
                let now = Date()
                let trackChanged = msg.title != mediaState.title ||
                    msg.artist != mediaState.artist ||
                    abs(msg.durationSec - mediaState.durationSec) > 1.5

                if trackChanged {
                    seekProtectionUntil = .distantPast
                    lastSeekTargetSec = nil
                    mediaSyncDate = now
                    mediaSyncBasePos = msg.positionSec
                } else if isSeekingMedia {
                    msg.positionSec = mediaState.positionSec
                } else if now < seekProtectionUntil, let target = lastSeekTargetSec {
                    if abs(msg.positionSec - target) <= 3.0 {
                        seekProtectionUntil = .distantPast
                        lastSeekTargetSec = nil
                        mediaSyncDate = now
                        mediaSyncBasePos = msg.positionSec
                    } else {
                        let interpolated = msg.isPlaying
                            ? min(msg.durationSec, max(0, mediaSyncBasePos + now.timeIntervalSince(mediaSyncDate)))
                            : mediaSyncBasePos
                        msg.positionSec = interpolated
                    }
                } else {
                    mediaSyncDate = now
                    mediaSyncBasePos = msg.positionSec
                }

                if let masterProtect = audioProtectionUntil["master"], now < masterProtect {
                    msg.masterVolume = mediaState.masterVolume
                }
                for idx in msg.sessions.indices {
                    let target = msg.sessions[idx].id
                    if let protectUntil = audioProtectionUntil[target], now < protectUntil,
                       let existing = mediaState.sessions.first(where: { $0.id == target }) {
                        msg.sessions[idx].volume = existing.volume
                    }
                }

                if msg.albumArtBase64 != lastAlbumArtBase64 {
                    lastAlbumArtBase64 = msg.albumArtBase64
                    if let b64 = msg.albumArtBase64, !b64.isEmpty, let imgData = Data(base64Encoded: b64) {
                        albumArtImage = UIImage(data: imgData)
                    } else {
                        albumArtImage = nil
                    }
                }

                mediaState = msg
            }
        case "deck_config":
            if let msg = try? decoder.decode(DeckConfigMessage.self, from: data) {
                deckConfig = msg
            }
        case "wallpaper_config":
            if let msg = try? decoder.decode(WallpaperConfigMessage.self, from: data) {
                wallpaperConfig = msg
                WallpaperStore.saveConfig(msg)
                syncWallpapers(for: msg)
            }
        default:
            break
        }
    }

    // MARK: - Outgoing Commands

    func pressDeckButton(pageId: String, buttonId: String) {
        sendJson([
            "type": "deck_press",
            "pageId": pageId,
            "buttonId": buttonId
        ])
    }

    func commitMediaSeek(to seconds: Double) {
        let clamped = min(max(0, seconds), max(mediaState.durationSec, 1))
        let now = Date()
        isSeekingMedia = false
        mediaState.positionSec = clamped
        mediaSyncDate = now
        mediaSyncBasePos = clamped
        lastSeekTargetSec = clamped
        seekProtectionUntil = now.addingTimeInterval(2.0)
        sendMediaControl(command: "seek", value: clamped)
    }

    func sendMediaControl(command: String, value: Double? = nil) {
        if command == "seek", let value {
            mediaSyncDate = Date()
            mediaSyncBasePos = value
        }
        var dict: [String: Any] = [
            "type": "media_control",
            "command": command
        ]
        if let value { dict["value"] = value }
        sendJson(dict)
    }

    private func startMediaTickTimer() {
        mediaTickTimer?.invalidate()
        mediaTickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard !self.isSeekingMedia, self.mediaState.isPlaying, self.mediaState.durationSec > 1 else { return }
                let advanced = self.mediaSyncBasePos + Date().timeIntervalSince(self.mediaSyncDate)
                self.mediaState.positionSec = min(self.mediaState.durationSec, max(0, advanced))
            }
        }
    }

    func beginAudioDrag(target: String) {
        audioProtectionUntil[target] = Date().addingTimeInterval(10.0)
    }

    func updateAudioDrag(target: String, volume: Float) {
        let now = Date()
        audioProtectionUntil[target] = now.addingTimeInterval(10.0)
        if let last = lastAudioSendTimes[target], now.timeIntervalSince(last) < 0.10 {
            return
        }
        lastAudioSendTimes[target] = now
        let clamped = min(max(0, volume), 1)
        setAudio(target: target, volume: clamped, muted: nil)
    }

    func commitAudioDrag(target: String, volume: Float) {
        let now = Date()
        let clamped = min(max(0, volume), 1)
        lastAudioSendTimes[target] = now
        audioProtectionUntil[target] = now.addingTimeInterval(0.75)
        if target == "master" {
            mediaState.masterVolume = clamped
        } else if let idx = mediaState.sessions.firstIndex(where: { $0.id == target }) {
            mediaState.sessions[idx].volume = clamped
        }
        setAudio(target: target, volume: clamped, muted: nil)
    }

    func setAudio(target: String, volume: Float? = nil, muted: Bool? = nil) {
        var dict: [String: Any] = [
            "type": "audio_set",
            "target": target
        ]
        if let volume { dict["volume"] = volume }
        if let muted { dict["muted"] = muted }
        sendJson(dict)
    }

    func setGHelper(performanceMode: String? = nil, chargeLimit: Int? = nil) {
        var dict: [String: Any] = ["type": "ghelper_set"]
        if let performanceMode { dict["performanceMode"] = performanceMode }
        if let chargeLimit { dict["chargeLimit"] = chargeLimit }
        sendJson(dict)
    }

    func setMouseDpi(stage: Int? = nil, dpi: Int? = nil) {
        var dict: [String: Any] = ["type": "mouse_set"]
        if let stage { dict["dpiStage"] = stage }
        if let dpi { dict["dpi"] = dpi }
        sendJson(dict)
    }

    func sendSystemAction(command: String) {
        sendJson([
            "type": "system_action",
            "command": command
        ])
    }

    func setPowerMode(eco: Bool) {
        isEcoMode = eco
        sendJson([
            "type": "power_mode",
            "mode": eco ? "eco" : "normal"
        ])
    }

    private func loadCachedWallpapersOnLaunch() {
        if let mainHash = wallpaperConfig.mainHash, !mainHash.isEmpty,
           let url = WallpaperStore.cachedFileURL(slot: "main", hash: mainHash) {
            loadedMainHash = mainHash
            Task { @MainActor [weak self] in
                if let img = await WallpaperStore.decodeImage(from: url) {
                    self?.mainWallpaperImage = img
                }
            }
        }
        if !wallpaperConfig.useSameForStandBy,
           let standbyHash = wallpaperConfig.standbyHash, !standbyHash.isEmpty,
           let url = WallpaperStore.cachedFileURL(slot: "standby", hash: standbyHash) {
            loadedStandbyHash = standbyHash
            Task { @MainActor [weak self] in
                if let img = await WallpaperStore.decodeImage(from: url) {
                    self?.standbyWallpaperImage = img
                }
            }
        }
    }

    private func syncWallpapers(for msg: WallpaperConfigMessage) {
        syncWallpaperSlot(slot: "main", hash: msg.mainHash)
        if msg.useSameForStandBy {
            wallpaperTasks["standby"]?.cancel()
            wallpaperTasks["standby"] = nil
            standbyWallpaperImage = nil
            loadedStandbyHash = nil
        } else {
            syncWallpaperSlot(slot: "standby", hash: msg.standbyHash)
        }
    }

    private func syncWallpaperSlot(slot: String, hash: String?) {
        wallpaperTasks[slot]?.cancel()
        wallpaperTasks[slot] = nil

        guard let hash, !hash.isEmpty else {
            WallpaperStore.clearSlot(slot)
            if slot == "main" {
                loadedMainHash = nil
                mainWallpaperImage = nil
            } else {
                loadedStandbyHash = nil
                standbyWallpaperImage = nil
            }
            return
        }

        let currentLoadedHash = (slot == "main") ? loadedMainHash : loadedStandbyHash
        let currentImg = (slot == "main") ? mainWallpaperImage : standbyWallpaperImage
        if currentLoadedHash == hash, currentImg != nil {
            return
        }

        let host = activeHost ?? pairingConfig?.hosts.first
        let port = pairingConfig?.port ?? 51820
        let token = pairingConfig?.token ?? ""

        wallpaperTasks[slot] = Task { @MainActor [weak self] in
            guard let self else { return }

            var resolvedImg: UIImage? = nil
            if let cachedURL = WallpaperStore.cachedFileURL(slot: slot, hash: hash) {
                resolvedImg = await WallpaperStore.decodeImage(from: cachedURL)
            }

            if resolvedImg == nil, let host, !token.isEmpty {
                resolvedImg = await WallpaperStore.downloadRawWallpaper(
                    host: host,
                    port: port,
                    token: token,
                    slot: slot,
                    hash: hash
                )
            }

            guard !Task.isCancelled else { return }
            if let resolvedImg {
                if slot == "main" {
                    self.loadedMainHash = hash
                    self.mainWallpaperImage = resolvedImg
                } else {
                    self.loadedStandbyHash = hash
                    self.standbyWallpaperImage = resolvedImg
                }
            }
        }
    }

    private func appendHistory<T>(_ array: inout [T], value: T) {
        array.append(value)
        if array.count > 60 {
            array.removeFirst(array.count - 60)
        }
    }

    private func sendJson(_ dict: [String: Any]) {
        guard let task = webSocketTask,
              let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else { return }

        task.send(.string(text)) { _ in }
    }

    // MARK: - Persistence & QR Parsing

    static func parsePairingUri(_ raw: String) -> PairingConfig? {
        guard let comps = URLComponents(string: raw),
              comps.scheme == "deckpulse",
              comps.host == "pair",
              let items = comps.queryItems else {
            return nil
        }

        let hostsRaw = items.first(where: { $0.name == "hosts" })?.value ?? ""
        let hosts = hostsRaw
            .split(separator: ",")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let port = Int(items.first(where: { $0.name == "port" })?.value ?? "51820") ?? 51820
        let token = items.first(where: { $0.name == "token" })?.value ?? ""
        let name = items.first(where: { $0.name == "name" })?.value ?? "Windows PC"

        guard !hosts.isEmpty, !token.isEmpty else { return nil }
        return PairingConfig(hosts: hosts, port: port, token: token, pcName: name)
    }

    private func savePairing(_ config: PairingConfig) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    private func loadSavedPairing() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(PairingConfig.self, from: data) {
            pairingConfig = saved
        }
    }
}
