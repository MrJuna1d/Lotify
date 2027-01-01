//
//  ContentView.swift
//  ios
//

import SwiftUI
import SwiftData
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
    var playlist: [String] = []        // file names, in the order shown in the list

    var repeatIcon: String { repeatMode == .one ? "repeat.1" : "repeat" }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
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

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.songEnded() }
    }

    private func songEnded() {
        switch repeatMode {
        case .one:
            play(current)
        case .all, .off:
            guard let index = playlist.firstIndex(of: current) else { return stop() }
            if index + 1 < playlist.count {
                play(playlist[index + 1])
            } else if repeatMode == .all {
                play(playlist[0])
            } else {
                stop()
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

    @Environment(\.modelContext) private var context
    @Query(sort: \Track.order) private var tracks: [Track]

    @State private var finder = MacFinder()
    @State private var status: Status = .idle
    @State private var macSongs: [String] = []
    @State private var message = ""
    @State private var model = PlayerModel()

    @State private var renaming: Track?
    @State private var newTitle = ""
    @State private var showRename = false

    var body: some View {
        TabView {
            Tab("Library", systemImage: "music.note.list") { libraryTab }
            Tab("Sync", systemImage: "arrow.triangle.2.circlepath") { syncTab }
        }
        .onAppear { syncLibrary() }
        .onChange(of: tracks.map(\.fileName), initial: true) { _, names in
            model.playlist = names      // keeps "next song" in step with your ordering
        }
    }

    private var have: Set<String> { Set(tracks.map(\.fileName)) }

    // MARK: Library tab

    private var libraryTab: some View {
        NavigationStack {
            List {
                ForEach(tracks) { track in
                    Button {
                        model.play(track.fileName)
                    } label: {
                        HStack {
                            Text(track.title).lineLimit(1)
                            Spacer()
                            if model.current == track.fileName { Image(systemName: "speaker.wave.2.fill") }
                        }
                    }
                    .tint(.primary)
                    .swipeActions(edge: .leading) {
                        Button("Rename") { startRename(track) }.tint(.blue)
                    }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { startRename(track) }
                    }
                }
                .onMove(perform: move)
                .onDelete(perform: delete)
            }
            .overlay {
                if tracks.isEmpty {
                    ContentUnavailableView("No songs yet", systemImage: "music.note",
                                           description: Text("Open the Sync tab to download from your Mac."))
                }
            }
            .navigationTitle("Library")
            .toolbar { EditButton() }          // tap Edit to show the drag handles
            .safeAreaInset(edge: .bottom) { miniPlayer }
            .alert("Rename song", isPresented: $showRename) {
                TextField("Title", text: $newTitle)
                Button("Save", action: saveRename)
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    @ViewBuilder private var miniPlayer: some View {
        if let player = model.player {
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                VStack(spacing: 6) {
                    Text(tracks.first { $0.fileName == model.current }?.title ?? model.current)
                        .font(.footnote).lineLimit(1)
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
                        Color.clear.frame(width: 24, height: 1)
                    }
                }
                .padding()
                .background(.bar)
            }
        }
    }

    private func startRename(_ track: Track) {
        renaming = track
        newTitle = track.title
        showRename = true
    }

    private func saveRename() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { renaming?.title = title }
        renaming = nil
    }

    private func move(from source: IndexSet, to destination: Int) {
        var list = tracks
        list.move(fromOffsets: source, toOffset: destination)
        for (index, track) in list.enumerated() { track.order = index }
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            let track = tracks[index]
            if track.fileName == model.current { model.stop() }
            try? FileManager.default.removeItem(at: Library.folder.appending(path: track.fileName))
            context.delete(track)
        }
    }

    // Makes the database match the files on disk (new files added, missing files removed).
    private func syncLibrary() {
        print("files:", Library.files().count, "tracks:", tracks.count)
        let files = Library.files()
        for track in tracks where !files.contains(track.fileName) { context.delete(track) }
        var next = (tracks.map(\.order).max() ?? -1) + 1
        for file in files where !have.contains(file) {
            context.insert(Track(fileName: file, title: String(file.dropLast(4)), order: next))
            next += 1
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
                                if have.contains(name) {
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
                if macSongs.contains(where: { !have.contains($0) }) {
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
            syncLibrary()
        } catch {
            message = "Couldn't download \(name): \(error.localizedDescription)"
        }
    }

    private func downloadMissing() async {
        for name in macSongs where !have.contains(name) {
            await download(name)   // one at a time keeps memory and energy low
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: Track.self, inMemory: true)
}
