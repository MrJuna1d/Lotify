//
//  ContentView.swift
//  ios
//

import SwiftUI
import AVFoundation

// Where songs live on the iPhone.
enum Library {
    static var folder: URL {
        let url = URL.applicationSupportDirectory.appending(path: "Lotify/Music")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func files() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { $0.hasSuffix(".m4a") }.sorted()
    }
}

// Plays one song at a time, straight from its file (no audio kept in memory).
@MainActor @Observable final class PlayerModel: NSObject, AVAudioPlayerDelegate {
    enum RepeatMode { case off, all, one }

    private(set) var player: AVAudioPlayer?
    private(set) var current = ""
    var repeatMode: RepeatMode = .off

    var repeatIcon: String { repeatMode == .one ? "repeat.1" : "repeat" }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all     // repeat the whole library
        case .all: repeatMode = .one     // repeat this song
        case .one: repeatMode = .off
        }
    }

    func play(_ name: String) {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            let next = try AVAudioPlayer(contentsOf: Library.folder.appending(path: name))
            next.delegate = self
            player?.stop()
            player = next
            current = name
            next.play()
        } catch {
            print("Play failed:", error)
        }
    }

    // Called by iOS when a song reaches its end.
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.songEnded() }
    }

    private func songEnded() {
        let songs = Library.files()
        switch repeatMode {
        case .one:
            play(current)
        case .all, .off:
            guard let index = songs.firstIndex(of: current) else { return stop() }
            if index + 1 < songs.count {
                play(songs[index + 1])          // go on to the next song
            } else if repeatMode == .all {
                play(songs[0])                  // wrap back to the start
            } else {
                stop()                          // end of the list
            }
        }
    }

    func toggle() {
        guard let player else { return }
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func stop() {
        player?.stop()
        player = nil
        current = ""
    }
}

struct ContentView: View {
    enum Status {
        case idle
        case searching
        case connected(URL)
        case failed(String)
    }

    @State private var finder = MacFinder()
    @State private var status: Status = .idle
    @State private var macSongs: [String] = []
    @State private var local: [String] = Library.files()
    @State private var message = ""
    @State private var model = PlayerModel()

    var body: some View {
        TabView {
            Tab("Library", systemImage: "music.note.list") { libraryTab }
            Tab("Sync", systemImage: "arrow.triangle.2.circlepath") { syncTab }
        }
    }

    // MARK: Library tab

    private var libraryTab: some View {
        NavigationStack {
            List {
                ForEach(local, id: \.self) { name in
                    Button {
                        model.play(name)
                    } label: {
                        HStack {
                            Text(name).lineLimit(1)
                            Spacer()
                            if model.current == name { Image(systemName: "speaker.wave.2.fill") }
                        }
                    }
                    .tint(.primary)
                }
                .onDelete { offsets in
                    for index in offsets {
                        if local[index] == model.current { model.stop() }
                        try? FileManager.default.removeItem(at: Library.folder.appending(path: local[index]))
                    }
                    local = Library.files()
                }
            }
            .overlay {
                if local.isEmpty {
                    ContentUnavailableView("No songs yet", systemImage: "music.note",
                                           description: Text("Open the Sync tab to download from your Mac."))
                }
            }
            .navigationTitle("Library")
            .safeAreaInset(edge: .bottom) { miniPlayer }
        }
    }

    @ViewBuilder private var miniPlayer: some View {
        if let player = model.player {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                VStack(spacing: 6) {
                    Text(model.current).font(.footnote).lineLimit(1)
                    Slider(value: Binding(get: { player.currentTime },
                                          set: { player.currentTime = $0 }),
                           in: 0...max(player.duration, 1))
                    HStack {
                        Button { model.cycleRepeat() } label: {
                            Image(systemName: model.repeatIcon)
                                .foregroundStyle(model.repeatMode == .off ? Color.secondary : Color.accentColor)
                        }
                        Spacer()
                        Button {
                            model.toggle()
                        } label: {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2)
                        }
                        Spacer()
                        Color.clear.frame(width: 24, height: 1)   // balances the repeat button
                    }
                }
                .padding()
                .background(.bar)
            }
        }
    }

    // MARK: Sync tab

    private var syncTab: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        Circle().fill(color).frame(width: 12, height: 12)
                        Text(label)
                    }
                    Button(isSearching ? "Searching…" : "Connect to Mac", action: connect)
                        .disabled(isSearching)
                    if !message.isEmpty {
                        Text(message).font(.footnote).foregroundStyle(.red)
                    }
                }

                if !macSongs.isEmpty {
                    Section("On your Mac (\(macSongs.count))") {
                        ForEach(macSongs, id: \.self) { name in
                            HStack {
                                Text(name).lineLimit(1)
                                Spacer()
                                if local.contains(name) {
                                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                                } else {
                                    Button("Get") { Task { await download(name) } }
                                        .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Sync")
            .toolbar {
                if macSongs.contains(where: { !local.contains($0) }) {
                    Button("Download missing") { Task { await downloadMissing() } }
                }
            }
        }
    }

    private var isSearching: Bool {
        if case .searching = status { return true }
        return false
    }

    private var color: Color {
        switch status {
        case .idle: .gray
        case .searching: .orange
        case .connected: .green
        case .failed: .red
        }
    }

    private var label: String {
        switch status {
        case .idle: "Not connected"
        case .searching: "Looking for your Mac…"
        case .connected(let url): "Connected to \(url.host() ?? "Mac")"
        case .failed(let reason): reason
        }
    }

    private func connect() {
        status = .searching
        macSongs = []
        message = ""
        finder.find { url in
            Task { await loadSongs(from: url) }
        } onFail: {
            status = .failed("Couldn't find your Mac. Is “Share to iPhone” on?")
        }
    }

    private func loadSongs(from baseURL: URL) async {
        do {
            let (data, _) = try await URLSession.shared.data(from: baseURL.appending(path: "songs"))
            macSongs = try JSONDecoder().decode([String].self, from: data)
            status = .connected(baseURL)
        } catch {
            status = .failed("Found the Mac but couldn't read songs: \(error.localizedDescription)")
        }
    }

    // Saves straight to disk, then moves the file into the Music folder.
    private func download(_ name: String) async {
        guard case .connected(let base) = status else { return }
        do {
            let (temp, _) = try await URLSession.shared.download(from: base.appending(path: "files/\(name)"))
            let destination = Library.folder.appending(path: name)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temp, to: destination)
            local = Library.files()
        } catch {
            message = "Couldn't download \(name): \(error.localizedDescription)"
        }
    }

    private func downloadMissing() async {
        for name in macSongs where !local.contains(name) {
            await download(name)   // one at a time keeps memory and energy low
        }
    }
}

#Preview {
    ContentView()
}
