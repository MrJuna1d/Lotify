//
//  ShareServer.swift
//  Lotify
//
//  Created by Junaid JAved on 24/12/2026.
//


import Foundation
import Swifter

final class ShareServer {
    private let server = HttpServer()
    private var service: NetService?

    func start(musicFolder: String) throws {
        server["/songs"] = { _ in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: musicFolder)) ?? []
            return .ok(.json(names.filter { $0.hasSuffix(".m4a") }))
        }
        server["/files/:path"] = shareFilesFromDirectory(musicFolder)

        try server.start(8080)

        service = NetService(domain: "", type: "_lotify._tcp.", name: "Lotify Mac", port: 8080)
        service?.publish()
    }

    func stop() {
        service?.stop()
        server.stop()
    }
}
