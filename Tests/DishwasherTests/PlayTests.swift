import AVFoundation
import DishwasherCore
@testable import DishwasherSimulator
import RealityKit
import SwiftUI
import XCTest

/// Plays the real game loop headlessly, with a bot moving the hand.
@MainActor
final class PlayTests: XCTestCase {
    private var game: Game!
    private var renderer: RealityRenderer!
    private var frames: EventSubscription?

    private func start(_ level: Level, _ kinds: [DishKind]? = nil, clutterCount: Int = 0, hasPan: Bool = false) throws {
        let game = Game(level: level, kinds: kinds, clutterCount: clutterCount, hasPan: hasPan)
        // Tests that want the cat invite it.
        game.untilCat = .infinity
        self.game = game
        renderer = try RealityRenderer()
        renderer.entities.append(game.kitchen.root)
        renderer.activeCamera = game.kitchen.camera
        frames = renderer.subscribe(to: SceneEvents.Update.self) { game.update($0) }
        try run(3)
    }

    private func run(_ seconds: Double) throws {
        for _ in 0..<Int(seconds * 60) {
            try renderer.update(1.0 / 60)
        }
    }

    /// Puts the cursor over a spot in the scene, as seen from the camera.
    private func point(at spot: simd_float3) {
        game.input.rayOrigin = game.kitchen.camera.position
        game.input.rayDirection = normalize(spot - game.kitchen.camera.position)
    }

    private func hold(_ key: Character, _ seconds: Double) throws {
        game.input.keys.insert(key)
        try run(seconds)
        game.input.keys.remove(key)
    }

    private func grip(_ on: Bool) throws {
        game.input.gripping = on
        try run(0.3)
    }

    /// Grabs the front edge of the rack and pushes it toward the machine.
    private func shove() throws {
        let rail = game.kitchen.rack.convert(position: [-1.5, 0.65, game.level.rackSize.z / 2], to: nil)
        point(at: rail)
        try run(0.5)
        game.input.gripping = true
        try run(0.8)
        point(at: rail + [0, 0, -1.5])
        for _ in 0..<60 where game.isPushing {
            try run(0.02)
        }
        try grip(false)
    }

    func testGrabbingTheRackWithoutPushingDoesNothing() throws {
        try start(.new, [.bowl])
        point(at: game.kitchen.rack.convert(position: [1, 0.65, 2.7], to: nil))
        try grip(true)
        try grip(false)
        XCTAssertEqual(game.state.message, "")
        XCTAssertEqual(game.kitchen.rack.position.z, Kitchen.rackHome.z, accuracy: 0.001)
        try shove()
        XCTAssert(game.state.message.contains("Nothing to wash"), game.state.message)
    }

    func testDishesSettleInTheSink() throws {
        for level in Level.allCases {
            try start(level, [.pot, .sheetPan, .plate, .bowl, .mug, .glass, .plate, .bowl])
            try run(3)
            XCTAssertEqual(game.dishes.count, 8, level.rawValue)
            XCTAssertEqual(game.state.penalty, 0, level.rawValue)
        }
    }

    private func pan() throws -> ModelEntity { try XCTUnwrap(game.clutter.first { $0.kind == .pan }).entity }

    func testThePanSettlesUnderTheDishes() throws {
        for level in Level.allCases {
            try start(level, [.pot, .sheetPan, .plate, .bowl, .mug, .glass, .plate, .bowl], hasPan: true)
            let offset = abs(try pan().position - Kitchen.sinkFloor)
            XCTAssert(offset.x < Kitchen.sinkSize.x / 2 && offset.y < 1 && offset.z < Kitchen.sinkSize.y / 2, "\(level) \(offset)")
            XCTAssertEqual(game.dishes.count, 8, level.rawValue)
            XCTAssertEqual(game.state.penalty, 0, level.rawValue)
        }
    }

    func testLeavingThePanOutIsFree() throws {
        try start(.new, [.bowl], hasPan: true)
        setInRack(game.dishes[0], x: -2)
        try run(1)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        try run(7)
        XCTAssertEqual(game.state.results, ["Bowl: Clean"])
        XCTAssertEqual(game.state.penalty, 0)
        XCTAssertEqual(game.state.score?.isSpotless, true)
    }

    func testWashingThePanRuinsIt() throws {
        try start(.new, [.bowl], hasPan: true)
        setInRack(game.dishes[0], x: -2)
        teleport(try pan(), to: Kitchen.rackHome + [1.4, 0.8, 1.2])
        try run(1.5)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        try run(7)
        XCTAssertEqual(game.state.results, ["Bowl: Clean", "Cast iron pan: Rust"])
        XCTAssertEqual(game.state.penalty, Penalty.ruined)
        XCTAssertEqual(game.state.score?.isSpotless, false)
        XCTAssertEqual(game.state.earned, [.seasoned])
        XCTAssertEqual(game.state.note, Deed.washedPan.complaint)
    }

    /// Points at a dish, clicks, carries it over, turns the wrist and lets go. Nothing else.
    private func load(_ dish: (kind: DishKind, entity: ModelEntity), x: Float, z: Float) throws {
        let p = dish.entity.position
        point(at: p)
        try run(0.5)
        try grip(true)
        try run(0.7)
        XCTAssertGreaterThan(dish.entity.position.y, p.y + 0.3, "\(dish.kind) should come up with the hand")
        try hold("a", dish.kind.isFlat ? .pi / 2 / 2.4 : .pi / 2.4)
        point(at: [x, Kitchen.rackHome.y + 0.6, z])
        try run(2.2)
        try grip(false)
        try run(1.5)
    }

    func testEveryTrimmedSoundIsBundled() {
        for name in Sounds.trims.keys {
            XCTAssertNotNil(Assets.url(name, "m4a"), name)
        }
    }

    func testEverySongIsBundledAndLoops() throws {
        for song in Song.allCases {
            Music.select(song)
            let player = try XCTUnwrap(Music.player, song.title)
            XCTAssertEqual(player.numberOfLoops, -1)
            XCTAssertGreaterThan(player.duration, 50, song.title)
            XCTAssertFalse(player.isPlaying, "choosing a song while paused shouldn't start it")
        }
    }

    func testMusicKeysWorkDuringARound() throws {
        let defaults = UserDefaults.standard
        defer { ["song", "music"].forEach(defaults.removeObject) }
        defaults.set(Song.buySomething.rawValue, forKey: "song")
        defaults.set(true, forKey: "music")
        let view = InputView()
        func press(_ key: String) throws {
            view.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)))
        }
        try press("n")
        XCTAssertEqual(defaults.string(forKey: "song"), Song.allCases[1].rawValue)
        try press("b")
        try press("b")
        XCTAssertEqual(defaults.string(forKey: "song"), Song.allCases.last?.rawValue, "wraps around")
        try press("m")
        XCTAssertFalse(defaults.bool(forKey: "music"))
    }

    func testOriginalSongIsWhole() throws {
        Music.select(.buySomething)
        let player = try XCTUnwrap(Music.player)
        XCTAssertEqual(player.duration, 88, accuracy: 0.1)
        XCTAssertEqual(player.numberOfLoops, -1)
    }

    func testSoundsAreBundled() throws {
        for name in ["plate-break", "glass-break", "gasp", "applause", "scratch", "spray", "drip", "zap", "thud", "disposal", "meow"] {
            let url = try XCTUnwrap(Assets.url(name, "m4a"), name)
            XCTAssertGreaterThan(try AVAudioPlayer(contentsOf: url).duration, 0.3, name)
        }
    }

    func testPausingStopsAFallingDishAndResumingLetsItCarryOn() throws {
        try start(.new, [.pot])
        let pot = game.dishes[0].entity
        teleport(pot, to: [-9, 9, 3])
        try run(0.3)
        let falling = try XCTUnwrap(pot.physicsMotion).linearVelocity
        XCTAssertLessThan(falling.y, -1)
        game.isPaused = true
        let (spot, time) = (pot.position, game.state.time)
        try run(2)
        XCTAssertLessThan(distance(pot.position, spot), 0.01)
        XCTAssertEqual(game.state.time, time)
        game.isPaused = false
        try run(0.05)
        XCTAssertLessThan(try XCTUnwrap(pot.physicsMotion).linearVelocity.y, falling.y, "should keep its speed")
        try run(2)
        XCTAssertLessThan(pot.position.y, 5)
        XCTAssertGreaterThan(game.state.time, time + 1)
    }

    func testCannotCloseWithNothingLoaded() throws {
        try start(.new, [.bowl])
        for _ in 0..<2 {
            try shove()
            XCTAssertEqual(game.state.phase, .playing)
            XCTAssertTrue(game.state.message.contains("Nothing to wash"), game.state.message)
        }
    }

    /// Puts a dish face down in the open front of the rack.
    private func setInRack(_ dish: (kind: DishKind, entity: ModelEntity), x: Float) {
        teleport(dish.entity, to: Kitchen.rackHome + [x, 0.7, 1.3], simd_quatf(angle: .pi, axis: [0, 0, 1]))
    }

    func testClosingWithDishesLeftOut() throws {
        try start(.new, [.bowl, .mug, .glass])
        var sounds: [String] = []
        game.onSound = { sounds.append($0) }
        setInRack(game.dishes[0], x: -2)
        try run(1)
        try shove()
        XCTAssertEqual(game.state.phase, .playing)
        XCTAssertTrue(game.state.message.contains("2 dishes still to load"), game.state.message)
        try run(6)
        XCTAssertEqual(game.state.message, "")
        try shove()
        XCTAssertEqual(game.state.phase, .playing, "the warning expires")
        XCTAssertTrue(game.state.message.contains("2 dishes still to load"), game.state.message)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)

        // One on the open door and one where it's about to come back down.
        teleport(game.dishes[1].entity, to: Kitchen.rackHome + [0, -0.2, 2])
        try run(3)
        teleport(game.dishes[2].entity, to: Kitchen.rackHome + [1, 0.5, 2])
        XCTAssertEqual(game.state.earned, [])
        try run(5)
        XCTAssertEqual(game.state.phase, .done)
        XCTAssertEqual(game.state.earned, [.goodEnough])
        XCTAssertEqual(game.state.results, ["Bowl: Clean", "Mug: Still dirty: left out", "Glass: Still dirty: left out"])
        XCTAssertEqual(game.state.penalty, 2 * Penalty.leftOut)
        XCTAssertEqual(game.state.score, Score(clean: 1, of: 3, time: game.state.total, level: .new))
        XCTAssertTrue(game.dishes[1...].allSatisfy { $0.entity.position.y > Kitchen.sinkFloor.y }, "off the door")
        XCTAssertEqual(game.state.note, Deed.leftSomeOut.complaint)
        XCTAssertNotEqual(game.state.score?.isSpotless, true)
    }

    func testWarnsAgainWhenTheNumberLeftOutChanges() throws {
        try start(.new, [.bowl, .mug, .glass])
        setInRack(game.dishes[0], x: -2)
        try run(1)
        try shove()
        setInRack(game.dishes[1], x: 0)
        try run(0.5)
        try shove()
        XCTAssertEqual(game.state.phase, .playing)
        XCTAssertTrue(game.state.message.contains("1 dish still to load"), game.state.message)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
    }

    func testEveryDishLoadsCleanWithoutTouchingHeight() throws {
        for level in [Level.new, .rental] {
            for kind in DishKind.allCases {
                try start(level, [kind])
                // A gap between tines, allowing for the Rental's lean.
                let gap: Float = level == .rental ? 3.7 : 3.9
                try load(game.dishes[0], x: kind == .pot ? 4.2 : gap, z: kind.isFlat ? -0.7 : 1.2)
                try shove()
                XCTAssertEqual(game.state.phase, .closing, "\(level) \(kind): \(game.state.message)")
                try run(7)
                XCTAssertEqual(game.state.results, ["\(kind.rawValue.capitalized): Clean"], level.rawValue)
            }
        }
    }

    func testLoadingSeveralDishesInOneRound() throws {
        try start(.new, [.plate, .plate, .bowl, .mug, .glass])
        let spots: [(Float, Float)] = [(1.7, -1.3), (3.5, -1.3), (1.7, 1.4), (3.6, 1.4), (5.4, 1.4)]
        // The plates overlap in the sink, and a click takes the upper one.
        let plates = game.dishes[..<2].sorted { $0.entity.position.y > $1.entity.position.y }
        for (dish, spot) in zip(plates + game.dishes[2...], spots) {
            try load(dish, x: spot.0, z: spot.1)
        }
        XCTAssertEqual(game.state.penalty, 0, game.state.message)
        try shove()
        try run(8)
        XCTAssertEqual(game.state.results.filter { $0.hasSuffix("Clean") }.count, 5, "\(game.state.results) \(game.state.message)")
    }

    func testBurstFaucetMakesDishesSlipUntilItsClicked() throws {
        /// Whether a bowl survives being yanked from the sink straight to the rack.
        func swing() throws -> Bool {
            let bowl = game.dishes[0].entity
            point(at: bowl.position)
            try run(0.8)
            try grip(true)
            try run(1)
            point(at: [5, Kitchen.rackHome.y + 0.6, 1.2])
            try run(2)
            let isHeld = bowl.position.x > 3
            try grip(false)
            return isHeld
        }
        try start(.seventies, [.bowl])
        game.untilLeak = 0
        try run(0.1)
        XCTAssertTrue(game.state.isBursting)
        XCTAssertFalse(try swing(), "wet")

        try start(.seventies, [.bowl])
        game.untilLeak = 0
        try run(0.1)
        point(at: Kitchen.faucet + [0, 1, 0.4])
        try grip(true)
        XCTAssertFalse(game.state.isBursting)
        try grip(false)
        XCTAssertTrue(try swing(), "dry")
    }

    func testToasterInTheSinkTripsTheBreaker() throws {
        try start(.new, [.bowl, .plate], clutterCount: 1)
        var sounds: [String] = []
        game.onSound = { sounds.append($0) }
        let toaster = game.clutter[0].entity
        point(at: toaster.position)
        try run(0.8)
        try grip(true)
        try run(1.2)
        XCTAssertFalse(game.state.isDark)
        point(at: Kitchen.sinkFloor + [0, 1, 0])
        try run(2)
        try grip(false)
        try run(1)
        XCTAssertTrue(sounds.contains("zap"), "toaster at \(toaster.position)")
        XCTAssertTrue(game.state.isDark)
        try run(3)
        XCTAssertFalse(game.state.isDark)
        XCTAssertEqual(sounds.filter { $0 == "zap" }.count, 1, "a toaster only dies once")
        XCTAssertEqual(game.state.earned, [.bathBomb], "counts mid-round")
    }

    /// Starts a round with only a radio on the counter.
    private func startRadio() throws -> ModelEntity {
        try start(.new, [.bowl])
        let radio = try XCTUnwrap(game.clutter.last)
        XCTAssertEqual(radio.kind, .radio)
        return radio.entity
    }

    func testRadioClickTogglesAndHoldCarries() throws {
        let radio = try startRadio()
        let light = try XCTUnwrap(radio.findEntity(named: "light"))
        var clicks = 0
        game.onRadioClick = { clicks += 1 }
        let spot = radio.position
        point(at: spot)
        try run(0.8)
        // After the first time, the hand is already there.
        for _ in 0..<3 {
            try grip(true)
            try grip(false)
        }
        XCTAssertEqual(clicks, 3)
        XCTAssertLessThan(distance(radio.position, spot), 0.1)
        XCTAssertTrue(light.isEnabled)
        game.isRadioOn = false
        try run(0.1)
        XCTAssertFalse(light.isEnabled)

        try grip(true)
        try run(1)
        point(at: [1.5, Kitchen.counterTop, -4.5])
        try run(2)
        XCTAssertLessThan(radio.position.x, 4, "should come along with the hand")
        try grip(false)
        XCTAssertEqual(clicks, 3, "carrying isn't clicking")
    }

    func testRadioInTheSink() throws {
        for isOn in [true, false] {
            let radio = try startRadio()
            var sounds: [String] = []
            game.onSound = { sounds.append($0) }
            game.isRadioOn = isOn
            teleport(radio, to: Kitchen.sinkFloor + [2, 1, 1])
            try run(1)
            XCTAssertTrue(game.state.isRadioDead)
            XCTAssertEqual(game.state.isDark, isOn)
            XCTAssertEqual(sounds.contains("zap"), isOn)
            XCTAssertEqual(game.state.earned, [.unplugged])
        }
    }

    func testRadioDiesOnTheFloor() throws {
        let radio = try startRadio()
        teleport(radio, to: [-3, 5, 3])
        try run(2)
        XCTAssertTrue(game.state.isRadioDead)
        XCTAssertEqual(game.state.message, Clutter.radio.epitaph)
        try run(5)
        XCTAssertNil(radio.parent, "swept up")
    }

    func testRadioCanBeWashed() throws {
        try wash(.radio)
        XCTAssertTrue(game.state.isRadioDead)
        XCTAssertEqual(game.state.results, ["Bowl: Clean", "Radio: Easy listening. Very easy."])
        XCTAssertEqual(game.state.note, Deed.killedRadio.complaint)
    }

    func testDisposalSpitsOutTheRadio() throws {
        let radio = try startRadio()
        // Out of the disposal's reach.
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-2, 0.7, 1.3])
        teleport(radio, to: Kitchen.sinkFloor + [0, 1, 0])
        try run(0.5)
        var sounds: [String] = []
        game.onSound = { sounds.append($0) }
        point(at: Kitchen.disposal + [0, 0.25, 0])
        try grip(true)
        try grip(false)
        try run(5)
        XCTAssertTrue(sounds.contains("thud"))
        XCTAssertNotNil(radio.parent)
    }

    func testDeadRadioKeysLeaveTheSettingsAlone() throws {
        let radio = try startRadio()
        teleport(radio, to: [-3, 5, 3])
        try run(2)
        let defaults = UserDefaults.standard
        let saved = ["song", "music"].map { defaults.object(forKey: $0) as? NSObject }
        let view = InputView()
        view.game = game
        for key in ["m", "n", "b"] {
            view.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)))
        }
        XCTAssertEqual(["song", "music"].map { defaults.object(forKey: $0) as? NSObject }, saved)
        XCTAssertTrue(game.state.message.contains("dead"), game.state.message)
    }

    func testDeadRadioStaysSilentUntilTheNextRound() throws {
        Music.select(.ragtime)
        let player = try XCTUnwrap(Music.player)
        player.volume = 0
        // Stopped first, so there's no record scratch.
        defer {
            player.stop()
            Music.setPlaying(false)
        }
        Music.isRadioDead = true
        Music.setPlaying(true)
        XCTAssertFalse(player.isPlaying)
        Music.isRadioDead = false
        XCTAssertTrue(player.isPlaying)
    }

    func testFaucetFillsFloatsAndOverflows() throws {
        try start(.new, [.bowl, .pot])
        let bowl = game.dishes[0].entity
        let before = bowl.position.y
        let faucet = Kitchen.faucet + [0, 1, 0.4]
        point(at: faucet)
        try grip(true)
        try grip(false)
        XCTAssertTrue(game.state.isFaucetOn)
        try run(14)
        XCTAssertEqual(game.waterDepth, Kitchen.brimming)
        XCTAssertGreaterThan(bowl.position.y, before + 0.3, "bowls float")
        XCTAssertTrue(game.isOverflowing)
        try grip(true)
        try grip(false)
        try run(6)
        XCTAssertFalse(game.state.isFaucetOn)
        XCTAssertFalse(game.isOverflowing)
        XCTAssertEqual(game.waterDepth, Kitchen.shallow)
        XCTAssertEqual(game.state.penalty, 0)
    }

    func testUntouchedOverflowBringsDownTheFloor() throws {
        // The 1974 floods the place by itself.
        try start(.seventies, [.bowl, .pot, .plate], clutterCount: 9)
        var sounds: [String] = []
        game.onSound = { sounds.append($0) }
        game.untilLeak = 0
        // About 6 s to fill the sink, then a minute of overflow.
        try run(64)
        XCTAssertEqual(game.state.phase, .playing)
        XCTAssertGreaterThan(game.floodTime, 55)
        XCTAssertTrue(game.collapse.isCracked)
        try run(4)
        XCTAssertEqual(game.state.phase, .collapsing, "\(game.floodTime)")
        let penalty = game.state.penalty
        try run(4)
        XCTAssertEqual(game.state.phase, .done)
        XCTAssertTrue(game.state.isLost)
        XCTAssertEqual(game.state.penalty, penalty)
        XCTAssertFalse(game.state.isBursting)
        XCTAssertFalse(game.isOverflowing)
        XCTAssertEqual(game.state.note, Deed.collapsed.complaint)
        XCTAssertTrue(game.state.isRadioDead, "the radio fell too")
        XCTAssertEqual(game.state.earned, [.openConcept], "falling isn't unplugging")
        XCTAssertNotEqual(game.state.score?.isSpotless, true)
        XCTAssertFalse(game.state.beats(.infinity), "a lost round is never a best time")
        XCTAssertEqual(game.state.points, 0)
        XCTAssertTrue(game.collapse.hasSettled, "everything fell")
    }

    func testTurningOffTheTapSavesTheFloor() throws {
        func turn(_ on: Bool) throws {
            point(at: Kitchen.faucet + [0, 1, 0.4])
            try grip(true)
            try grip(false)
            XCTAssertEqual(game.state.isFaucetOn, on)
        }
        try start(.new, [.bowl])
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-2, 0.7, 1.3], simd_quatf(angle: .pi, axis: [0, 0, 1]))
        var sounds: [String] = []
        game.onSound = { sounds.append($0) }
        try turn(true)
        try run(35)
        try turn(false)
        let damage = game.floodTime
        XCTAssertGreaterThan(damage, 20)
        XCTAssertLessThan(damage, 30)
        XCTAssertTrue(sounds.contains("scratch"))
        try run(40)
        XCTAssertEqual(game.state.phase, .playing)
        XCTAssertEqual(game.floodTime, damage, "a dry floor holds, but doesn't heal")

        // Closing the door in time saves it too.
        try turn(true)
        try run(12)
        XCTAssertTrue(game.isOverflowing)
        game.floodTime = Collapse.givingWay - 8
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        try run(8)
        XCTAssertEqual(game.state.phase, .done)
        XCTAssertFalse(game.state.isLost)
        XCTAssertTrue(game.state.beats(.infinity))
        XCTAssertGreaterThan(game.state.total, 60)
        XCTAssertEqual(game.state.earned, [.didTheDishes], "spotless, but slow")
    }

    func testFloodDamageAddsUp() throws {
        try start(.new, [.bowl])
        let faucet = Kitchen.faucet + [0, 1, 0.4]
        for seconds: Double in [50, 6, 33] {
            XCTAssertEqual(game.state.phase, .playing)
            point(at: faucet)
            try grip(true)
            try grip(false)
            try run(seconds)
        }
        XCTAssertTrue(game.state.isLost, "\(game.floodTime)")
    }

    func testThrownClutterLandsOnTheFloor() throws {
        try start(.new, [.bowl], clutterCount: 7)
        var sounds: [String] = []
        game.onSound = { sounds.append($0) }
        let plant = try XCTUnwrap(game.clutter.first { $0.kind == .plant }).entity
        teleport(plant, to: [-2, 6, 2])
        try run(2)
        XCTAssertNil(plant.parent, "smashed")
        XCTAssertTrue(sounds.contains("plate-break"))
        XCTAssertEqual(game.state.penalty, 0, "clutter is free")
    }

    /// Puts one of the clutter kinds in the open front of the rack, next to a clean bowl, and runs the wash.
    private func wash(_ kind: Clutter) throws {
        try start(.new, [.bowl], clutterCount: 7)
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-2, 0.7, 1.3], simd_quatf(angle: .pi, axis: [0, 0, 1]))
        let extra = try XCTUnwrap(game.clutter.first { $0.kind == kind }).entity
        teleport(extra, to: Kitchen.rackHome + [1.5, 1.2, 1.3])
        try run(1.5)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        try run(7)
        XCTAssertEqual(game.state.phase, .done)
    }

    func testThingsOnTheCounterAreNotInTheRack() throws {
        try start(.new, [.bowl], clutterCount: 7)
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-2, 0.7, 1.3], simd_quatf(angle: .pi, axis: [0, 0, 1]))
        // The front edge, right above where the rack goes.
        for (kind, entity) in game.clutter where kind != .fruit {
            teleport(entity, to: [-9, 1, 3])
            entity.isEnabled = false
        }
        let fruit = try XCTUnwrap(game.clutter.first { $0.kind == .fruit }).entity
        teleport(fruit, to: [Kitchen.rackHome.x, Kitchen.counterTop + 0.36, Kitchen.counterEdge - 0.4])
        fruit.physicsMotion = PhysicsMotionComponent()
        try run(0.2)
        try shove()
        XCTAssertGreaterThan(fruit.position.y, Kitchen.counterTop)
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        try run(7)
        XCTAssertEqual(game.state.results, ["Bowl: Clean"])
    }

    func testClutterCanBeWashed() throws {
        try wash(.plant)
        XCTAssertEqual(game.state.results, ["Bowl: Clean", "Plant: Hydrated. Traumatized."])
        XCTAssertEqual(game.state.penalty, 0)
        XCTAssertEqual(game.state.note, Deed.washedPlant.complaint)
        XCTAssertNil(game.foam)
    }

    func testDishSoapFoams() throws {
        try wash(.soap)
        XCTAssertNotNil(game.foam)
        XCTAssertEqual(game.state.score?.isSpotless, true, "clutter doesn't count")
        XCTAssertEqual(game.state.note, Deed.foamed.complaint)
        XCTAssertEqual(game.state.earned, [.bubbleTrouble, .didTheDishes, .speedCycle])
    }

    func testDishSoapInTheSinkOnlyMakesSuds() throws {
        try start(.new, [.bowl], clutterCount: 7)
        let soap = try XCTUnwrap(game.clutter.first { $0.kind == .soap }).entity
        XCTAssertNil(game.suds)
        teleport(soap, to: Kitchen.sinkFloor + [2, 1.2, 1])
        try run(1.5)
        let suds = try XCTUnwrap(game.suds)
        XCTAssert(game.state.message.contains("Suds"), game.state.message)
        XCTAssertEqual(game.state.earned, [.fashionedWay])
        XCTAssertEqual(game.state.penalty, 0)
        XCTAssertNil(game.foam, "that's for the dishwasher")

        point(at: Kitchen.faucet + [0, 1, 0.4])
        try grip(true)
        try grip(false)
        try run(5)
        XCTAssert(game.suds === suds, "once is enough")
        XCTAssertGreaterThan(game.waterDepth, Kitchen.shallow + 0.2)
        XCTAssertEqual(suds.entity.position.y, Kitchen.sinkFloor.y + game.waterDepth, accuracy: 0.01)
    }

    func testBrokenDishesCountAgainstTheScore() throws {
        try start(.rental, [.bowl, .glass])
        setInRack(game.dishes[0], x: -1.5)
        teleport(game.dishes[1].entity, to: [0, 7, 4.5])
        try run(2)
        XCTAssertEqual(game.dishes.count, 1)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        XCTAssertNil(game.state.score)
        try run(7)
        XCTAssertEqual(game.state.score, Score(clean: 1, of: 2, time: game.state.total, level: .rental))
        XCTAssertGreaterThan(game.state.points, 150)
    }

    func testDisposalEatsAGlassButNotAPot() throws {
        try start(.new, [.glass, .pot])
        let (glass, pot) = (game.dishes[0].entity, game.dishes[1].entity)
        teleport(pot, to: Kitchen.sinkFloor + [2, 1.2, 1])
        teleport(glass, to: Kitchen.sinkFloor + [-1, 1, 0])
        try run(1)
        point(at: Kitchen.disposal + [0, 0.25, 0])
        try grip(true)
        try grip(false)
        try run(6)
        XCTAssertNil(glass.parent)
        XCTAssertNotNil(pot.parent)
        XCTAssertEqual(game.state.penalty, Penalty.broken)
        XCTAssertEqual(game.state.earned, [.feedingTime])
    }

    func testDisposalGrabsTheHand() throws {
        try start(.new, [.bowl])
        let bowl = game.dishes[0].entity
        teleport(bowl, to: [6, 6, -6])
        point(at: Kitchen.sinkFloor)
        try grip(true)
        try grip(false)
        XCTAssertFalse(game.isHandCaught, "it isn't running")
        point(at: Kitchen.disposal + [0, 0.25, 0])
        try grip(true)
        try grip(false)
        point(at: Kitchen.sinkFloor)
        try grip(true)
        try grip(false)
        XCTAssertTrue(game.isHandCaught)
        // No getting away.
        let resting = bowl.position.y
        point(at: bowl.position)
        try grip(true)
        try run(1)
        XCTAssertTrue(game.isHandCaught)
        XCTAssertEqual(bowl.position.y, resting, accuracy: 0.05)
        XCTAssertNotEqual(game.kitchen.camera.position, Kitchen.cameraPosition)
        XCTAssertEqual(game.state.penalty, 0)
        try grip(false)
        try run(1.5)
        XCTAssertFalse(game.isHandCaught)
        XCTAssertTrue(game.isHandBandaged)
        XCTAssertEqual(game.kitchen.camera.position, Kitchen.cameraPosition)
        XCTAssertEqual(game.state.penalty, Penalty.caught)
        XCTAssertEqual(game.state.earned, [.handsOn])
        try grip(true)
        try run(1)
        XCTAssertGreaterThan(bowl.position.y, resting + 0.1, "and back to work")
    }

    func testDisposalSpitsOutThePan() throws {
        try start(.new, [.bowl], hasPan: true)
        teleport(game.dishes[0].entity, to: [6, 6, -6])
        let pan = try pan()
        point(at: Kitchen.disposal + [0, 0.25, 0])
        try grip(true)
        try grip(false)
        try run(6)
        XCTAssertNotNil(pan.parent)
        XCTAssertFalse(game.state.earned.contains(.feedingTime))
    }

    func testCatClearsTheCounterThenBlocksTheRack() throws {
        try start(.new, [.bowl], clutterCount: 7)
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-2, 0.7, -1.5], simd_quatf(angle: .pi, axis: [0, 0, 1]))
        // What it pushes can land in the rack, so count what is still up on the counter.
        func onCounter() -> Int { game.clutter.filter { $0.entity.position.y > Kitchen.counterTop }.count }
        let before = onCounter()
        game.untilCat = 0
        for _ in 0..<60 where game.cat?.mood != .napping {
            try run(0.5)
        }
        let cat = try XCTUnwrap(game.cat)
        XCTAssertEqual(cat.mood, .napping)
        XCTAssertLessThan(onCounter(), before, "pushed something off")
        try shove()
        XCTAssertEqual(game.state.phase, .playing)

        point(at: cat.entity.position + [0, 0.9, 0])
        try grip(true)
        try grip(false)
        XCTAssertEqual(cat.mood, .leaving)
        XCTAssertFalse(game.state.earned.contains(.notMyCat), "it was shooed")
        try run(5)
        XCTAssertNil(game.cat)
        // Anything it pushed into the rack would jam the door. Disabled, so they can't knock each other back in.
        for (_, entity) in game.clutter {
            teleport(entity, to: [-9, 1, 3])
            entity.isEnabled = false
        }
        try run(0.5)
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
    }

    func testCatGetsNoCreditForTheRadio() throws {
        // The radio is the only thing up there to push.
        try start(.new, [.bowl], clutterCount: 0)
        game.untilCat = 0
        for _ in 0..<60 where !game.state.isRadioDead {
            try run(0.5)
        }
        XCTAssertTrue(game.state.isRadioDead)
        XCTAssertEqual(game.state.earned, [])
    }

    /// Waits for the cat to settle in the rack, picks it up, and lets go of it over there.
    private func dropCat(at spot: simd_float3) throws -> Cat {
        try start(.new, [.bowl])
        // Out of the cat's reach, or it would push the radio off.
        teleport(try XCTUnwrap(game.clutter.last).entity, to: [-11, Kitchen.counterTop + 0.7, -6])
        game.untilCat = 0
        for _ in 0..<60 where game.cat?.mood != .napping {
            try run(0.5)
        }
        let cat = try XCTUnwrap(game.cat)
        point(at: cat.entity.position + [0, 0.9, 0])
        try run(0.5)
        try grip(true)
        try run(1)
        XCTAssertEqual(cat.mood, .held)
        point(at: spot)
        try run(2)
        XCTAssertGreaterThan(cat.entity.position.y, Kitchen.counterTop, "clear of the counter")
        try grip(false)
        return cat
    }

    func testCatInTheSink() throws {
        let cat = try dropCat(at: Kitchen.sinkFloor + [0, 1, 0])
        XCTAssertEqual(cat.mood, .landing)
        try run(0.6)
        XCTAssertEqual(cat.mood, .leaving)
        XCTAssertEqual(game.state.earned, [.seekHelp])
        XCTAssert(game.state.message.contains("WRONG"), game.state.message)
        XCTAssertEqual(game.state.penalty, 0)
        try run(3)
        XCTAssertNil(game.cat, "gone, in one piece")

        setInRack(game.dishes[0], x: -2)
        try run(1)
        try shove()
        try run(9)
        XCTAssertEqual(game.state.note, Deed.soakedCat.complaint)
    }

    func testCatShowsOffFirst() throws {
        try start(.new, [.bowl])
        teleport(try XCTUnwrap(game.clutter.last).entity, to: [-11, Kitchen.counterTop + 0.7, -6])
        game.untilCat = 0
        try run(0.1)
        let cat = try XCTUnwrap(game.cat)
        cat.isShameless = true
        for _ in 0..<60 where cat.mood != .showingOff {
            try run(0.5)
        }
        try run(1)
        XCTAssertEqual(cat.mood, .showingOff)
        XCTAssertLessThan(cat.entity.convert(direction: [0, 0, 1], to: nil).z, -0.95, "its back is turned")
        try run(4)
        XCTAssertEqual(cat.mood, .napping)
    }

    func testCatPutDownAnywhereElseJustLeaves() throws {
        for spot: simd_float3 in [[4, Kitchen.counterTop, -6], [3, Kitchen.counterTop, 1]] {
            let cat = try dropCat(at: spot)
            try run(0.6)
            XCTAssertEqual(cat.mood, .leaving)
            XCTAssertEqual(game.state.earned, [])
            try run(5)
            XCTAssertNil(game.cat)
        }
    }

    func testCatFinishesItsNap() throws {
        try start(.new, [.bowl])
        game.untilCat = 0
        for _ in 0..<60 where game.cat?.mood != .napping {
            try run(0.5)
        }
        XCTAssertEqual(game.cat?.mood, .napping)
        try run(13)
        XCTAssertFalse(game.state.earned.contains(.notMyCat))
        try run(1.5)
        XCTAssertEqual(game.cat?.mood, .leaving)
        XCTAssertTrue(game.state.earned.contains(.notMyCat))
    }

    func testSpotlessOnThe1974() throws {
        try start(.seventies, [.bowl])
        game.untilLeak = .infinity
        setInRack(game.dishes[0], x: -2)
        try run(1)
        for _ in 0..<3 {
            try shove()
            try run(1)
        }
        XCTAssertEqual(game.state.phase, .closing, game.state.message)
        try run(7)
        XCTAssertEqual(game.state.earned, [.didTheDishes, .likeThis, .speedCycle], "\(game.state.results)")
    }

    func testBreakingThreeDishes() throws {
        try start(.new, [.glass, .glass, .glass])
        for broken in 1...3 {
            teleport(game.dishes[0].entity, to: [0, 7, 4.5])
            try run(2)
            XCTAssertEqual(game.dishes.count, 3 - broken)
            XCTAssertEqual(game.state.earned, broken == 3 ? [.greekWedding] : [])
        }
        XCTAssertEqual(game.state.phase, .playing)
    }

    func testEscapeClosesTheAchievements() throws {
        var isClosed = false
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 600), styleMask: .titled, backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: AchievementList(earned: []) { isClosed = true })
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        let escape = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        XCTAssertTrue(window.performKeyEquivalent(with: escape))
        XCTAssertTrue(isClosed)
    }

    func testNightSwapsTheLights() async {
        await Assets.loadKitchenLights()
        XCTAssertNotNil(Assets.kitchenLight(isNight: true))
        XCTAssertNotNil(Assets.picture("window-day"))
        XCTAssertNotNil(Assets.picture("window-night"))
        let kitchen = Kitchen(level: .new)
        let sun = kitchen.sunlight(share: 1).intensity
        kitchen.setNight(true)
        XCTAssertLessThan(kitchen.sunlight(share: 1).intensity, sun)
        kitchen.setNight(false)
        XCTAssertEqual(kitchen.sunlight(share: 1).intensity, sun)
    }

    func testDishesSkateOnThePuddle() throws {
        func slide(leaking: Bool) throws -> Float {
            try start(.rental, [.sheetPan])
            game.untilLeak = leaking ? 0 : .infinity
            try run(20)
            let pan = game.dishes[0].entity
            teleport(pan, to: Kitchen.puddle + [0, 0.4, 0])
            pan.physicsMotion = PhysicsMotionComponent(linearVelocity: [-3, 0, 0])
            try run(0.7)
            return Kitchen.puddle.x - pan.position.x
        }
        XCTAssertGreaterThan(try slide(leaking: true), try slide(leaking: false) + 0.7)
    }

    func testClutterStaysPutUntilKnockedOff() throws {
        for level in Level.allCases {
            try start(level, [.bowl], clutterCount: level.clutterCount)
            let clutter = game.clutter.map(\.entity)
            // The radio is extra.
            XCTAssertEqual(clutter.count, level.clutterCount + 1, level.rawValue)
            XCTAssertTrue(clutter.allSatisfy { $0.position.y > Kitchen.counterTop }, level.rawValue)
            teleport(clutter[0], to: [-3, 5, 3])
            try run(6)
            XCTAssertNil(clutter[0].parent, "swept up")
            XCTAssertEqual(game.clutter.count, level.clutterCount)
            let radio = try XCTUnwrap(game.clutter.last).entity.position
            XCTAssertLessThan(distance(simd_float2(radio.x, radio.z), Clutter.radioSpot), 0.1, "the radio's spot stays clear")
        }
    }

    private func teleport(_ node: ModelEntity, to position: simd_float3, _ orientation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) {
        node.position = position
        node.orientation = orientation
        node.resetPhysicsTransform()
    }

    func testDroppingAGlassFromHighUpShattersIt() throws {
        try start(.new, [.glass])
        teleport(game.dishes[0].entity, to: [0, 7, 4.5])
        try run(2)
        XCTAssertTrue(game.dishes.isEmpty)
        XCTAssertEqual(game.state.penalty, Penalty.broken)
    }

    func testPotOnTheFloorComesBackToTheSink() throws {
        try start(.new, [.pot])
        let pot = game.dishes[0].entity
        teleport(pot, to: [0, 2, 5])
        try run(4)
        XCTAssertEqual(game.state.penalty, Penalty.dropped)
        XCTAssertLessThan(pot.position.x, -1)
        XCTAssertGreaterThan(pot.position.y, Kitchen.sinkFloor.y)
    }

    func testPotHandleJamsTheDoor() throws {
        try start(.new, [.pot])
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [2, 1, 1.2])
        try run(1)
        try shove()
        XCTAssertEqual(game.state.phase, .playing)
        XCTAssertTrue(game.state.message.contains("sticking out"), game.state.message)
    }

    func testThe1974FightsBack() throws {
        try start(.seventies, [.pot])
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-1.2, 1, 1.2])
        try run(1)
        for _ in 0..<2 {
            try shove()
            XCTAssertEqual(game.state.phase, .playing, "the rack sticks")
            try run(1)
        }
        try shove()
        XCTAssertEqual(game.state.phase, .closing, game.state.message)

        try start(.seventies, [.pot, .bowl])
        game.untilLeak = .infinity
        teleport(game.dishes[0].entity, to: Kitchen.rackHome + [-1.2, 1, 1.2])
        try run(1)
        for expected in ["still to load", "stuck", "stuck"] {
            try shove()
            XCTAssertEqual(game.state.phase, .playing)
            XCTAssertTrue(game.state.message.contains(expected), game.state.message)
            try run(1)
        }
        try shove()
        XCTAssertEqual(game.state.phase, .closing, "warned once, then three shoves: \(game.state.message)")

        try start(.seventies, [.pot])
        game.untilLeak = .infinity
        try run(17.2)
        XCTAssertEqual(game.state.message, "SLAM!")
    }

    func testDraggingAimsTheHandUnderTheCursor() throws {
        game = Game(level: .new, kinds: [.mug])
        let view = InputView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
        view.game = game
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: NSPoint(x: 640, y: 400), modifierFlags: [], timestamp: 0,
                windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseDragged(with: try event(.leftMouseDragged))
        XCTAssertTrue(game.input.gripping)
        // The middle of the view is the point the camera looks at.
        let look = Kitchen.cameraTarget
        let hit = game.input.rayOrigin + game.input.rayDirection * distance(look, game.input.rayOrigin)
        XCTAssertLessThan(distance(hit, look), 0.01)
        view.mouseUp(with: try event(.leftMouseUp))
        XCTAssertFalse(game.input.gripping)
    }

    func testGrimeStaysOnTheSheetPan() {
        // It lands somewhere else every time.
        for _ in 0..<50 {
            let bounds = DishKind.sheetPan.makeEntity().visualBounds(relativeTo: nil)
            XCTAssertLessThan(bounds.max.z, 1.1)
            XCTAssertGreaterThan(bounds.min.z, -1.1)
        }
    }

    func testLogoLoads() {
        XCTAssertGreaterThan(RootView.logo.size.width, 0)
    }
}
