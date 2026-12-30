import DishwasherCore
@testable import DishwasherSimulator
import simd
import XCTest

final class RulesTests: XCTestCase {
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
