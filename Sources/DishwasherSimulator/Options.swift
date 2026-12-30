import SwiftUI

/// Raw values are shown to the player, and saved.
enum HandSpeed: String, CaseIterable, Identifiable {
    case sluggish = "Sluggish"
    case snappy = "Snappy"
    case verySnappy = "Very snappy"
    case butterfingers = "Butterfingers"

    static let key = "hand speed"
    static var saved: HandSpeed { UserDefaults.standard.string(forKey: key).flatMap(HandSpeed.init) ?? .verySnappy }

    var id: String { rawValue }

    /// How hard the hand chases its target.
    var chase: Float {
        switch self {
        case .sluggish: 6
        case .snappy, .butterfingers: 10
        case .verySnappy: 12
        }
    }

    /// How fast it gets up to speed.
    var response: Float {
        switch self {
        case .sluggish: 9
        case .snappy, .butterfingers: 20
        case .verySnappy: 30
        }
    }

    /// Much over 15 and a dish falls so far behind that it slips out, which is the point of butterfingers.
    func limit(isCarrying: Bool) -> Float {
        switch self {
        case .sluggish: 15
        case .snappy: isCarrying ? 15 : 30
        case .verySnappy: isCarrying ? 15 : 40
        case .butterfingers: 30
        }
    }
}

/// Sound volumes, from 0 to 1.
enum Volume {
    static let effects = "effects volume"
    static let music = "music volume"
    static let standard = 0.5

    static func saved(_ key: String) -> Float {
        Float(UserDefaults.standard.object(forKey: key) as? Double ?? standard)
    }
}

extension Notification.Name {
    static let showOptions = Notification.Name("showOptions")
}

struct OptionsCard: View {
    let isMidRound: Bool
    let onClose: () -> Void
    let onRestart: () -> Void
    let onQuit: () -> Void
    @AppStorage(Volume.effects) private var effects = Volume.standard
    @AppStorage(Volume.music) private var music = Volume.standard
    @AppStorage(HandSpeed.key) private var speed = HandSpeed.verySnappy

    var body: some View {
        VStack(spacing: 20) {
            Text(isMidRound ? "Paused" : "Options").font(.largeTitle.bold())
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 14) {
                GridRow {
                    Text("Effects")
                    Slider(value: $effects, in: 0...1) { isDragging in
                        if !isDragging {
                            Sounds.play("meow")
                        }
                    }
                    .accessibilityLabel("Effects volume")
                }
                GridRow {
                    Text("Music")
                    Slider(value: $music, in: 0...1).accessibilityLabel("Music volume")
                }
                GridRow {
                    Text("Hand speed")
                    Picker("Hand speed", selection: $speed) {
                        ForEach(HandSpeed.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                }
            }
            HStack {
                Button(isMidRound ? "Resume" : "Done", action: onClose).keyboardShortcut(.cancelAction)
                if isMidRound {
                    Button("Restart", action: onRestart)
                    Button("Quit to Menu", action: onQuit)
                }
            }
        }
        .frame(width: 380)
    }
}

/// Asks before throwing away a round.
struct RestartCard: View {
    let old: HandSpeed
    let new: HandSpeed
    let onRestart: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text("Restart with the new hand speed?").font(.title.bold())
            Text("This round started with \(old.rawValue). If you keep playing, \(new.rawValue) starts with the next one.")
                .multilineTextAlignment(.center)
            HStack {
                Button("Restart", action: onRestart)
                Button("Keep Playing", action: onKeep).keyboardShortcut(.cancelAction)
            }
        }
        .frame(width: 380)
    }
}
