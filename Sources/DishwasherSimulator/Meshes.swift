import AppKit
import DishwasherCore
import RealityKit

extension CollisionGroup {
    static let scenery = CollisionGroup(rawValue: 1 << 1)
    static let floor = CollisionGroup(rawValue: 1 << 2)
    static let dish = CollisionGroup(rawValue: 1 << 3)
    static let hand = CollisionGroup(rawValue: 1 << 4)
    static let shard = CollisionGroup(rawValue: 1 << 5)
    static let clutter = CollisionGroup(rawValue: 1 << 6)
    static let fence = CollisionGroup(rawValue: 1 << 7)
    static let solid: CollisionGroup = [.scenery, .floor]
}

extension NSColor {
    static let grime = NSColor(red: 0.42, green: 0.26, blue: 0.1, alpha: 1)
}

func material(_ color: NSColor, roughness: Float = 0.7, metallic: Float = 0, opacity: Float = 1) -> PhysicallyBasedMaterial {
    var m = PhysicallyBasedMaterial()
    m.baseColor.tint = color
    m.roughness = .init(floatLiteral: roughness)
    m.metallic = .init(floatLiteral: metallic)
    m.faceCulling = .none
    if opacity < 1 {
        m.blending = .transparent(opacity: .init(floatLiteral: opacity))
    }
    return m
}

@MainActor
func box(_ size: simd_float3, at position: simd_float3 = .zero, _ color: NSColor, corner: Float = 0) -> ModelEntity {
    box(size, at: position, material(color, roughness: 0.45), corner: corner)
}

@MainActor
func box(_ size: simd_float3, at position: simd_float3 = .zero, _ look: PhysicallyBasedMaterial, corner: Float = 0) -> ModelEntity {
    let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: corner), materials: [look])
    entity.position = position
    return entity
}

/// A box in a scanned material, with eased edges that catch the light.
@MainActor
func box(
    _ size: simd_float3, at position: simd_float3 = .zero, _ surface: Surface,
    tint: NSColor = .white, metallic: Float = 0, roughness: Float = 1, corner: Float = 0.04
) -> ModelEntity {
    let mesh = MeshResource.generateBox(size: size, cornerRadius: min(corner, size.min() / 2))
    let look = material(surface, tint: tint, metallic: metallic, roughness: roughness)
    let entity = ModelEntity(mesh: mapped(mesh, density: surface.density, offset: position), materials: [look])
    entity.position = position
    return entity
}

/// Replaces a mesh's texture coordinates with world-sized ones, projected along each vertex's main axis.
@MainActor
private func mapped(_ mesh: MeshResource, density: Float, offset: simd_float3) -> MeshResource {
    var contents = mesh.contents
    contents.models = MeshModelCollection(contents.models.map { model in
        var model = model
        model.parts = MeshPartCollection(model.parts.map { part in
            guard let normals = part.normals?.elements else {
                return part
            }
            let points = part.positions.elements
            var coordinates: [simd_float2] = []
            var tangents: [simd_float3] = []
            var bitangents: [simd_float3] = []
            for (point, normal) in zip(points, normals) {
                let size = abs(normal)
                let (across, up): (simd_float3, simd_float3) = if size.y >= max(size.x, size.z) {
                    ([1, 0, 0], [0, 0, normal.y < 0 ? 1 : -1])
                } else if size.x > size.z {
                    ([0, 0, normal.x < 0 ? 1 : -1], [0, 1, 0])
                } else {
                    ([normal.z < 0 ? -1 : 1, 0, 0], [0, 1, 0])
                }
                let p = point + offset
                coordinates.append([dot(p, across), dot(p, up)] * density)
                tangents.append(across)
                bitangents.append(up)
            }
            var part = part
            part.textureCoordinates = .init(coordinates)
            part.tangents = .init(tangents)
            part.bitangents = .init(bitangents)
            return part
        })
        return model
    })
    return (try? .generate(from: contents)) ?? mesh
}

/// Spins a (radius, y) profile around the y axis, rounding off its corners.
@MainActor
func lathe(_ corners: [simd_float2], segments: Int = 56) -> MeshResource {
    var profile = corners
    for _ in 0..<3 {
        // Chaikin's corner cutting: each pass swaps every corner for two shallower ones.
        let cut = zip(profile, profile.dropFirst()).flatMap { a, b -> [simd_float2] in
            // Spelled out because older compilers give up on inferring it.
            let inset: simd_float2 = (b - a) * 0.12
            return [a + inset, b - inset]
        }
        profile = [profile[0]] + cut + [profile[profile.count - 1]]
    }
    let edges = zip(profile, profile.dropFirst()).map { a, b -> simd_float2 in
        let d = b - a
        return length(d) > 0 ? normalize(d) : [0, 0]
    }
    var points: [simd_float3] = []
    var normals: [simd_float3] = []
    var coordinates: [simd_float2] = []
    var indices: [UInt32] = []
    var traveled: Float = 0
    let ring = UInt32(segments + 1)
    for (n, p) in profile.enumerated() {
        let edge = edges[max(n - 1, 0)] + edges[min(n, edges.count - 1)]
        let slope = length(edge) > 0.001 ? normalize(edge) : edges[min(n, edges.count - 1)]
        traveled += n > 0 ? distance(p, profile[n - 1]) : 0
        for i in 0...segments {
            let angle = Float(i) / Float(segments) * 2 * .pi
            let (c, s) = (cos(angle), sin(angle))
            points.append([p.x * c, p.y, p.x * s])
            normals.append([slope.y * c, -slope.x, slope.y * s])
            coordinates.append([Float(i) / Float(segments) * 2, traveled * 0.3])
            if n + 1 < profile.count, i < segments {
                let v = UInt32(n) * ring + UInt32(i)
                indices += [v, v + ring, v + 1, v + ring, v + ring + 1, v + 1]
            }
        }
    }
    var mesh = MeshDescriptor()
    mesh.positions = .init(points)
    mesh.normals = .init(normals)
    mesh.textureCoordinates = .init(coordinates)
    mesh.primitives = .triangles(indices)
    // Profiles are compile-time shapes, so a failure here is a programming error.
    return try! .generate(from: [mesh])
}

/// A flat splat about one unit in radius.
@MainActor
func puddleMesh() -> MeshResource {
    let sides = 72
    let rim = (0..<sides).map { i -> simd_float3 in
        let angle = Float(i) / Float(sides) * 2 * .pi
        let radius = 1 + 0.13 * sin(angle * 3 + 1) + 0.08 * sin(angle * 5) + 0.04 * sin(angle * 9 + 2)
        return [cos(angle) * radius, 0, sin(angle) * radius]
    }
    var mesh = MeshDescriptor()
    mesh.positions = .init([.zero] + rim)
    mesh.normals = .init(Array(repeating: [0, 1, 0], count: sides + 1))
    mesh.primitives = .triangles((0..<UInt32(sides)).flatMap { [0, ($0 + 1) % UInt32(sides) + 1, $0 + 1] })
    // A fixed shape, so a failure here is a programming error.
    return try! .generate(from: [mesh])
}

@MainActor
func torus(radius: Float, pipe: Float) -> MeshResource {
    lathe((0...12).map { i in
        let angle = Float(i) / 12 * 2 * .pi
        return [radius + pipe * cos(angle), pipe * sin(angle)]
    })
}

extension DishKind {
    private var color: NSColor {
        switch self {
        case .plate: NSColor(red: 0.95, green: 0.94, blue: 0.9, alpha: 1)
        case .bowl: NSColor(red: 0.16, green: 0.34, blue: 0.46, alpha: 1)
        case .mug: NSColor(red: 0.62, green: 0.2, blue: 0.13, alpha: 1)
        case .glass: NSColor(red: 0.75, green: 0.92, blue: 0.95, alpha: 1)
        case .pot, .sheetPan: .gray
        }
    }

    @MainActor
    var look: PhysicallyBasedMaterial {
        if self == .pot || self == .sheetPan {
            return material(.steel, metallic: 1, roughness: 0.8)
        }
        var glaze = material(color, roughness: self == .glass ? 0.05 : 0.35, opacity: self == .glass ? 0.35 : 1)
        glaze.clearcoat = 1.0
        glaze.clearcoatRoughness = 0.08
        return glaze
    }

    @MainActor
    func makeEntity() -> ModelEntity {
        let entity = ModelEntity()
        entity.name = rawValue
        let (r, base, h) = (radius, baseRadius, height / 2)
        let wall: Float = 0.08

        switch self {
        case .sheetPan:
            let e = Self.sheetPanHalfExtents
            entity.addChild(box([e.x * 2, 0.05, e.z * 2], at: [0, -0.05, 0], look))
            for side: Float in [-1, 1] {
                entity.addChild(box([e.x * 2, 0.16, 0.06], at: [0, 0, side * e.z], look, corner: 0.03))
                entity.addChild(box([0.06, 0.16, e.z * 2], at: [side * e.x, 0, 0], look, corner: 0.03))
            }
        case .plate:
            let profile: [simd_float2] = [[0, -h], [base, -h], [r, h - 0.03], [r, h], [base, -h + 0.06], [0, -h + 0.06]]
            entity.model = ModelComponent(mesh: lathe(profile), materials: [look])
        default:
            let profile: [simd_float2] = [[0, -h], [base, -h], [r, h], [r - wall, h], [base - wall, -h + wall], [0, -h + wall]]
            entity.model = ModelComponent(mesh: lathe(profile), materials: [look])
        }
        if self == .mug {
            let handle = ModelEntity(mesh: torus(radius: 0.27, pipe: 0.06), materials: [look])
            handle.position = [r + 0.12, 0, 0]
            handle.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
            entity.addChild(handle)
        }
        if let tip = handleTip {
            entity.addChild(box([tip.x - r, 0.12, 0.25], at: [(tip.x + r) / 2, tip.y, 0], .darkGray, corner: 0.05))
        }

        let gunk = Entity()
        gunk.name = "gunk"
        for i in 0..<5 {
            let blob = ModelEntity(mesh: .generateSphere(radius: base * .random(in: 0.12...0.3)), materials: [material(.grime, roughness: 0.35)])
            let angle = Float(i) * 1.3
            let spread = base * .random(in: 0.1...0.6)
            blob.position = [cos(angle) * spread, -h + 0.09, sin(angle) * spread]
            blob.scale.y = 0.2
            gunk.addChild(blob)
        }
        entity.addChild(gunk)

        let shapes = colliders
        entity.collision = CollisionComponent(shapes: shapes, filter: .init(group: .dish, mask: [.solid, .dish, .clutter, .fence]))
        // RealityKit averages the two surfaces, and furniture is 0, so dishes rebound at half this.
        var body = PhysicsBodyComponent(
            shapes: shapes, mass: mass, material: .generate(friction: 0.5, restitution: 0.05), mode: .dynamic
        )
        body.isContinuousCollisionDetectionEnabled = true
        body.angularDamping = 0.3
        entity.physicsBody = body
        entity.physicsMotion = PhysicsMotionComponent()
        return entity
    }

    /// Cups stay hollow so they can nest, swallow tines, and get stuck on things.
    @MainActor
    private var colliders: [ShapeResource] {
        if self == .sheetPan {
            return [.generateBox(size: Self.sheetPanHalfExtents * 2)]
        }
        if self == .plate {
            return [Self.disc(radius: radius, height: height)]
        }
        let wall: Float = 0.1
        let sides = 10
        let lean = atan2(radius - baseRadius, height)
        let slant = length(simd_float2(radius - baseRadius, height))
        var parts = [Self.disc(radius: baseRadius, height: wall).offsetBy(translation: [0, (wall - height) / 2, 0])]
        for i in 0..<sides {
            let turn = simd_quatf(angle: Float(i) / Float(sides) * 2 * .pi, axis: [0, 1, 0])
            let middle: simd_float3 = [(radius + baseRadius) / 2 - wall / 2, 0, 0]
            parts.append(ShapeResource
                .generateBox(size: [wall, slant, 2 * radius * tan(.pi / Float(sides))])
                .offsetBy(rotation: turn * simd_quatf(angle: -lean, axis: [0, 0, 1]), translation: turn.act(middle)))
        }
        if let tip = handleTip {
            parts.append(ShapeResource
                .generateBox(size: [tip.x - radius, 0.12, 0.25])
                .offsetBy(translation: [(tip.x + radius) / 2, tip.y, 0]))
        }
        return parts
    }

    @MainActor
    static func disc(radius: Float, height: Float) -> ShapeResource {
        .generateConvex(from: (0..<24).flatMap { i -> [simd_float3] in
            let angle = Float(i) / 24 * 2 * .pi
            return [-height / 2, height / 2].map { [radius * cos(angle), $0, radius * sin(angle)] }
        })
    }
}
