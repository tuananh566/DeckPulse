import Combine
import Foundation
import Network

@MainActor
final class BonjourBrowser: ObservableObject {
    @Published var discoveredHosts: [DiscoveredHost] = []

    private var browser: NWBrowser?

    func start() {
        stop()
        let params = NWParameters.tcp
        params.includePeerToPeer = true

        let browser = NWBrowser(for: .bonjour(type: "_deckpulse._tcp", domain: nil), using: params)
        self.browser = browser

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor [weak self] in
                for result in results {
                    if case .service(let name, _, _, _) = result.endpoint {
                        self?.resolveEndpoint(result.endpoint, displayName: name)
                    }
                }
            }
        }

        browser.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }

    private func resolveEndpoint(_ endpoint: NWEndpoint, displayName: String) {
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.stateUpdateHandler = { [weak self] state in
            if case .ready = state,
               let remoteEndpoint = connection.currentPath?.remoteEndpoint,
               case .hostPort(let host, let port) = remoteEndpoint {
                let hostStr = "\(host)".components(separatedBy: "%").first ?? "\(host)"
                let portInt = Int(port.rawValue)
                Task { @MainActor in
                    guard let self else { return }
                    let item = DiscoveredHost(name: displayName, host: hostStr, port: portInt)
                    if !self.discoveredHosts.contains(item) {
                        self.discoveredHosts.append(item)
                    }
                }
                connection.cancel()
            } else if case .failed = state {
                connection.cancel()
            }
        }
        connection.start(queue: .main)
    }
}
