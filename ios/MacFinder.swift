//
//  MacFinder.swift
//  Lotify
//
//  Created by Junaid JAved on 24/12/2026.
//


import Foundation
import Network

/// iPhone side: finds the Mac over Bonjour and gives you its address, e.g. http://192.168.1.5:8080
final class MacFinder {
    private var browser: NWBrowser?
    private var connection: NWConnection?
    private var finished = false

    func find(onFound: @escaping (URL) -> Void, onFail: @escaping () -> Void) {
        finished = false

        // 1. Look for anything announcing "_lotify._tcp" (the Mac's ShareServer).
        let browser = NWBrowser(for: .bonjour(type: "_lotify._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, !self.finished, let result = results.first else { return }
            self.finished = true
            self.browser?.cancel()          // stop searching to save battery
            self.resolve(result.endpoint, onFound: onFound, onFail: onFail)
        }
        browser.start(queue: .main)
        self.browser = browser

        // Give up after 10 seconds so it never searches forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, !self.finished else { return }
            self.finished = true
            self.browser?.cancel()
            onFail()
        }
    }

    // 2. The result is only a name. Briefly connect to it to learn the real IP address and port.
    private func resolve(_ endpoint: NWEndpoint, onFound: @escaping (URL) -> Void, onFail: @escaping () -> Void) {
        let parameters = NWParameters.tcp
        (parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4

        let connection = NWConnection(to: endpoint, using: parameters)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint {
                    let address = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                    if let url = URL(string: "http://\(address):\(port.rawValue)") {
                        onFound(url)
                    } else {
                        onFail()
                    }
                } else {
                    onFail()
                }
                connection.cancel()          // we only needed the address
            case .failed:
                onFail()
                connection.cancel()
            default:
                break
            }
        }
        connection.start(queue: .main)
        self.connection = connection
    }
}