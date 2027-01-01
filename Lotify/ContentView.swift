//
//  ContentView.swift
//  Lotify
//
//  Created by Junaid JAved on 10/12/2026.
//
import SwiftUI

struct ContentView: View {
    
    @State private var isControlsVisible = true
    @State private var hideControlsTask: Task<Void, Never>?

    @State private var youtubeURL = ""
    @State private var status = "Ready"
    @State private var isDownloading = false
    @State private var currentSong = ""

    @State private var downloadedSongs: [URL] = []
    
    @State private var shareServer = ShareServer()
    @State private var isSharing = false

    @StateObject private var audioPlayer = AudioPlayer()

    private let downloader = DownloadManager()

    var body: some View {
        TabView {

            downloadView
                .tabItem {
                    Label("Download", systemImage: "plus.circle")
                }

            libraryView
                .tabItem {
                    Label("Library", systemImage: "music.note.list")
                }
        }
        .frame(width: 400, height: 500)
        .onAppear {
            loadSongs()
            
            audioPlayer.onSongFinished = {
                    if audioPlayer.loopAll {
                        playNextSong()
                    }
                }
        }
        
        Toggle("Share to iPhone", isOn: $isSharing)
                    .onChange(of: isSharing) { _, on in
                        if on {
                            let folder = URL.applicationSupportDirectory
                                .appending(path: "Lotify/Music").path
                            try? shareServer.start(musicFolder: folder)
                        } else {
                            shareServer.stop()
                        }
                    }
    }
    
    private func playNextSong() {
        guard !downloadedSongs.isEmpty else { return }

        let currentIndex = downloadedSongs.firstIndex {
            $0.deletingPathExtension().lastPathComponent == currentSong
        } ?? -1

        let nextIndex = (currentIndex + 1) % downloadedSongs.count

        playSong(downloadedSongs[nextIndex])
    }

    // MARK: - Download Tab

    private var downloadView: some View {
        VStack(spacing: 24) {

            Text("Lotify")
                .font(.largeTitle.bold())

            TextField("Paste YouTube URL", text: $youtubeURL)
                .textFieldStyle(.roundedBorder)

            Button("Download") {
                Task {
                    await downloadSong()
                }
            }
            .disabled(youtubeURL.isEmpty || isDownloading)

            Text(status)
                .font(.caption)
                .foregroundStyle(.secondary)

        }
        .padding(30)
    }

    // MARK: - Library Tab

    private var libraryView: some View {
        NavigationStack {
            VStack(spacing: 0) {

                List(downloadedSongs, id: \.self) { song in
                    Button {
                        playSong(song)
                    } label: {
                        HStack {
                            Image(systemName: "music.note")

                            Text(song.deletingPathExtension().lastPathComponent)
                                .lineLimit(1)

                            Spacer()

                            if currentSong == song.deletingPathExtension().lastPathComponent {
                                Image(systemName: "speaker.wave.2.fill")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .overlay {
                    if downloadedSongs.isEmpty {
                        ContentUnavailableView(
                            "No Songs Yet",
                            systemImage: "music.note",
                            description: Text("Downloaded songs will appear here.")
                        )
                    }
                }

                Divider()
                if isControlsVisible {
                    playerControls
                        .onAppear {
                            showControls()
                        }
                        .padding()
                }
            }
            .navigationTitle("Your Library")
            .contentShape(Rectangle())
            .simultaneousGesture(
                TapGesture().onEnded {
                    showControls()
                }
            )
        }
    }
    
    private func showControls() {
        isControlsVisible = true

        // Cancel the previous timer
        hideControlsTask?.cancel()

        // Start a new timer
        hideControlsTask = Task {
            try? await Task.sleep(for: .seconds(5))

            guard !Task.isCancelled else { return }

            isControlsVisible = false
        }
    }

    // MARK: - Player Controls

    private var playerControls: some View {
        VStack(spacing: 16) {

            Text(currentSong.isEmpty ? "No song selected" : currentSong)
                .font(.headline)
                .lineLimit(1)

            Slider(
                value: $audioPlayer.currentTime,
                in: 0...max(audioPlayer.duration, 1)
            ) { editing in
                if !editing {
                    audioPlayer.seek(to: audioPlayer.currentTime)
                }
            }

            HStack {
                Text(formatTime(audioPlayer.currentTime))
                Spacer()
                Text(formatTime(audioPlayer.duration))
            }
            .font(.caption.monospacedDigit())

            HStack(spacing: 30) {

                Button {
                    if audioPlayer.isPlaying {
                        audioPlayer.pause()
                    } else {
                        audioPlayer.resume()
                    }
                } label: {
                    Image(systemName: audioPlayer.isPlaying
                          ? "pause.fill" : "play.fill")
                        .font(.title)
                }
                .disabled(audioPlayer.duration == 0)
            }
            .buttonStyle(.plain)
            
            HStack {
                Image(systemName: "speaker.fill")

                Slider(
                    value: Binding(
                        get: { Double(audioPlayer.volume) },
                        set: { audioPlayer.setVolume(Float($0)) }
                    ),
                    in: 0...1
                )

                Image(systemName: "speaker.wave.3.fill")
            }
            .padding(.horizontal)
            
            HStack(spacing: 35) {

                Button {
                    audioPlayer.toggleRepeat()
                } label: {
                    Image(systemName: "repeat.1")
                        .foregroundStyle(audioPlayer.repeatMode ? .green : .primary)
                }
                .help("Repeat current song")

                Button {
                    audioPlayer.toggleLoopAll()
                } label: {
                    Image(systemName: "repeat")
                        .foregroundStyle(audioPlayer.loopAll ? .green : .primary)
                }
                .help("Loop all songs")
            }
            .buttonStyle(.plain)
        }
        .padding()
        .background(.gray.opacity(0.1))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Download Song

    @MainActor
    private func downloadSong() async {

        isDownloading = true
        status = "Downloading..."

        defer {
            isDownloading = false
        }

        do {
            let fileURL = try await downloader.download(from: youtubeURL)

            loadSongs()

            try audioPlayer.play(url: fileURL)

            currentSong = fileURL.deletingPathExtension().lastPathComponent

            status = "Download complete!"
            youtubeURL = ""

        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }

    // MARK: - Load Songs

    private func loadSongs() {

        let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        .appendingPathComponent("Lotify/Music")

        downloadedSongs = (
            try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )
            .filter { $0.pathExtension.lowercased() == "m4a" }
            .sorted {
                $0.lastPathComponent < $1.lastPathComponent
            }
        ) ?? []
    }

    // MARK: - Play Song

    private func playSong(_ song: URL) {

        do {
            try audioPlayer.play(url: song)

            currentSong = song.deletingPathExtension().lastPathComponent

        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }

    // MARK: - Format Time

    private func formatTime(_ seconds: Double) -> String {

        let minutes = Int(seconds) / 60
        let remainingSeconds = Int(seconds) % 60

        return String(format: "%d:%02d", minutes, remainingSeconds)
    }
}


#Preview {
    ContentView()
}
