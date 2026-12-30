import DishwasherCore
import SwiftUI

/// What to shout about a line of the results, such as "Bowl: Clean". Clutter has its own punchlines already.
func cheers(for line: String) -> [String] {
    let parts = line.components(separatedBy: ": ")
    let name = parts[0].lowercased()
    if name == "broken" {
        let count = parts[1] == "1" ? "1 dish" : "\(parts[1]) dishes"
        return ["Rest in pieces, \(count).", "\(count) down the drain."]
    }
    switch Verdict(rawValue: parts.dropFirst().joined(separator: ": ")) {
    case .clean: return ["Yay! Clean \(name)!", "Ooh, shiny \(name)!", "Look at that \(name) sparkle!"]
    case .grossWater: return ["Eww, \(name) soup.", "Anyone thirsty? No?"]
    case .blocked: return ["Aww, dirty \(name).", "The \(name) needed some space."]
    case .flat: return ["Aww, dirty \(name).", "The \(name) slept through it."]
    case .leftOut: return ["You forgot the \(name)!", "No bath for the \(name)."]
    case nil: return [line]
    }
}

/// Grades one dish at a time while the points add up. A click skips to the end.
struct Reveal: View {
    let results: [String]
    let level: Level
    let onDone: () -> Void
    @State private var cheer = ""
    @State private var line = ""
    @State private var clean = 0

    var body: some View {
        ZStack {
            Button(action: onDone) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel("Skip")
            VStack(spacing: 10) {
                VStack(spacing: 10) {
                    Text(cheer).font(.system(size: 44, weight: .heavy))
                    Text(cheer == line ? " " : line).font(.title3)
                }
                .id(line)
                .transition(.scale(scale: 0.4).combined(with: .opacity))
                Text("\(Int(Float(clean) * Score.perDish * level.multiplier)) points")
                    .font(.title.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("Click to skip").font(.callout)
            }
            .foregroundStyle(.black)
            .multilineTextAlignment(.center)
            .padding(28)
            .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
            .allowsHitTesting(false)
        }
        .task {
            for next in results {
                let isClean = next.hasSuffix(": \(Verdict.clean.rawValue)")
                withAnimation(.bouncy(duration: 0.3)) {
                    line = next
                    cheer = cheers(for: next).randomElement() ?? next
                    clean += isClean ? 1 : 0
                }
                Sounds.play(isClean ? "Pop" : "thud")
                guard (try? await Task.sleep(for: .seconds(0.9))) != nil else {
                    return
                }
            }
            onDone()
        }
    }
}
