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

private extension NSColor {
    convenience init(rgb: Int) {
        func part(_ shift: Int) -> CGFloat { CGFloat(rgb >> shift & 0xFF) / 255 }
        self.init(red: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}

/// The emoji skin tones, in the order of their slider.
enum SkinTone: Int, CaseIterable {
    case yellow, light, mediumLight, medium, mediumDark, dark

    var name: String {
        switch self {
        case .yellow: "Yellow"
        case .light: "Light"
        case .mediumLight: "Medium-light"
        case .medium: "Medium"
        case .mediumDark: "Medium-dark"
        case .dark: "Dark"
        }
    }

    var color: NSColor {
        let rgb = switch self {
        case .yellow: 0xFFCC4D
        case .light: 0xF7DECE
        case .mediumLight: 0xF3D2A2
        case .medium: 0xD5AB88
        case .mediumDark: 0xAF7E57
        case .dark: 0x7C533E
        }
        return NSColor(rgb: rgb)
    }
}

/// In the order of their slider.
enum ShirtColor: Int, CaseIterable {
    case red, orange, yellow, green, blue, purple, pink, white, gray, black

    var name: String { "\(self)".capitalized }

    var color: NSColor {
        let rgb = switch self {
        case .red: 0xB83333
        case .orange: 0xD9702B
        case .yellow: 0xE0B53A
        case .green: 0x3F8F4F
        case .blue: 0x2F62B0
        case .purple: 0x74459E
        case .pink: 0xE07FA6
        case .white: 0xF5F2EB
        case .gray: 0x85888C
        case .black: 0x26262A
        }
        return NSColor(rgb: rgb)
    }
}

struct HandLook: Equatable {
    static let sideKey = "left hand"
    static let toneKey = "skin tone"
    static let shirtKey = "shirt color"

    var isLeft = false
    var tone = SkinTone.yellow
    var shirt = ShirtColor.red

    static var saved: HandLook {
        let defaults = UserDefaults.standard
        return HandLook(
            isLeft: defaults.bool(forKey: sideKey),
            tone: SkinTone(rawValue: defaults.integer(forKey: toneKey)) ?? .yellow,
            shirt: ShirtColor(rawValue: defaults.integer(forKey: shirtKey)) ?? .red
        )
    }
}

/// The back of the player's hand.
struct HandPicture: View {
    let look: HandLook

    var body: some View {
        ZStack {
            part(width: 10, height: 26).rotationEffect(.degrees(-45)).offset(x: -19, y: 8)
            ForEach(0..<4) { finger in
                part(width: 9, height: 32).offset(x: CGFloat(finger) * 9 - 13.5, y: -13)
            }
            part(width: 36, height: 32).offset(y: 12)
        }
        .frame(width: 64, height: 64)
        .scaleEffect(x: look.isLeft ? -1 : 1)
        .accessibilityHidden(true)
    }

    private func part(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: look.tone.color))
            .stroke(Color(red: 0.09, green: 0.2, blue: 0.31), lineWidth: 1.5)
            .frame(width: width, height: height)
    }
}

/// Reaches up to the wrist of the `HandPicture` in the row above.
struct SleevePicture: View {
    let color: NSColor

    var body: some View {
        RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: color))
            .stroke(Color(red: 0.09, green: 0.2, blue: 0.31), lineWidth: 1.5)
            .frame(width: 30, height: 50)
            .frame(width: 64, height: 26, alignment: .bottom)
            .accessibilityHidden(true)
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
    @AppStorage(HandLook.sideKey) private var isLeft = false
    @AppStorage(HandLook.toneKey) private var tone = 0
    @AppStorage(HandLook.shirtKey) private var shirt = 0

    private var look: HandLook {
        HandLook(isLeft: isLeft, tone: SkinTone(rawValue: tone) ?? .yellow, shirt: ShirtColor(rawValue: shirt) ?? .red)
    }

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
                GridRow {
                    Text("Hand")
                    Picker("Hand", selection: $isLeft) {
                        Text("Left").tag(true)
                        Text("Right").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                GridRow {
                    Text("Skin tone")
                    HStack {
                        Slider(value: Binding { Double(tone) } set: { tone = Int($0) }, in: 0...Double(SkinTone.allCases.count - 1), step: 1)
                            .accessibilityLabel("Skin tone")
                            .accessibilityValue(look.tone.name)
                        HandPicture(look: look)
                    }
                }
                GridRow {
                    Text("Shirt color")
                    HStack {
                        Slider(value: Binding { Double(shirt) } set: { shirt = Int($0) }, in: 0...Double(ShirtColor.allCases.count - 1), step: 1)
                            .accessibilityLabel("Shirt color")
                            .accessibilityValue(look.shirt.name)
                        SleevePicture(color: look.shirt.color)
                    }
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
