import DishwasherCore
@testable import DishwasherSimulator
import simd
import XCTest

final class RulesTests: XCTestCase {
    func testCheers() {
        XCTAssert(cheers(for: "Sheet Pan: Clean").contains("Yay! Clean sheet pan!"))
        XCTAssert(cheers(for: "Pot: Still dirty: stacked against another dish").contains("Aww, dirty pot."))
        XCTAssert(cheers(for: "Mug: Still dirty: left out").contains("You forgot the mug!"))
        XCTAssert(cheers(for: "Broken: 1").contains("Rest in pieces, 1 dish."))
        XCTAssert(cheers(for: "Broken: 3").contains("3 dishes down the drain."))
        XCTAssertEqual(cheers(for: "Plant: Hydrated. Traumatized."), ["Plant: Hydrated. Traumatized."])
    }

    private let onEdge = simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
    private let faceDown = simd_quatf(angle: .pi, axis: [0, 0, 1])

    func testOrientationDecidesCleanliness() {
        XCTAssertEqual(judge([Dish(.bowl)]), [.grossWater])
        XCTAssertEqual(judge([Dish(.bowl, orientation: faceDown)]), [.clean])
        XCTAssertEqual(judge([Dish(.plate)]), [.flat])
        XCTAssertEqual(judge([Dish(.plate, orientation: onEdge)]), [.clean])
    }

    func testStackedDishesBlockEachOther() {
        let nested = [Dish(.mug, orientation: faceDown), Dish(.mug, at: [0.05, 0.3, 0], orientation: faceDown)]
        XCTAssertEqual(judge(nested), [.blocked, .blocked])
        let neighbors = [Dish(.mug, orientation: faceDown), Dish(.mug, at: [1, 0, 0], orientation: faceDown)]
        XCTAssertEqual(judge(neighbors), [.clean, .clean])
        let platesInTines = [Dish(.plate, orientation: onEdge), Dish(.plate, at: [0.6, 0, 0], orientation: onEdge)]
        XCTAssertEqual(judge(platesInTines), [.clean, .clean])
    }

    func testDoorJamsOnWhateverSticksOut() {
        for level in Level.allCases {
            XCTAssertTrue(level.doorClears(Dish(.plate, at: [0, 1.2, 0], orientation: onEdge)), level.rawValue)
            XCTAssertTrue(level.doorClears(Dish(.pot, at: [-1, 0.5, 0])), level.rawValue)
            XCTAssertFalse(level.doorClears(Dish(.pot, at: [level.rackSize.x / 2 - 1.1, 0.5, 0])), level.rawValue)
            let handleUp = Dish(.pot, at: [0, 1.2, 0], orientation: onEdge)
            XCTAssertFalse(level.doorClears(handleUp), level.rawValue)
        }
    }

    func testRandomDishesAlwaysFillTheCount() {
        var rng = SystemRandomNumberGenerator()
        for level in Level.allCases {
            for _ in 0..<200 {
                XCTAssertEqual(level.randomDishes(using: &rng).count, level.dishCount)
            }
        }
    }

    func testPointsAddUp() {
        func points(_ clean: Int, _ dishes: Int, _ time: Float, _ level: Level = .new) -> Int {
            Score(clean: clean, of: dishes, time: time, level: level).points
        }
        XCTAssertEqual(points(6, 6, 100), 600 + 200 + 200)
        XCTAssertEqual(points(6, 6, 300), 800)
        XCTAssertEqual(points(6, 6, 1000), 800, "slow, but never negative")
        XCTAssertEqual(points(3, 6, 100), 300 + 100, "half the dishes, half the speed bonus")
        XCTAssertEqual(points(0, 6, 10), 0)
        let rusty = Score(clean: 6, of: 6, time: 100, level: .new, isPanRuined: true)
        XCTAssertEqual(rusty.points, 600 + 200, "speed, but not spotless")
        XCTAssertFalse(rusty.isSpotless)
        XCTAssertEqual(points(7, 7, 100, .rental), 1650)
        XCTAssertEqual(points(8, 8, 100, .seventies), 2400)
        XCTAssertEqual(points(6, 7, 100.4, .rental), 1157, "1156.6 before rounding")
        XCTAssertFalse(Score(clean: 5, of: 6, time: 10, level: .new).isSpotless)
        XCTAssertEqual(Score(clean: 7, of: 7, time: 116.6, level: .rental).sum, "700 clean + 200 spotless + 183.4 speed, x1.5 for The Rental")
        XCTAssertEqual(Score(clean: 1, of: 8, time: 400, level: .seventies).sum, "100 clean, x2 for The 1974")
    }

    func testClosingEarlyNeverBeatsFinishing() {
        for level in Level.allCases {
            for broken in 0...2 {
                let whole = level.dishCount - broken
                for loaded in 1..<whole {
                    let left = Float(whole - loaded)
                    for time in stride(from: Float(5), through: 600, by: 5) {
                        let closing = time + Float(broken) * Penalty.broken
                        let early = Score(clean: loaded, of: level.dishCount, time: closing + left * Penalty.leftOut, level: level)
                        for perDish: Float in [3, 15, 30, 60, 120] {
                            let full = Score(clean: whole, of: level.dishCount, time: closing + left * perDish, level: level)
                            XCTAssertGreaterThan(full.points, early.points, "\(level) \(broken) broken, \(loaded) loaded at \(time), \(perDish) each")
                        }
                    }
                }
            }
        }
    }

    /// Runs with these defaults empty, and puts them back.
    @MainActor
    private func borrowDefaults(_ keys: [String], _ body: @MainActor () -> Void) {
        let defaults = UserDefaults.standard
        let saved = keys.map { defaults.object(forKey: $0) }
        keys.forEach(defaults.removeObject)
        body()
        for (key, value) in zip(keys, saved) {
            defaults.set(value, forKey: key)
        }
    }

    @MainActor
    func testBestTimeAndBestPointsAreSeparate() {
        borrowDefaults(["best.The New One", "points.The New One"]) {
            // As saved before there were points.
            UserDefaults.standard.set(Float(61.25), forKey: "best.The New One")
            XCTAssertEqual(RootView.bestTime(.new), 61.25)
            XCTAssertNil(RootView.bestPoints(.new))

            @MainActor func save(_ clean: Int, _ time: Float) -> [Bool] {
                let round = Snapshot(time: time, score: Score(clean: clean, of: 6, time: time, level: .new))
                let isRecord = RootView.saveRecords(round, .new)
                return [isRecord.time, isRecord.points]
            }
            XCTAssertEqual(save(6, 100), [false, true])
            XCTAssertEqual(RootView.bestTime(.new), 61.25)
            XCTAssertEqual(save(1, 50), [true, false])
            XCTAssertEqual(RootView.bestTime(.new), 50)
            XCTAssertEqual(RootView.bestPoints(.new), 1000)

            let lost = RootView.saveRecords(Snapshot(time: 1, isLost: true), .new)
            XCTAssertFalse(lost.time || lost.points)
            XCTAssertEqual(RootView.bestTime(.new), 50)
            XCTAssertEqual(RootView.bestPoints(.new), 1000)
        }
    }

    @MainActor
    func testAchievementsAreEarnedOnce() {
        borrowDefaults(["achievements"]) {
            XCTAssertEqual(Achievement.earn([]), [])
            XCTAssertNil(UserDefaults.standard.object(forKey: "achievements"))
            XCTAssertEqual(Achievement.earn([.bathBomb, .unplugged]), [.bathBomb, .unplugged])
            XCTAssertEqual(Achievement.earn([.bathBomb, .goodEnough]), [.goodEnough])
            XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "achievements"), ["Good Enough", "Bath Bomb", "Unplugged"])
            XCTAssertEqual(Achievement.earned, [.goodEnough, .bathBomb, .unplugged])
        }
    }

    @MainActor
    func testTheLastAchievementCompletesTheSet() {
        borrowDefaults(["achievements"]) {
            let others = Achievement.allCases.filter { $0 != .fullSet }
            XCTAssertEqual(others.count, 15)
            for achievement in others.dropLast() {
                XCTAssertEqual(Achievement.earn([achievement]), [achievement])
            }
            XCTAssertEqual(Achievement.earn([.seekHelp]), [.seekHelp, .fullSet])
            XCTAssertEqual(Achievement.earn(Set(others)), [])
        }
    }

    func testClock() {
        let expected: [Float: String] = [
            0: "0:00.0", 5.3: "0:05.3", 59.94: "0:59.9", 59.96: "1:00.0", 60: "1:00.0",
            69.98: "1:10.0", 119.97: "2:00.0", 754.3: "12:34.3", 3600: "60:00.0",
        ]
        for (seconds, text) in expected {
            XCTAssertEqual(clock(seconds), text)
        }
    }
}
