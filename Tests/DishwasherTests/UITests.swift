import AppKit
import DishwasherCore
@testable import DishwasherSimulator
import RealityKit
import SwiftUI
import XCTest

/// Plays through the real screens, in a window that's never shown.
@MainActor
final class UITests: XCTestCase {
    private struct Missing: Error {
        let what: String
        let texts: [String]
    }

    private static let settings = ["music", "song", "night", "achievements", HandSpeed.key, HandLook.sideKey, HandLook.toneKey, HandLook.shirtKey, Volume.effects, Volume.music] + Level.allCases.flatMap { ["best.\($0.rawValue)", "points.\($0.rawValue)"] }
    private let defaults = UserDefaults.standard
    private var saved: [String: Any] = [:]
    private var window: NSWindow!
    private var renderer: RealityRenderer?
    private var frames: EventSubscription?

    override func setUp() async throws {
        for key in Self.settings {
            saved[key] = defaults.object(forKey: key)
            defaults.removeObject(forKey: key)
        }
        NSApplication.shared.setActivationPolicy(.prohibited)
        // SwiftUI only describes its views, which is how these tests read and press them, when something like VoiceOver asks.
        NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
    }

    override func tearDown() async throws {
        frames = nil
        renderer = nil
        window?.contentView = nil
        window = nil
        for key in Self.settings {
            defaults.set(saved[key], forKey: key)
        }
    }

    // MARK: Driving the app

    private func launch() throws {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RootView().frame(width: 1280, height: 800))
        try wait("the menu") { shows("Plates go on edge") }
    }

    private func spin(_ seconds: Double) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private func wait(_ what: String, until isDone: () -> Bool) throws {
        for _ in 0..<500 where !isDone() {
            spin(0.02)
        }
        if !isDone() {
            throw Missing(what: what, texts: texts())
        }
    }

    /// What VoiceOver would find on screen.
    private func elements(in parent: AnyObject? = nil) -> [AnyObject] {
        guard let parent = parent ?? window.contentView else {
            return []
        }
        let children = (parent.accessibilityChildren?() ?? []) as [AnyObject]
        return children + children.flatMap { elements(in: $0) }
    }

    private func text(of element: AnyObject) -> String {
        let label: String? = element.accessibilityLabel?() ?? nil
        let value: Any? = element.accessibilityValue?() ?? nil
        return label ?? value as? String ?? ""
    }

    private func texts() -> [String] { elements().map(text) }

    private func shows(_ words: String) -> Bool { texts().contains { $0.contains(words) } }

    private func press(_ button: String) throws {
        let match = elements().first { $0.accessibilityRole?() == .button && text(of: $0).hasPrefix(button) }
        XCTAssertEqual(try XCTUnwrap(match, button).accessibilityPerformPress?(), true, button)
    }

    private func find<V: NSView>(_ type: V.Type, in view: NSView? = nil) -> V? {
        guard let view = view ?? window.contentView else {
            return nil
        }
        return view as? V ?? view.subviews.lazy.compactMap { self.find(type, in: $0) }.first
    }

    /// The round on screen.
    private var game: Game? { find(InputView.self)?.game }

    /// Waits for a round other than this one, and keeps it quiet.
    @discardableResult
    private func nextRound(after old: Game? = nil) throws -> Game {
        try wait("a new round") { game != nil && game !== old }
        let next = try XCTUnwrap(game)
        next.onSound = { _ in }
        next.untilCat = .infinity
        next.untilLeak = .infinity
        return next
    }

    private func start(_ level: Level) throws -> Game {
        try press(level.rawValue)
        return try nextRound()
    }

    private func key(_ key: String, isDown: Bool) throws {
        window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
            with: isDown ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)))
    }

    private func tap(_ name: String) throws {
        try key(name, isDown: true)
        try key(name, isDown: false)
    }

    /// Leaves a round by way of the options.
    private func quit() throws {
        try tap("\u{1b}")
        try wait("the options") { shows("Paused") }
        try press("Quit to Menu")
    }

    private func mouse(_ type: NSEvent.EventType, at spot: simd_float3, in game: Game) throws {
        let camera = game.kitchen.camera
        let seen = camera.convert(position: spot, from: nil)
        let slope = tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        let scale: Float = 400 / slope / -seen.z
        let x = CGFloat(640 + seen.x * scale)
        let y = CGFloat(400 + seen.y * scale)
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        // A hidden window doesn't pass on mouse events itself.
        let view = window.contentView?.hitTest(event.locationInWindow)
        switch type {
        case .leftMouseDown: view?.mouseDown(with: event)
        case .leftMouseDragged: view?.mouseDragged(with: event)
        case .leftMouseUp: view?.mouseUp(with: event)
        default: view?.mouseMoved(with: event)
        }
    }

    /// Takes the kitchen out of the window, where it runs in real time if at all, to play it as fast as it'll go.
    private func takeOver(_ game: Game) throws {
        // Until the view has loaded, it could still take the kitchen back.
        try wait("the kitchen") { game.kitchen.root.scene != nil }
        find(ARView.self)?.removeFromSuperview()
        let renderer = try RealityRenderer()
        renderer.entities.append(game.kitchen.root)
        renderer.activeCamera = game.kitchen.camera
        frames = renderer.subscribe(to: SceneEvents.Update.self) { game.update($0) }
        self.renderer = renderer
    }

    private func run(_ seconds: Double) throws {
        for _ in 0..<Int(seconds * 60) {
            try renderer?.update(1.0 / 60)
        }
    }

    /// Drops the toaster in the sink, without anything there to land on and stay dry.
    private func bathe(_ game: Game) throws {
        game.dishes.forEach { $0.entity.isEnabled = false }
        game.clutter.first { $0.kind == .pan }?.entity.isEnabled = false
        try XCTUnwrap(game.clutter.first { $0.kind == .toaster }).entity.position = Kitchen.sinkFloor + [0, 1, 0]
    }

    /// Puts every dish in the rack and shoves it shut with the mouse.
    private func finish(_ game: Game) throws {
        try takeOver(game)
        try run(3)
        // Twice, because one that had just hit the floor gets sent back to the sink.
        for _ in 0..<2 {
            for dish in game.dishes {
                dish.entity.physicsBody?.mode = .static
                dish.entity.orientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
                dish.entity.position = Kitchen.rackHome + [0, 1.2, 0]
            }
            try run(1.5)
        }
        let rail = game.kitchen.rack.convert(position: [-1.5, 0.65, game.level.rackSize.z / 2], to: nil)
        try mouse(.mouseMoved, at: rail, in: game)
        try run(0.5)
        try mouse(.leftMouseDown, at: rail, in: game)
        try run(0.8)
        try mouse(.leftMouseDragged, at: rail + [0, 0, -1.5], in: game)
        try run(1)
        try mouse(.leftMouseUp, at: rail + [0, 0, -1.5], in: game)
        try run(8)
        XCTAssertEqual(game.state.phase, .done, game.state.message)
    }

    private func screenshot() throws -> NSBitmapImageRep {
        let view = try XCTUnwrap(window.contentView)
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return image
    }

    // MARK: Tests

    func testMenuOffersLevelsAndSongsUnderTheLogo() throws {
        try launch()
        for level in Level.allCases {
            XCTAssert(shows(level.rawValue) && shows(level.blurb), level.rawValue)
        }
        XCTAssertFalse(shows("Best"))
        XCTAssert(shows(Song.buySomething.title))
        let logo = try XCTUnwrap(elements().first { $0.accessibilityRole?() == .image })
        XCTAssert(text(of: logo).hasPrefix("Dishwasher Simulator"))

        let frame = window.convertFromScreen(try XCTUnwrap(logo.accessibilityFrame?()))
        XCTAssertGreaterThan(min(frame.width / 300, frame.height / 100), 1)
        let picture = try screenshot()
        let scale = CGFloat(picture.pixelsWide) / 1280
        var painted = 0
        var total = 0
        for x in stride(from: frame.minX, to: frame.maxX, by: 5) {
            for y in stride(from: frame.minY, to: frame.maxY, by: 5) {
                let color = picture.colorAt(x: Int(x * scale), y: Int((800 - y) * scale))?.usingColorSpace(.sRGB)
                let blue = try XCTUnwrap(color).blueComponent
                total += 1
                // The menu behind it is cream.
                painted += abs(blue - 0.68) > 0.15 ? 1 : 0
            }
        }
        XCTAssertGreaterThan(Double(painted) / Double(total), 0.2)
    }

    func testLevelButtonsStartTheirLevel() throws {
        try launch()
        for level in Level.allCases {
            let game = try start(level)
            XCTAssertEqual(game.level, level)
            XCTAssert(shows(level.rawValue) && !shows("Plates go on edge"), "the menu should make way for the round")
            try quit()
            try wait("the menu") { shows("Plates go on edge") }
            XCTAssertNil(find(InputView.self))
        }
    }

    func testRestartDealsNewDishes() throws {
        try launch()
        let old = try start(.rental)
        try tap("r")
        let new = try nextRound(after: old)
        XCTAssertEqual(new.level, .rental)
        XCTAssertLessThan(new.state.time, 0.5)
    }

    func testDarkModeKey() throws {
        try launch()
        let game = try start(.new)
        XCTAssertFalse(game.kitchen.isNight)
        try tap("l")
        XCTAssert(defaults.bool(forKey: "night"))
        try wait("the night") { game.kitchen.isNight }
        try tap("l")
        try wait("the day") { !game.kitchen.isNight }
    }

    func testMusicKeysAndControls() throws {
        try launch()
        try press("Pause")
        try wait("the play button") { shows("Play") }
        XCTAssertFalse(defaults.bool(forKey: "music"))
        _ = try start(.new)
        try tap("m")
        XCTAssert(defaults.bool(forKey: "music"))
        try tap("n")
        try tap("n")
        try tap("b")
        try quit()
        try wait("the next song") { shows(Song.allCases[1].title) }
        XCTAssert(shows("Pause"))
    }

    func testHandControls() throws {
        try launch()
        let game = try start(.new)
        let spot: simd_float3 = Kitchen.cameraTarget + [2, 0, 1]
        try mouse(.leftMouseDown, at: spot, in: game)
        XCTAssert(game.input.gripping)
        let miss = length(cross(spot - game.input.rayOrigin, game.input.rayDirection))
        XCTAssertLessThan(miss, 0.05, "the hand should aim at the cursor")
        try mouse(.leftMouseUp, at: spot, in: game)
        XCTAssertFalse(game.input.gripping)
        for turn in ["a", "d", "w", "s"] {
            try key(turn, isDown: true)
            XCTAssertEqual(game.input.keys, [Character(turn)])
            try key(turn, isDown: false)
            XCTAssertEqual(game.input.keys, [])
        }
    }

    func testLosingFocusLetsGo() throws {
        try launch()
        let game = try start(.new)
        try mouse(.leftMouseDown, at: Kitchen.cameraTarget, in: game)
        try key("a", isDown: true)
        XCTAssert(game.input.gripping)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertFalse(game.input.gripping)
        XCTAssertEqual(game.input.keys, [])
    }

    func testResultsAndANewBest() throws {
        defaults.set(Float(9999), forKey: "best.\(Level.new.rawValue)")
        try launch()
        XCTAssert(shows("Best 166:39"))
        let game = try start(.new)
        try finish(game)
        try wait("the first dish") { shows("Click to skip") }
        XCTAssertFalse(shows("New best: "), "the dishes come first")
        XCTAssert(cheers(for: game.state.results[0]).contains { shows($0) }, "\(texts())")
        // Long enough to sit through.
        try wait("the results") { shows("New best: ") }
        XCTAssertFalse(shows("Click to skip"))
        XCTAssertFalse(game.state.note.isEmpty)
        XCTAssert(shows(game.state.note), "the roommate should leave the note")
        XCTAssert(shows("\(game.state.points) points"))
        XCTAssert(shows("Hand: Very snappy"))
        for line in game.state.results {
            XCTAssert(shows(line), line)
        }
        let best = try XCTUnwrap(texts().first { $0.hasPrefix("New best: ") }).dropFirst("New best: ".count)
        XCTAssertEqual(defaults.float(forKey: "best.\(Level.new.rawValue)"), game.state.total)
        try press("Menu")
        try wait("the new best on the menu") { shows("Best \(best)") }
    }

    func testASlowerRoundIsNoRecord() throws {
        defaults.set(Float(1.5), forKey: "best.\(Level.new.rawValue)")
        defaults.set(99999, forKey: "points.\(Level.new.rawValue)")
        try launch()
        let game = try start(.new)
        try finish(game)
        try wait("the first dish") { shows("Click to skip") }
        try press("Skip")
        try wait("the results") { shows("Final time: ") }
        XCTAssertFalse(shows("New best"))
        XCTAssertEqual(defaults.float(forKey: "best.\(Level.new.rawValue)"), 1.5)
        XCTAssertEqual(defaults.integer(forKey: "points.\(Level.new.rawValue)"), 99999)
        try press("Again")
        let next = try nextRound(after: game)
        XCTAssertEqual(next.level, .new)
        XCTAssertLessThan(next.state.time, 0.5)
        XCTAssertFalse(shows("Final time"))
    }

    func testEscapePausesTheRound() throws {
        try launch()
        let game = try start(.new)
        try tap("\u{1b}")
        try wait("the options") { shows("Paused") }
        XCTAssert(game.isPaused)
        try press("Resume")
        try wait("the round") { !shows("Paused") }
        XCTAssertFalse(game.isPaused)
        XCTAssert(self.game === game)
    }

    func testANewHandSpeedWaitsForTheNextRound() throws {
        try launch()
        let game = try start(.new)
        XCTAssertEqual(game.speed, .verySnappy)
        try tap("\u{1b}")
        try wait("the options") { shows("Paused") }
        defaults.set(HandSpeed.sluggish.rawValue, forKey: HandSpeed.key)
        try press("Resume")
        try wait("the question") { shows("Restart with the new hand speed?") }
        XCTAssert(game.isPaused)
        try press("Keep Playing")
        try wait("the round") { !game.isPaused }
        XCTAssertEqual(game.speed, .verySnappy)

        // Only asks again after another change.
        try tap("\u{1b}")
        try wait("the options") { shows("Paused") }
        try press("Resume")
        try wait("the round") { !game.isPaused }
        try tap("\u{1b}")
        try wait("the options") { shows("Paused") }
        defaults.set(HandSpeed.butterfingers.rawValue, forKey: HandSpeed.key)
        try press("Resume")
        try wait("the question") { shows("Restart with the new hand speed?") }
        try press("Restart")
        let next = try nextRound(after: game)
        XCTAssertEqual(next.speed, .butterfingers)
        XCTAssertFalse(next.isPaused)
        XCTAssertFalse(shows("Restart with the new hand speed?"))
    }

    func testTheHandChangesRightAway() throws {
        defaults.set(99, forKey: HandLook.toneKey)
        defaults.set(99, forKey: HandLook.shirtKey)
        try launch()
        let game = try start(.new)
        XCTAssertEqual(game.handLook, HandLook(isLeft: false, tone: .yellow, shirt: .red), "choices that don't exist are the first ones")
        try tap("\u{1b}")
        try wait("the options") { shows("Shirt color") }
        defaults.set(true, forKey: HandLook.sideKey)
        defaults.set(SkinTone.dark.rawValue, forKey: HandLook.toneKey)
        try wait("the new hand") { game.handLook == HandLook(isLeft: true, tone: .dark) }
        defaults.set(ShirtColor.blue.rawValue, forKey: HandLook.shirtKey)
        try wait("the new shirt") { game.handLook.shirt == .blue }
        try press("Resume")
        try wait("the round") { !game.isPaused }
        XCTAssert(self.game === game, "only a new speed asks to restart")
    }

    func testOptionsOpenFromTheMenu() throws {
        try launch()
        try press("Options")
        try wait("the options") { shows("Hand speed") }
        XCTAssertFalse(shows("Resume"))
        try press("Done")
        try wait("the menu") { !shows("Hand speed") }
    }

    func testAchievementsPopUpAndAreListed() throws {
        try launch()
        let game = try start(.new)
        try takeOver(game)
        try bathe(game)
        try run(0.5)
        try wait("the pop-up") { shows("Achievement: Bath Bomb") }
        try quit()
        try wait("the count") { shows("Achievements 1/16") }
        try press("Achievements")
        try wait("the list") { shows(Achievement.bathBomb.how) }
        XCTAssert(shows(Achievement.fullSet.rawValue) && !shows(Achievement.fullSet.how))
        try press("Back")
        try wait("the menu") { shows("Plates go on edge") }
    }

    func testBlownBreakerDarkensTheScreen() throws {
        try launch()
        let game = try start(.new)
        try takeOver(game)
        try run(0.2)
        /// The kitchen's gone, so whatever covers the middle of the window is the blackout.
        func shade() throws -> CGFloat {
            let image = try screenshot()
            return try XCTUnwrap(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)).alphaComponent
        }
        XCTAssertLessThan(try shade(), 0.1)
        try bathe(game)
        try run(0.5)
        XCTAssert(game.state.isDark)
        try wait("the lights go out") { (try? shade()) ?? 0 > 0.7 }
        try run(3)
        try wait("the lights come back") { (try? shade()) ?? 1 < 0.1 }
    }
}
