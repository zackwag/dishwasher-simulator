import AppKit
import DishwasherCore
import RealityKit

/// Loose things that aren't dishes, to steer around, plow through, or throw.
@MainActor
enum Clutter: CaseIterable {
    case toaster, cereal, canister, towels, soap, fruit, plant, radio
    /// Turns up in the sink. The only thing here that's ruined by a wash, and it costs you.
    case pan

    /// Right of the dishwasher, too close to the edge for anything to hide it.
    static let radioSpot: simd_float2 = [9.3, -4.2]

    var size: simd_float3 {
        switch self {
        case .toaster: [1.9, 1.3, 1.1]
        case .cereal: [1.4, 2, 0.5]
        case .canister: [1, 1.4, 1]
        case .towels: [0.9, 1.9, 0.9]
        case .soap: [0.6, 1.5, 0.6]
        case .fruit: [0.7, 0.7, 0.7]
        case .plant: [1, 1.8, 1]
        case .radio: [2.1, 1.3, 0.7]
        case .pan: [3.4, 0.45, 2.2]
        }
    }

    var name: String {
        switch self {
        case .toaster: "toaster"
        case .cereal: "cereal"
        case .canister: "cookie jar"
        case .towels: "paper towels"
        case .soap: "dish soap"
        case .fruit: "fruit"
        case .plant: "plant"
        case .radio: "radio"
        case .pan: "cast iron pan"
        }
    }

    /// How it comes out of a full wash.
    var washed: String {
        switch self {
        case .toaster: "Clean. Also dead."
        case .cereal: "Soup"
        case .canister: "Dough again"
        case .towels: "Gone. Just gone."
        case .soap: "Empty"
        case .fruit: "Washed. Correct, actually."
        case .plant: "Hydrated. Traumatized."
        case .radio: "Easy listening. Very easy."
        case .pan: "Rust"
        }
    }

    /// What spills out if it breaks on the floor. The rest just thuds.
    var debris: NSColor? {
        switch self {
        case .canister: NSColor(red: 0.85, green: 0.83, blue: 0.76, alpha: 1)
        case .plant: NSColor(red: 0.66, green: 0.34, blue: 0.2, alpha: 1)
        case .cereal: NSColor(red: 0.85, green: 0.6, blue: 0.25, alpha: 1)
        case .toaster, .towels, .soap, .fruit, .radio, .pan: nil
        }
    }

    var epitaph: String {
        switch self {
        case .toaster: "That was a wedding present."
        case .cereal: "Breakfast is on the floor."
        case .canister: "Those were the good cookies."
        case .towels: "At least it's absorbent."
        case .soap: "Clean floor, anyway."
        case .fruit: "Bruised."
        case .plant: "It had a name."
        case .radio: "That was our song."
        case .pan: "The pan is fine. The floor isn't."
        }
    }

    /// Too tough for the disposal.
    var isMetal: Bool { self == .toaster || self == .radio || self == .pan }

    /// Fills the counter on both sides of the sink, leaving out anything there's no room for.
    /// The radio comes last, because it's where the music comes from and there's exactly one.
    static func scatter(_ count: Int) -> [(kind: Clutter, entity: ModelEntity)] {
        let sinkEdge = Kitchen.sinkSize.x / 2 + 0.2
        let radioRadius = length(simd_float2(radio.size.x, radio.size.z)) / 2
        var taken: [(center: simd_float2, radius: Float)] = [(radioSpot, radioRadius)]
        let loose = allCases.filter { $0 != .radio && $0 != .pan }
        // There's always a toaster, because there's always a sink.
        var kinds = [toaster] + loose.filter { $0 != .toaster }.shuffled()
        while kinds.count < count {
            kinds += loose.shuffled()
        }
        var things: [(kind: Clutter, entity: ModelEntity)] = kinds.prefix(count).compactMap { kind in
            let radius = length(simd_float2(kind.size.x, kind.size.z)) / 2
            for _ in 0..<200 {
                let spot: simd_float2 = [.random(in: -12...11), .random(in: -9.8 + radius ... Kitchen.counterEdge - radius)]
                let isClear = abs(spot.x - Kitchen.sinkFloor.x) > sinkEdge + radius
                    && taken.allSatisfy { distance($0.center, spot) > $0.radius + radius }
                if isClear {
                    taken.append((spot, radius))
                    let entity = kind.makeEntity()
                    entity.position = [spot.x, Kitchen.counterTop + kind.size.y / 2 + 0.01, spot.y]
                    entity.orientation = simd_quatf(angle: .random(in: -0.6...0.6), axis: [0, 1, 0])
                    return (kind, entity)
                }
            }
            return nil
        }
        let music = radio.makeEntity()
        music.position = [radioSpot.x, Kitchen.counterTop + radio.size.y / 2 + 0.01, radioSpot.y]
        music.orientation = simd_quatf(angle: -0.25, axis: [0, 1, 0])
        things.append((radio, music))
        return things
    }

    func makeEntity() -> ModelEntity {
        let entity = ModelEntity()
        let h = size.y / 2
        var shapes: [ShapeResource] = []
        let shape: ShapeResource
        switch self {
        case .toaster:
            entity.addChild(box(size, .steel, metallic: 1, roughness: 0.7, corner: 0.22))
            for z: Float in [-0.2, 0.2] {
                entity.addChild(box([1.4, 0.02, 0.16], at: [0, h, z], .black))
            }
            entity.addChild(box([0.12, 0.14, 0.34], at: [size.x / 2 + 0.03, 0.2, 0], .black, corner: 0.05))
            shape = .generateBox(size: size)
        case .cereal:
            entity.addChild(box(size, NSColor(red: 0.8, green: 0.42, blue: 0.1, alpha: 1), corner: 0.02))
            entity.addChild(box([1.1, 0.6, 0.52], at: [0, 0.45, 0], NSColor(red: 0.95, green: 0.9, blue: 0.75, alpha: 1), corner: 0.01))
            entity.addChild(box([0.8, 0.5, 0.52], at: [0, -0.4, 0], NSColor(red: 0.6, green: 0.12, blue: 0.1, alpha: 1), corner: 0.01))
            shape = .generateBox(size: size)
        case .canister:
            var glaze = material(NSColor(red: 0.85, green: 0.83, blue: 0.76, alpha: 1), roughness: 0.3)
            glaze.clearcoat = 1.0
            entity.addChild(ModelEntity(mesh: lathe([[0, -h], [0.48, -h], [0.5, h - 0.25], [0, h - 0.25]]), materials: [glaze]))
            entity.addChild(ModelEntity(mesh: lathe([[0, h - 0.25], [0.5, h - 0.25], [0.5, h - 0.05], [0, h]]), materials: [material(.oak)]))
            shape = DishKind.disc(radius: 0.5, height: size.y)
        case .towels:
            let paper = material(NSColor(white: 0.93, alpha: 1), roughness: 0.95)
            entity.addChild(ModelEntity(mesh: lathe([[0, -h], [0.45, -h], [0.45, h], [0.12, h], [0.12, h - 0.3], [0, h - 0.3]]), materials: [paper]))
            shape = DishKind.disc(radius: 0.45, height: size.y)
        case .soap:
            let liquid = material(NSColor(red: 0.2, green: 0.6, blue: 0.3, alpha: 1), roughness: 0.1, opacity: 0.8)
            entity.addChild(ModelEntity(mesh: lathe([[0, -h], [0.3, -h], [0.3, 0.25], [0.12, 0.45], [0, 0.45]]), materials: [liquid]))
            entity.addChild(ModelEntity(mesh: lathe([[0, 0.45], [0.13, 0.45], [0.09, h], [0, h]]), materials: [material(.white, roughness: 0.4)]))
            shape = DishKind.disc(radius: 0.3, height: size.y)
        case .fruit:
            let skin = Bool.random() ? NSColor(red: 0.65, green: 0.12, blue: 0.1, alpha: 1) : NSColor(red: 0.9, green: 0.48, blue: 0.08, alpha: 1)
            entity.model = ModelComponent(mesh: .generateSphere(radius: h), materials: [material(skin, roughness: 0.35)])
            entity.addChild(box([0.05, 0.2, 0.05], at: [0, h + 0.05, 0], .brown, corner: 0.02))
            shape = .generateSphere(radius: h)
        case .plant:
            let clay = material(NSColor(red: 0.66, green: 0.34, blue: 0.2, alpha: 1), roughness: 0.9)
            entity.addChild(ModelEntity(mesh: lathe([[0, -h], [0.32, -h], [0.46, -0.1], [0.38, -0.1], [0.36, -0.2], [0, -0.2]]), materials: [clay]))
            let leaf = material(NSColor(red: 0.2, green: 0.42, blue: 0.16, alpha: 1), roughness: 0.6)
            for i in 0..<11 {
                let blade = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [leaf])
                let turn = simd_quatf(angle: Float(i) * 2.4, axis: [0, 1, 0]) * simd_quatf(angle: 0.15 + Float(i) * 0.06, axis: [0, 0, 1])
                blade.scale = [0.1, 1, 0.28]
                blade.orientation = turn
                blade.position = [0, -0.2, 0] + turn.act([0, 0.5, 0])
                entity.addChild(blade)
            }
            shape = DishKind.disc(radius: 0.42, height: size.y)
        case .radio:
            let front = size.z / 2
            let cream = material(NSColor(red: 0.95, green: 0.9, blue: 0.75, alpha: 1), roughness: 0.45)
            let dark = material(NSColor(red: 0.1, green: 0.09, blue: 0.08, alpha: 1), roughness: 0.6)
            let chrome = material(NSColor(white: 0.8, alpha: 1), roughness: 0.25, metallic: 1)
            var paint = material(NSColor(red: 0.7, green: 0.13, blue: 0.1, alpha: 1), roughness: 0.35)
            paint.clearcoat = 1.0
            entity.addChild(box(size, paint, corner: 0.14))
            entity.addChild(box([1.06, 0.9, 0.04], at: [-0.38, 0, front], cream, corner: 0.02))
            for i in 0..<5 {
                let y: Float = 0.32 - Float(i) * 0.16
                entity.addChild(box([0.92, 0.08, 0.04], at: [-0.38, y, front + 0.015], dark))
            }
            let dial = ModelEntity(mesh: .generateCylinder(height: 0.08, radius: 0.3), materials: [cream])
            dial.position = [0.58, 0.12, front + 0.02]
            dial.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            entity.addChild(dial)
            let needle = box([0.05, 0.26, 0.03], at: [0.64, 0.2, front + 0.06], dark)
            needle.orientation = simd_quatf(angle: -0.6, axis: [0, 0, 1])
            entity.addChild(needle)
            let antenna = ModelEntity(mesh: .generateCylinder(height: 1.5, radius: 0.035), materials: [chrome])
            antenna.position = [0.44, h + 0.62, -0.2]
            antenna.orientation = simd_quatf(angle: 0.55, axis: [0, 0, 1])
            entity.addChild(antenna)
            let tip = ModelEntity(mesh: .generateSphere(radius: 0.07), materials: [chrome])
            tip.position = [0.05, h + 1.26, -0.2]
            entity.addChild(tip)
            let bulb = ModelEntity(mesh: .generateSphere(radius: 0.09), materials: [dark])
            bulb.position = [0.75, h, 0.12]
            entity.addChild(bulb)
            let glow = UnlitMaterial(color: NSColor(red: 0.3, green: 1, blue: 0.35, alpha: 1))
            let light = ModelEntity(mesh: .generateSphere(radius: 0.1), materials: [glow])
            light.name = "light"
            light.position = bulb.position
            entity.addChild(light)
            shape = .generateBox(size: size)
        case .pan:
            let iron = material(NSColor(white: 0.07, alpha: 1), roughness: 0.5, metallic: 0.3)
            let r = size.z / 2
            let middle: simd_float3 = [r - size.x / 2, 0, 0]
            let bowl = ModelEntity(mesh: lathe([[0, -h], [r - 0.15, -h], [r, h], [r - 0.1, h], [r - 0.24, -h + 0.1], [0, -h + 0.1]]), materials: [iron])
            bowl.position = middle
            entity.addChild(bowl)
            let handle: simd_float3 = [size.x - r * 2 + 0.1, 0.14, 0.34]
            let grip: simd_float3 = [(size.x - handle.x) / 2, h - 0.12, 0]
            entity.addChild(box(handle, at: grip, iron, corner: 0.06))
            shapes = [.generateBox(size: handle).offsetBy(translation: grip)]
            shape = DishKind.disc(radius: r, height: size.y).offsetBy(translation: middle)
        }
        shapes.append(shape)
        entity.collision = CollisionComponent(shapes: shapes, filter: .init(group: .clutter, mask: [.solid, .dish, .clutter]))
        let mass: Float = self == .pan ? 3 : self == .toaster ? 1.5 : 0.5
        var body = PhysicsBodyComponent(shapes: shapes, mass: mass, material: .generate(friction: 0.5, restitution: 0), mode: .dynamic)
        body.angularDamping = 0.5
        entity.physicsBody = body
        entity.physicsMotion = PhysicsMotionComponent()
        return entity
    }
}
