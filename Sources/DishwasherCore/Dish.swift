import simd

/// One unit is roughly 10 cm.
public enum DishKind: String, CaseIterable, Sendable {
    case plate, bowl, mug, glass, pot
    case sheetPan = "sheet pan"

    /// Rim radius. For the sheet pan, half of its long side.
    public var radius: Float {
        switch self {
        case .plate: 1.2
        case .bowl: 0.85
        case .mug: 0.5
        case .glass: 0.42
        case .pot: 1.05
        case .sheetPan: 1.6
        }
    }

    public var baseRadius: Float {
        switch self {
        case .plate: 0.7
        case .bowl: 0.4
        case .mug: 0.48
        case .glass: 0.34
        case .pot: 1.0
        case .sheetPan: 1.6
        }
    }

    public var height: Float {
        switch self {
        case .plate: 0.16
        case .bowl: 0.7
        case .mug: 1.0
        case .glass: 1.4
        case .pot: 1.0
        case .sheetPan: 0.16
        }
    }

    public var mass: Float {
        switch self {
        case .plate: 0.8
        case .bowl: 0.7
        case .mug: 0.6
        case .glass: 0.4
        case .pot: 2.0
        case .sheetPan: 1.2
        }
    }

    /// Change of speed in one impact that shatters the dish; the floor is less forgiving. Nil means unbreakable.
    public var breakingSpeed: Float? {
        switch self {
        case .plate: 9.5
        case .bowl: 9.5
        case .mug: 10.5
        case .glass: 9
        case .pot, .sheetPan: nil
        }
    }

    /// Flat dishes wash standing on edge; everything else washes face down.
    public var isFlat: Bool { self == .plate || self == .sheetPan }

    /// Tip of the long handle in dish space, the part that jams the door.
    public var handleTip: simd_float3? {
        self == .pot ? [radius + 1.3, 0.3, 0] : nil
    }

    public static let sheetPanHalfExtents: simd_float3 = [1.6, 0.08, 1.0]

    /// Rack floor area a well-placed dish takes up.
    var footprint: Float {
        switch self {
        case .plate: 1.5
        case .bowl: 3.0
        case .mug: 1.1
        case .glass: 0.8
        case .pot: 5.5
        case .sheetPan: 2.2
        }
    }
}

public struct Dish: Sendable {
    public var kind: DishKind
    public var position: simd_float3
    public var orientation: simd_quatf

    public init(_ kind: DishKind, at position: simd_float3 = .zero, orientation: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)) {
        self.kind = kind
        self.position = position
        self.orientation = orientation
    }

    var up: simd_float3 { orientation.act([0, 1, 0]) }

    /// Axis-aligned bounds, exact for cylinders and boxes at any rotation.
    public var bounds: (min: simd_float3, max: simd_float3) {
        var half: simd_float3
        if kind == .sheetPan {
            let e = DishKind.sheetPanHalfExtents
            half = abs(orientation.act([e.x, 0, 0])) + abs(orientation.act([0, e.y, 0])) + abs(orientation.act([0, 0, e.z]))
        } else {
            let lean = simd_max(simd_float3.one - up * up, .zero)
            half = abs(up) * kind.height / 2 + kind.radius * lean.squareRoot()
        }
        var low = position - half
        var high = position + half
        if let tip = kind.handleTip {
            let p = position + orientation.act(tip)
            low = simd_min(low, p)
            high = simd_max(high, p)
        }
        return (low, high)
    }
}
