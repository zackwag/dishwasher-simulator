import AppKit
import AVFoundation

/// Raw values are the bundled files' names.
enum Song: String, CaseIterable, Identifiable {
    case buySomething = "buy-something"
    case mustard
    case catchySwing = "catchy-swing"
    case bossaNova = "bossa-nova"
    case ragtime
    case funkedUp = "funked-up"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .buySomething: "Buy Something!"
        case .mustard: "Which Brand Of Mustard Shall I Buy"
        case .catchySwing: "Catchy Swing"
        case .bossaNova: "Bossa Nova"
        case .ragtime: "Ragtime! Jazz"
        case .funkedUp: "Funked Up"
        }
    }
}

@MainActor
enum Music {
    private(set) static var player: AVAudioPlayer?
    private static var isOn = false
    private static var resume: Task<Void, Never>?
    /// Silent until the next round, whatever the settings say.
    static var isRadioDead = false {
        didSet {
            guard isRadioDead != oldValue else {
                return
            }
            resume?.cancel()
            if isRadioDead {
                scratch()
            } else if isOn {
                player?.play()
            }
        }
    }

    /// These change the saved settings, which the app watches.
    static func togglePlaying() {
        let isMusicOn = UserDefaults.standard.object(forKey: "music") as? Bool ?? true
        UserDefaults.standard.set(!isMusicOn, forKey: "music")
    }

    static func skip(_ steps: Int) {
        let songs = Song.allCases
        let current = UserDefaults.standard.string(forKey: "song").flatMap(Song.init) ?? .buySomething
        let next = (songs.firstIndex(of: current)! + steps + songs.count) % songs.count
        UserDefaults.standard.set(songs[next].rawValue, forKey: "song")
    }

    /// Loads a song from its start, and carries on playing if the last one was.
    static func select(_ song: Song) {
        let wasPlaying = player?.isPlaying == true
        player?.stop()
        player = Assets.url(song.rawValue, "m4a").flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.numberOfLoops = -1
        updateVolume()
        if wasPlaying {
            player?.play()
        }
    }

    /// Kept under the effects.
    static func updateVolume() {
        player?.volume = Volume.saved(Volume.music) * 0.7
    }

    static func setPlaying(_ isPlaying: Bool) {
        isOn = isPlaying
        resume?.cancel()
        if isPlaying, !isRadioDead {
            player?.play()
        } else {
            scratch()
        }
    }

    /// Stops dead for a moment of stunned silence.
    static func interrupt() {
        scratch()
        resume?.cancel()
        resume = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled, isOn, !isRadioDead {
                player?.play()
            }
        }
    }

    private static func scratch() {
        if player?.isPlaying == true {
            player?.pause()
            Sounds.play("scratch")
        }
    }
}

@MainActor
enum Sounds {
    /// Evens out the loudest recordings.
    static let trims: [String: Float] = ["meow": 0.55, "plate-break": 0.65, "gasp": 0.75, "glass-break": 0.85, "scratch": 0.85]
    private static var playing: [AVAudioPlayer] = []
    private static let spray: AVAudioPlayer? = {
        let player = Assets.url("spray", "m4a").flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.numberOfLoops = -1
        return player
    }()

    static func setWater(volume: Float) {
        if volume > 0 {
            spray?.volume = volume * Volume.saved(Volume.effects)
            spray?.play()
        } else {
            spray?.stop()
        }
    }

    /// Plays a bundled recording, or failing that a macOS system sound.
    static func play(_ name: String, volume: Float = 1) {
        let loudness = volume * Volume.saved(Volume.effects) * trims[name, default: 1]
        guard let url = Assets.url(name, "m4a"), let player = try? AVAudioPlayer(contentsOf: url) else {
            // Copied because a shared NSSound won't overlap itself.
            let sound = NSSound(named: name)?.copy() as? NSSound
            sound?.volume = loudness
            sound?.play()
            return
        }
        // A player falls silent once released, so hold on to it until it's done.
        playing.removeAll { !$0.isPlaying }
        playing.append(player)
        player.volume = loudness
        // The crowd needs a beat to notice.
        player.play(atTime: player.deviceCurrentTime + (name == "gasp" ? 0.35 : 0))
        if name.hasSuffix("-break") || name == "zap" {
            Music.interrupt()
        }
    }
}
