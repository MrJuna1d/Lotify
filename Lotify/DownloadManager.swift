//
//  DownloadManager.swift
//  Lotify
//
//  Created by Junaid JAved on 21/12/2026.
//


//
//  DownloadManager.swift
//  Lotify
//
//  Created by Junaid JAved on 21/12/2026.
//

import Foundation

nonisolated final class DownloadManager {

    private let binDirectory = "/opt/homebrew/bin"

    // @concurrent keeps the blocking work off the main thread.
    @concurrent
    func download(from url: String) async throws -> URL {
        let musicDirectory = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        .appendingPathComponent("Lotify/Music")

        try FileManager.default.createDirectory(
            at: musicDirectory,
            withIntermediateDirectories: true
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binDirectory + "/yt-dlp")

        // Apps launched from Xcode or Finder don't get your shell's PATH,
        // so yt-dlp needs this to find ffmpeg and deno.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = binDirectory + ":/usr/bin:/bin"
        process.environment = environment

        process.arguments = [
            "-f", "bestaudio[ext=m4a]/bestaudio",
            "-x", "--audio-format", "m4a",   // converts only if the source isn't m4a
            "--no-playlist",
            "--print", "after_move:FILE=%(filepath)s",
            "-o", "\(musicDirectory.path)/%(title).100B [%(id)s].%(ext)s",
            "--", url
        ]

        // One pipe for both streams, so a full error pipe can't freeze the download.
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let output = String(decoding: data, as: UTF8.self)
        let fileLine = output
            .split(separator: "\n")
            .last { $0.hasPrefix("FILE=") }

        guard process.terminationStatus == 0, let fileLine else {
            throw NSError(
                domain: "Lotify",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: output]
            )
        }

        return URL(fileURLWithPath: String(fileLine.dropFirst("FILE=".count)))
    }
}
