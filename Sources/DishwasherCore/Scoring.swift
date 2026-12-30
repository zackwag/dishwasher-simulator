import simd

public enum Verdict: String, Sendable {
    case clean = "Clean"
    case grossWater = "Full of gross water"
    case blocked = "Still dirty: stacked against another dish"
    case flat = "Still dirty: lying flat"
    case leftOut = "Still dirty: left out"
}

public enum Penalty {
    public static let broken: Float = 30
    /// As much as breaking one, so giving up early never pays.
    public static let leftOut: Float = 30
    public static let unclean: Float = 15
    public static let dropped: Float = 5
}

/// Judges every dish after a wash. Poses are in world space, y up.
public func judge(_ dishes: [Dish]) -> [Verdict] {
    dishes.indices.map { i in
        let dish = dishes[i]
        if dishes.indices.contains(where: { $0 != i && areStacked(dish, dishes[$0]) }) {
            return .blocked
        }
        if dish.kind.isFlat {
            return abs(dish.up.y) < 0.7 ? .clean : .flat
        }
        return dish.up.y < 0.1 ? .clean : .grossWater
    }
}

/// Two dishes sharing an axis with no room for water between them.
func areStacked(_ a: Dish, _ b: Dish) -> Bool {
    guard abs(dot(a.up, b.up)) > 0.85 else {
        return false
    }
    let offset = b.position - a.position
    let along = dot(offset, a.up)
    let sideways = length(offset - along * a.up)
    return abs(along) < (a.kind.height + b.kind.height) / 2 + 0.06
        && sideways < max(a.kind.radius, b.kind.radius) * 0.8
}
