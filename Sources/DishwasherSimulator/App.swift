import DishwasherCore
import RealityKit
import SwiftUI

@main
struct DishwasherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("music") private var isMusicOn = true
    @AppStorage("song") private var song = Song.buySomething
    @AppStorage("night") private var isNight = false
    @AppStorage(Volume.music) private var musicVolume = Volume.standard

    var body: some SwiftUI.Scene {
        Window("Dishwasher Simulator", id: "main") {
            RootView().frame(minWidth: 960, minHeight: 600)
                .onChange(of: song, initial: true) { Music.select(song) }
                .onChange(of: isMusicOn, initial: true) { Music.setPlaying(isMusicOn) }
                .onChange(of: musicVolume) { Music.updateVolume() }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Options…") { NotificationCenter.default.post(name: .showOptions, object: nil) }.keyboardShortcut(",")
            }
            CommandGroup(before: .toolbar) {
                Toggle("Dark Mode", isOn: $isNight).keyboardShortcut("l", modifiers: [])
            }
            CommandMenu("Music") {
                Button(isMusicOn ? "Pause" : "Play") { Music.togglePlaying() }.keyboardShortcut("m", modifiers: [])
                Button("Next Song") { Music.skip(1) }.keyboardShortcut("n", modifiers: [])
                Button("Previous Song") { Music.skip(-1) }.keyboardShortcut("b", modifiers: [])
                SongPicker(song: $song).pickerStyle(.inline)
            }
        }
    }
}

struct StickyNote: View {
    let text: String
    let author: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text)
            Text("- \(author)").frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.custom("Marker Felt", size: 21))
        .foregroundStyle(.black)
        .padding(20)
        .frame(width: 270)
        .background(Color(red: 1, green: 0.92, blue: 0.45))
        .shadow(radius: 6, y: 4)
        .rotationEffect(.degrees(3))
    }
}

struct AchievementPopup: View {
    let achievement: Achievement

    var body: some View {
        Text("Achievement: \(achievement.rawValue)")
            .foregroundStyle(.black)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Color(red: 1, green: 0.92, blue: 0.45), in: RoundedRectangle(cornerRadius: 8))
            .compositingGroup()
            .shadow(radius: 4, y: 2)
            .allowsHitTesting(false)
    }
}

struct AchievementList: View {
    let earned: Set<Achievement>
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Text("Achievements").font(.largeTitle.bold())
            LazyVGrid(columns: [GridItem(.fixed(340)), GridItem(.fixed(340))], spacing: 18) {
                ForEach(Achievement.allCases, id: \.self) { achievement in
                    let isEarned = earned.contains(achievement)
                    VStack(alignment: .leading) {
                        Text(achievement.rawValue).font(.title3.bold())
                        Text(isEarned ? achievement.how : "Not yet.")
                    }
                    .foregroundStyle(.black.opacity(isEarned ? 1 : 0.6))
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Button("Back", action: onClose).keyboardShortcut(.cancelAction)
        }
    }
}

struct SongPicker: View {
    @Binding var song: Song

    var body: some View {
        Picker("Song", selection: $song) {
            ForEach(Song.allCases) { Text($0.title).tag($0) }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` has no bundle, so ask to be a normal app with a window.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

extension View {
    /// In the opposite color. SwiftUI can't stroke text, so this puts copies all around behind it.
    func outlined() -> some View {
        background {
            ForEach(0..<16) { step in
                let angle = Double(step) * .pi / 8
                self.offset(x: 2 * cos(angle), y: 2 * sin(angle))
            }
            .colorInvert()
            .accessibilityHidden(true)
        }
    }
}

struct RootView: View {
    static let logo = Assets.url("logo", "svg").flatMap(NSImage.init(contentsOf:)) ?? NSImage()

    @State private var game: Game?
    @State private var state = Snapshot()
    @State private var isRecord = false
    @State private var isPointsRecord = false
    /// Waiting to pop up, one at a time.
    @State private var popups: [Achievement] = []
    /// Going through the dishes one at a time, before the results.
    @State private var isRevealing = false
    @State private var isListing = false
    @State private var isShowingOptions = false
    @State private var isAskingToRestart = false
    @AppStorage(HandLook.sideKey) private var isLeftHanded = false
    @AppStorage(HandLook.toneKey) private var skinTone = 0
    @AppStorage(HandLook.shirtKey) private var shirtColor = 0
    /// The speed when the options opened, to tell whether it changed.
    @State private var oldSpeed = HandSpeed.verySnappy
    @AppStorage("music") private var isMusicOn = true
    @AppStorage("song") private var song = Song.buySomething
    @AppStorage("night") private var isNight = false

    var body: some View {
        content.disabled(isShowingOptions)
            .overlay {
                if isShowingOptions {
                    options
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showOptions)) { _ in showOptions() }
            .onChange(of: isShowingOptions) { game?.isPaused = $1 }
            .onChange(of: isLeftHanded) { game?.handLook = HandLook.saved }
            .onChange(of: skinTone) { game?.handLook = HandLook.saved }
            .onChange(of: shirtColor) { game?.handLook = HandLook.saved }
            .onChange(of: waterVolume) { Sounds.setWater(volume: $1) }
            .onChange(of: game != nil && state.isRadioDead) { Music.isRadioDead = $1 }
            .onChange(of: isMusicOn) { game?.isRadioOn = $1 }
            .onChange(of: game == nil) { popups = [] }
    }

    private var waterVolume: Float {
        if game == nil || isShowingOptions {
            return 0
        }
        return state.isBursting ? 0.5 : state.isFaucetOn ? 0.25 : 0
    }

    @ViewBuilder
    private var content: some View {
        if let game {
            GameView(game: game, isPaused: isShowingOptions, onExit: leave, onRestart: { start(game.level) })
                .id(ObjectIdentifier(game))
                .overlay {
                    // A single fade each way: flickering lights could trigger seizures.
                    Color.black.opacity(state.isDark ? 0.85 : 0).allowsHitTesting(false)
                        .animation(state.isDark ? .easeOut(duration: 0.2).delay(0.4) : .easeOut(duration: 0.8), value: state.isDark)
                }
                .ignoresSafeArea()
                .overlay { hud(game.level) }
        } else {
            Group {
                if isListing {
                    AchievementList(earned: Achievement.earned) { isListing = false }
                } else {
                    menu
                }
            }
            .foregroundStyle(.black)
            .buttonStyle(.bordered)
            .environment(\.colorScheme, .light)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.96, green: 0.86, blue: 0.68))
        }
    }

    private var options: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            Group {
                if isAskingToRestart, let game {
                    RestartCard(old: game.speed, new: HandSpeed.saved, onRestart: { start(game.level) }, onKeep: hideOptions)
                } else {
                    OptionsCard(isMidRound: isMidRound, onClose: closeOptions, onRestart: { game.map { start($0.level) } }) {
                        game = nil
                        hideOptions()
                    }
                }
            }
            .foregroundStyle(.black)
            .buttonStyle(.bordered)
            .padding(28)
            .background(Color(red: 0.96, green: 0.86, blue: 0.68), in: RoundedRectangle(cornerRadius: 16))
            .environment(\.colorScheme, .light)
        }
    }

    private func showResults() {
        guard isRevealing else {
            return
        }
        isRevealing = false
        Sounds.play(state.score?.isSpotless == true ? "applause" : "gasp")
    }

    private var isMidRound: Bool { game != nil && state.phase != .done }

    private func showOptions() {
        if !isShowingOptions {
            oldSpeed = HandSpeed.saved
            isShowingOptions = true
        }
    }

    private func closeOptions() {
        // A round keeps the hand it started with, so its results mean something.
        if isMidRound, HandSpeed.saved != oldSpeed, HandSpeed.saved != game?.speed {
            isAskingToRestart = true
        } else {
            hideOptions()
        }
    }

    private func hideOptions() {
        isShowingOptions = false
        isAskingToRestart = false
    }

    /// Pauses a round, or goes back to the menu from a finished one.
    private func leave() {
        if isMidRound {
            showOptions()
        } else if isRevealing {
            showResults()
        } else {
            game = nil
        }
    }

    private var menu: some View {
        VStack(spacing: 18) {
            Image(nsImage: Self.logo).resizable().scaledToFit().frame(maxWidth: 640)
                .accessibilityLabel("Dishwasher Simulator. Load it. Shove it. Regret it.")
            ForEach(Level.allCases) { level in
                Button { start(level) } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(level.rawValue).font(.title2.bold())
                            Text(level.blurb)
                        }
                        Spacer()
                        VStack(alignment: .trailing) {
                            if let best = Self.bestTime(level) {
                                Text("Best \(clock(best))")
                            }
                            if let best = Self.bestPoints(level) {
                                Text("\(String(best)) points")
                            }
                        }
                        .monospacedDigit()
                    }
                    .padding(8)
                    .frame(width: 520)
                }
            }
            HStack {
                Button(isMusicOn ? "Pause" : "Play", systemImage: isMusicOn ? "pause.fill" : "play.fill") { isMusicOn.toggle() }
                    .labelStyle(.iconOnly)
                SongPicker(song: $song).frame(width: 360)
                Button("Achievements \(Achievement.earned.count)/\(Achievement.allCases.count)") { isListing = true }
                Button("Options", action: showOptions)
            }
            Text("""
            Point at something and hold click to grab it. Let go to drop it. Click the faucet, the red button and the radio to use them.
            A / D: roll wrist   W / S: tilt wrist   To close: grab the front edge of the rack and push it in
            M: play or pause music   N / B: next or previous song   R: restart   L: dark mode   Esc: pause and options
            """)
            .multilineTextAlignment(.center)
            Text("Plates go on edge. Everything else goes face down.").bold()
        }
    }

    private func hud(_ level: Level) -> some View {
        VStack {
            HStack(alignment: .top) {
                Text(level.rawValue)
                Spacer()
                VStack(alignment: .trailing) {
                    Text(clock(state.time)).font(.largeTitle.bold())
                    if state.penalty > 0 {
                        Text("+\(Int(state.penalty))s penalties").foregroundStyle(.red)
                    }
                }
                .monospacedDigit()
            }
            .overlay(alignment: .top) {
                if let next = popups.first {
                    AchievementPopup(achievement: next)
                        .task(id: next) {
                            Sounds.play("Pop", volume: 0.4)
                            if (try? await Task.sleep(for: .seconds(3))) != nil {
                                // Quitting may have cleared them already.
                                popups.removeAll { $0 == next }
                            }
                        }
                }
            }
            Text(state.message).font(.title.bold()).foregroundStyle(state.isDark || isNight ? .white : .black)
                // It crosses the window, which is neither light nor dark.
                .outlined()
            Spacer()
            if isRevealing {
                Reveal(results: state.results, level: level, onDone: showResults)
                Spacer()
            } else if state.phase == .done {
                HStack(spacing: 32) {
                    results(level)
                    StickyNote(text: state.note, author: state.isLost ? "downstairs" : "your roommate")
                }
                Spacer()
            } else {
                Text("Hold click to grab   A/D roll   W/S tilt   Push the rack to close   M play/pause   N/B skip song   L dark mode   R restart   Esc pause")
            }
        }
        .foregroundStyle(isNight ? .white : .black)
        .font(.headline)
        .padding(24)
        .allowsHitTesting(state.phase == .done)
    }

    private func results(_ level: Level) -> some View {
        VStack(spacing: 8) {
            Text(state.isLost ? "The floor gave way" : isRecord ? "New best: \(clock(state.total))" : "Final time: \(clock(state.total))")
                .font(.title.bold())
            Text((isPointsRecord ? "New best: " : "") + "\(state.points) points").font(.title3.bold())
            if let score = state.score {
                Text(score.sum).font(.callout)
            }
            if let game {
                Text("Hand: \(game.speed.rawValue)").font(.callout)
            }
            VStack(spacing: 4) {
                ForEach(Array(state.results.enumerated()), id: \.offset) { Text($1).fontWeight(.regular) }
            }
            HStack {
                Button("Again") { start(level) }.keyboardShortcut(.defaultAction)
                Button("Menu") { game = nil }
            }
        }
        .foregroundStyle(.black)
        .padding(24)
        .background(.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 16))
        .environment(\.colorScheme, .light)
    }

    private func start(_ level: Level) {
        let next = Game(level: level, speed: HandSpeed.saved)
        next.handLook = HandLook.saved
        hideOptions()
        state = Snapshot()
        isRecord = false
        isPointsRecord = false
        isRevealing = false
        next.isRadioOn = isMusicOn
        next.onRadioClick = { Music.togglePlaying() }
        next.onSound = { Sounds.play($0) }
        next.onChange = { snapshot in
            if snapshot.phase == .done, state.phase != .done {
                (isRecord, isPointsRecord) = Self.saveRecords(snapshot, level)
                // There's nothing to grade without a floor.
                isRevealing = !snapshot.isLost
                if snapshot.isLost {
                    Sounds.play("gasp")
                }
            }
            if snapshot.earned != state.earned {
                popups += Achievement.earn(snapshot.earned)
            }
            state = snapshot
        }
        game = next
    }

    /// Saves whichever bests this round beat, and says which.
    static func saveRecords(_ round: Snapshot, _ level: Level) -> (time: Bool, points: Bool) {
        let isBestTime = round.beats(bestTime(level) ?? .infinity)
        if isBestTime {
            UserDefaults.standard.set(round.total, forKey: "best.\(level.rawValue)")
        }
        let isBestPoints = round.points > bestPoints(level) ?? 0
        if isBestPoints {
            UserDefaults.standard.set(round.points, forKey: "points.\(level.rawValue)")
        }
        return (isBestTime, isBestPoints)
    }

    static func bestTime(_ level: Level) -> Float? {
        UserDefaults.standard.object(forKey: "best.\(level.rawValue)") as? Float
    }

    static func bestPoints(_ level: Level) -> Int? {
        UserDefaults.standard.object(forKey: "points.\(level.rawValue)") as? Int
    }
}

func clock(_ seconds: Float) -> String {
    // Rounded before it's split, or 59.96 would show as 0:60.0.
    let tenths = Int((seconds * 10).rounded())
    return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
}

struct GameView: View {
    let game: Game
    let isPaused: Bool
    let onExit: () -> Void
    let onRestart: () -> Void
    @State private var frames: EventSubscription?
    @State private var reflection: Reflection?
    @AppStorage("night") private var isNight = false

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            await Assets.loadKitchenLights()
            setNight(&content)
            content.add(game.kitchen.root)
            let reflection = Reflection(of: game.kitchen)
            self.reflection = reflection
            frames = content.subscribe(to: SceneEvents.Update.self) { [weak reflection] event in
                game.update(event)
                Task { @MainActor in reflection?.update(deltaTime: event.deltaTime) }
            }
        } update: { content in
            // Runs nearly every frame, so only touch the lights when they change.
            if game.kitchen.isNight != isNight {
                setNight(&content)
                reflection?.relight(game.kitchen)
            }
        }
        .onDisappear {
            // Otherwise RealityKit keeps the finished round alive, still simulating behind the new one.
            frames?.cancel()
            frames = nil
            reflection = nil
            game.kitchen.root.removeFromParent()
        }
        .overlay { InputLayer(game: game, isPaused: isPaused, onExit: onExit, onRestart: onRestart) }
    }

    private func setNight(_ content: inout RealityViewCameraContent) {
        game.kitchen.setNight(isNight)
        if let light = Assets.kitchenLight(isNight: isNight) {
            content.environment = .skybox(light)
        }
    }
}

struct InputLayer: NSViewRepresentable {
    let game: Game
    let isPaused: Bool
    let onExit: () -> Void
    let onRestart: () -> Void

    func makeNSView(context: Context) -> InputView {
        let view = InputView()
        view.game = game
        view.onExit = onExit
        view.onRestart = onRestart
        return view
    }

    func updateNSView(_ view: InputView, context: Context) {
        if view.isPaused, !isPaused {
            // The options had the keyboard.
            view.window?.makeFirstResponder(view)
        }
        view.isPaused = isPaused
    }
}

/// An invisible layer over the scene that turns AppKit events into `Input`.
final class InputView: NSView {
    weak var game: Game?
    var isPaused = false
    var onExit: () -> Void = {}
    var onRestart: () -> Void = {}

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: nil)
        guard let window else {
            return
        }
        window.makeFirstResponder(self)
        // Key-up events never arrive once another window has focus.
        NotificationCenter.default.addObserver(self, selector: #selector(letGo), name: NSWindow.didResignKeyNotification, object: window)
    }

    @objc private func letGo() {
        game?.input.keys = []
        game?.input.gripping = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    private func aim(_ event: NSEvent) {
        game?.aim(at: convert(event.locationInWindow, from: nil), in: bounds.size)
    }

    override func mouseMoved(with event: NSEvent) { aim(event) }
    override func mouseDragged(with event: NSEvent) { aim(event) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        aim(event)
        game?.input.gripping = true
    }

    override func mouseUp(with event: NSEvent) {
        game?.input.gripping = false
    }

    override func keyDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.command), let key = event.charactersIgnoringModifiers?.lowercased().first else {
            super.keyDown(with: event)
            return
        }
        if event.isARepeat || isPaused {
            return
        }
        if "mnb".contains(key), let game, game.state.isRadioDead {
            game.mournRadio()
            return
        }
        switch key {
        case "\u{1b}": onExit()
        case "r": onRestart()
        // Unmodified keys get here before the menu's shortcuts do.
        case "m": Music.togglePlaying()
        case "n": Music.skip(1)
        case "b": Music.skip(-1)
        case "l": UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "night"), forKey: "night")
        default: game?.input.keys.insert(key)
        }
    }

    override func keyUp(with event: NSEvent) {
        guard let key = event.charactersIgnoringModifiers?.lowercased().first else {
            return
        }
        game?.input.keys.remove(key)
    }
}
