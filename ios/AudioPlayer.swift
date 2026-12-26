//
//  AudioPlayer.swift
//  Lotify
//
//  Created by Junaid JAved on 26/12/2026.
//


//
//  AudioPlayer.swift
//  Lotify
//
//  Created by Junaid JAved on 21/12/2026.
//



import Foundation
import AVFoundation
import Foundation
import Combine

@MainActor
final class AudioPlayer: ObservableObject {

    private var player: AVAudioPlayer?
    private var timer: Timer?
    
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
        player?.prepareToPlay()
        player?.play()
        player?.volume = volume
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
    }

    func resume() {
        player?.play()
        isPlaying = true
    }

    func stop() {
        player?.stop()
        player = nil

        timer?.invalidate()
        timer = nil

        currentTime = 0
        duration = 0
        isPlaying = false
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
        timer?.invalidate()

        timer = Timer.scheduledTimer(
            withTimeInterval: 0.5,
            repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }

                guard let player = self.player else { return }

                self.currentTime = player.currentTime

                if !player.isPlaying && player.currentTime >= player.duration {
                    self.isPlaying = false
                    self.timer?.invalidate()

                    if !self.hasHandledCompletion {
                        self.hasHandledCompletion = true
                        self.onSongFinished?()
                    }
                }
            }
        }
    }
}
