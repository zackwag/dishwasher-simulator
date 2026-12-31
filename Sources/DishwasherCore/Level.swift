import simd

public enum Leak: Sendable { case drip, burst }

public enum Level: String, CaseIterable, Identifiable, Sendable {
    case new = "The New One"
    case rental = "The Rental"
    case seventies = "The 1974"

    public var id: String { rawValue }

    public var blurb: String {
        switch self {
        case .new: "Easy. Roomy, level, and all its tines."
        case .rental: "Medium. Cramped, and the rack sags."
        case .seventies: "Hard. Missing tines, a sticky rack, and a door that attacks."
        }
    }

    /// Usable rack space: width, clearance above the rack floor, depth.
    public var rackSize: simd_float3 {
        switch self {
        case .new: [7, 3.1, 5.4]
        case .rental: [5.4, 2.9, 5]
        case .seventies: [6, 2.9, 5]
        }
    }

    public var dishCount: Int {
        switch self {
        case .new: 6
        case .rental: 7
        case .seventies: 8
        }
    }

    /// Things left out on the counter, in the way.
    public var clutterCount: Int {
        switch self {
        case .new: 2
        case .rental: 5
        case .seventies: 9
        }
    }

    /// How often a cast iron pan turns up among the dishes.
    public var panChance: Float {
        switch self {
        case .new: 0.25
        case .rental: 0.5
        case .seventies: 0.75
        }
    }

    /// What the sink's plumbing does partway through a round.
    public var leak: Leak? {
        switch self {
        case .new: nil
        case .rental: .drip
        case .seventies: .burst
        }
    }

    /// Sideways tilt of the rack, in radians.
    public var sag: Float { self == .rental ? 0.12 : 0 }
    public var missingTines: Float { self == .seventies ? 0.35 : 0 }
    public var shovesNeeded: Int { self == .seventies ? 3 : 1 }
    /// Seconds between unprovoked door slams.
    public var slamInterval: Float? { self == .seventies ? 20 : nil }

    /// What a round's points are worth here.
    public var multiplier: Float {
        switch self {
        case .new: 1
        case .rental: 1.5
        case .seventies: 2
        }
    }

    /// Random dishes that take at most half the rack floor, so a solution always exists.
    public func randomDishes(using rng: inout some RandomNumberGenerator) -> [DishKind] {
        let smallest = DishKind.glass.footprint
        var budget = rackSize.x * rackSize.z * 0.5
        return (1...dishCount).map { n in
            let reserved = Float(dishCount - n) * smallest
            let pick = DishKind.allCases.filter { $0.footprint <= budget - reserved }.randomElement(using: &rng) ?? .glass
            budget -= pick.footprint
            return pick
        }
    }

    /// Positions are relative to the center of the rack floor.
    public func contains(_ dish: Dish) -> Bool {
        contains(dish.position)
    }

    public func contains(_ p: simd_float3) -> Bool {
        // Any higher would take in the counter, which the rack slides under.
        abs(p.x) < rackSize.x / 2 + 0.3 && abs(p.z) < rackSize.z / 2 + 0.3 && p.y > -0.3 && p.y < rackSize.y + 1
    }

    /// True when nothing sticks out far enough to stop the door.
    public func doorClears(_ dish: Dish) -> Bool {
        let (low, high) = dish.bounds
        return doorClears(low, high)
    }

    public func doorClears(_ low: simd_float3, _ high: simd_float3) -> Bool {
        let slack: Float = 0.25
        return low.x > -rackSize.x / 2 - slack && high.x < rackSize.x / 2 + slack
            && low.z > -rackSize.z / 2 - slack && high.z < rackSize.z / 2 + slack
            && high.y < rackSize.y + slack
    }
}
