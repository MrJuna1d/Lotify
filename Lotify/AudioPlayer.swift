//
//  AudioPlayer.swift
//  Lotify
//
//  Created by Junaid JAved on 21/12/2026.
//


import Foundation
import AVFoundation
import Combine

@MainActor
final class AudioPlayer: ObservableObject {
    private var player: AVAudioPlayer?
    private var timerTask: Task<Void, Never>?

    var onSongFinished: (() -> Void)?
    private var hasHandledCompletion = false

    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var volume: Float = 1.0
    @Published var repeatMode = false
    @Published var loopAll = false

    func play(url: URL) throws {
        stop()

        player = try AVAudioPlayer(contentsOf: url)
        player?.volume = volume
        player?.prepareToPlay()
        player?.play()

        hasHandledCompletion = false
        duration = player?.duration ?? 0
        isPlaying = true

        startTimer()
    }

    func setVolume(_ value: Float) {
        volume = value
        player?.volume = value
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
    }

    func resume() {
        guard let player else { return }

        player.play()
        isPlaying = true
        startTimer()
    }

    func stop() {
        stopTimer()

        player?.stop()
        player = nil

        currentTime = 0
        duration = 0
        isPlaying = false
        hasHandledCompletion = false
    }

    func seek(to time: Double) {
        player?.currentTime = time
        currentTime = time
    }

    func toggleRepeat() {
        repeatMode.toggle()
        loopAll = false
        player?.numberOfLoops = repeatMode ? -1 : 0
    }

    func toggleLoopAll() {
        loopAll.toggle()
        repeatMode = false
        player?.numberOfLoops = 0
    }

    private func startTimer() {
        stopTimer()

        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))

                guard !Task.isCancelled,
                      let self,
                      let player = self.player else {
                    return
                }

                self.currentTime = player.currentTime

                if !player.isPlaying &&
                    player.duration > 0 &&
                    player.currentTime >= player.duration {

                    self.isPlaying = false
                    self.stopTimer()

                    if !self.hasHandledCompletion {
                        self.hasHandledCompletion = true
                        self.onSongFinished?()
                    }

                    return
                }
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }
}
