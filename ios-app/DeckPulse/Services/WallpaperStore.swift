import Foundation
import UIKit

enum WallpaperStore {
    private static let configDefaultsKey = "deckpulse.wallpaper.config.v1"

    private static var directoryURL: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = base.appendingPathComponent("DeckPulse/wallpapers", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static func loadConfig() -> WallpaperConfigMessage {
        guard let data = UserDefaults.standard.data(forKey: configDefaultsKey),
              let cfg = try? JSONDecoder().decode(WallpaperConfigMessage.self, from: data) else {
            return WallpaperConfigMessage()
        }
        return cfg
    }

    static func saveConfig(_ config: WallpaperConfigMessage) {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: configDefaultsKey)
        }
    }

    static func cachedFileURL(slot: String, hash: String) -> URL? {
        guard let dir = directoryURL else { return nil }
        let fileURL = dir.appendingPathComponent("\(slot)_\(hash).img")
        return FileManager.default.fileExists(atPath: fileURL.path) ? fileURL : nil
    }

    @discardableResult
    static func saveRawData(_ data: Data, slot: String, hash: String) -> URL? {
        guard let dir = directoryURL else { return nil }
        clearSlot(slot)
        let fileURL = dir.appendingPathComponent("\(slot)_\(hash).img")
        do {
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            return nil
        }
    }

    static func clearSlot(_ slot: String) {
        guard let dir = directoryURL,
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        let prefix = "\(slot)_"
        for url in files where url.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func decodeImage(from url: URL) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return UIImage(data: data)
        }.value
    }

    static func downloadRawWallpaper(
        host: String,
        port: Int,
        token: String,
        slot: String,
        hash: String
    ) async -> UIImage? {
        var comps = URLComponents()
        comps.scheme = "http"
        comps.host = host
        comps.port = port
        comps.path = "/wallpaper/\(slot)"
        comps.queryItems = [URLQueryItem(name: "token", value: token)]

        guard let url = comps.url else { return nil }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  !data.isEmpty else {
                return nil
            }
            _ = saveRawData(data, slot: slot, hash: hash)
            return await Task.detached(priority: .userInitiated) {
                UIImage(data: data)
            }.value
        } catch {
            return nil
        }
    }
}
