import AppKit
import RealityKit

/// What a minute of overflowing does to the floor: cracks, then a hole, and everything loose goes down it.
@MainActor
final class Collapse {
    /// Seconds of overflow until the floor softens, cracks and gives way.
    nonisolated static let soft: Float = 20
    nonisolated static let cracking: Float = 40
    nonisolated static let givingWay: Float = 60

    static let center: simd_float3 = [-0.4, 0, 0.35]
    /// Half the hole's width and depth.
    static let reach: simd_float2 = [8.3, 3.35]
    static let sides = 48
    private static let bottom: Float = -14
    private static let gravity: Float = 20

    private struct Piece {
        let entity: Entity
        var velocity: simd_float3
        let spin: simd_float3
        /// Seconds until it lets go.
        var delay: Float
    }

    private let root = Entity()
    private var cracks: ModelEntity?
    private var time: Float = 0
    private var pieces: [Piece] = []

    var isCracked: Bool { cracks != nil }
    var hasSettled: Bool { !pieces.isEmpty && pieces.allSatisfy { !$0.entity.isEnabled } }

    init(in kitchen: Entity) {
        // The floor's mirror looks up from below, where all this is about to be.
        root.components.set(Unreflected())
        kitchen.addChild(root)
    }

    func crack(_ growth: Float) {
        if cracks == nil {
            let look = material(NSColor(red: 0.03, green: 0.025, blue: 0.02, alpha: 1), roughness: 1)
            let lines = add(Self.crackMesh(), look, 0.016)
            lines.position += Kitchen.puddle
            cracks = lines
        }
        cracks?.scale = [growth, 1, growth]
    }

    /// `loose` is whatever isn't nailed down. Nothing here collides, so nothing gets stuck on the way.
    func giveWay(_ kitchen: Kitchen, _ loose: [Entity]) {
        cracks?.isEnabled = false
        dig(kitchen)
        breakTiles()
        loose.forEach(toss)
        drop(kitchen.door, .zero, spin: [2, 0, 0.3], delay: 0.35)
        drop(kitchen.rack, .zero, spin: [-0.5, 0.1, 0.4], delay: 0.5)
    }

    func update(_ dt: Float, _ camera: Entity) {
        time += dt
        // One jolt dying away, not a flicker.
        let shake: Float = 0.35 * exp(-2.5 * time)
        let sway: simd_float3 = [sin(time * 31), sin(time * 37), 0]
        camera.position = Kitchen.cameraPosition + sway * shake
        for i in pieces.indices {
            pieces[i].delay -= dt
            let entity = pieces[i].entity
            guard pieces[i].delay <= 0, entity.isEnabled else {
                continue
            }
            pieces[i].velocity.y -= Self.gravity * dt
            entity.position += pieces[i].velocity * dt
            let spin = pieces[i].spin
            let speed = length(spin)
            if speed > 0 {
                let turn = simd_quatf(angle: speed * dt, axis: spin / speed)
                entity.orientation = simd_normalize(turn * entity.orientation)
            }
            if entity.position.y < Self.bottom - 4 {
                entity.isEnabled = false
            }
        }
    }

    private func drop(_ entity: Entity, _ velocity: simd_float3, spin: simd_float3, delay: Float) {
        entity.components.remove(PhysicsBodyComponent.self)
        entity.components.remove(PhysicsMotionComponent.self)
        entity.components.remove(CollisionComponent.self)
        entity.components.set(Unreflected())
        pieces.append(Piece(entity: entity, velocity: velocity, spin: spin, delay: delay))
    }

    /// Throws something in an arc that ends in the hole, over the counter's edge if it's up there.
    private func toss(_ entity: Entity) {
        let from = entity.position
        let isUpHigh = from.y > Kitchen.sinkFloor.y - 0.3
        let up: Float = isUpHigh ? .random(in: 10...12) : .random(in: 3...5)
        let drag: Float = up * up + 2 * Self.gravity * max(from.y, 0)
        let fallTime: Float = (up + drag.squareRoot()) / Self.gravity
        let x: Float = simd_clamp(from.x - Self.center.x, -6, 6)
        let goal: simd_float3 = Self.center + [x, 0, .random(in: -1...2)]
        let across: simd_float3 = (goal - from) / fallTime
        drop(entity, [across.x, up, across.z], spin: .random(in: -4...4), delay: .random(in: 0...0.3))
    }

    // MARK: The hole

    /// The hole's jagged edge, a squarish oval.
    static func rim(_ i: Int) -> simd_float3 {
        let angle: Float = Float(i) / Float(sides) * 2 * .pi
        let (c, s): (Float, Float) = (cos(angle), sin(angle))
        let bulge: Float = pow(c * c * c * c + s * s * s * s, -0.25)
        let jag: Float = abs(sin(Float(i % sides) * 1.7 + 0.4))
        let x: Float = c * reach.x * (1 - 0.07 * jag) * bulge
        let z: Float = s * reach.y * (1 - 0.2 * jag) * bulge
        return center + [x, 0, z]
    }

    private func dig(_ kitchen: Kitchen) {
        kitchen.openFloor()
        add(Self.wallMesh(0, -0.7), material(NSColor(red: 0.5, green: 0.42, blue: 0.33, alpha: 1), roughness: 1), 0)
        var dark = UnlitMaterial(color: .black)
        dark.faceCulling = .none
        add(Self.wallMesh(-0.7, Self.bottom), dark, 0)
        add(Self.lidMesh(), dark, Self.bottom)
        // Layers of gloom, so things fade out on the way down.
        var gloom = dark
        gloom.blending = .transparent(opacity: 0.4)
        for y: Float in [-2, -4, -6, -8, -10] {
            add(Self.lidMesh(), gloom, y)
        }

        // Snapped joists, poking out from under the cabinets.
        for i in 0..<7 {
            let length = Float.random(in: 0.8...2.2)
            let at: simd_float3 = Self.center + [-6.6 + Float(i) * 2.2, -1, length / 2 - 3.4]
            let joist = box([0.35, 0.5, length], at: at, .oak, corner: 0)
            joist.orientation = simd_quatf(angle: .random(in: 0...0.25), axis: [1, 0, 0])
            root.addChild(joist)
        }
    }

    private func breakTiles() {
        let size: Float = 1.3
        for column in -6...6 {
            for row in -2...2 {
                let spot: simd_float2 = simd_float2(Float(column), Float(row)) * size
                let share: simd_float2 = spot / Self.reach
                let edge: Float = pow(share.x, 4) + pow(share.y, 4)
                if edge > 0.75 {
                    continue
                }
                let at: simd_float3 = Self.center + [spot.x, -0.15, spot.y]
                let chunk = box([size - 0.05, 0.3, size - 0.05], at: at, .floor, corner: 0)
                root.addChild(chunk)
                // The wettest part goes first.
                let delay: Float = distance(at, Kitchen.puddle) * 0.06 + .random(in: 0...0.2)
                drop(chunk, [.random(in: -1...1), 0, .random(in: -1...1)], spin: [.random(in: -3...3), 0, .random(in: -3...3)], delay: delay)
            }
        }
        for _ in 0..<12 {
            let at: simd_float3 = Self.center + [.random(in: -6...6), -0.5, .random(in: -1.5...1.5)]
            let plank = box([0.45, 0.15, .random(in: 1.5...3.2)], at: at, .oak, corner: 0)
            plank.orientation = simd_quatf(angle: .random(in: -0.6...0.6), axis: [0, 1, 0])
            root.addChild(plank)
            let velocity: simd_float3 = [.random(in: -1...1), .random(in: 2...7), .random(in: -1...1)]
            let spin: simd_float3 = [.random(in: -5...5), .random(in: -2...2), .random(in: -5...5)]
            drop(plank, velocity, spin: spin, delay: .random(in: 0.1...0.6))
        }
    }

    @discardableResult
    private func add(_ mesh: MeshResource, _ look: any RealityKit.Material, _ height: Float) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [look])
        entity.position.y = height
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(entity)
        return entity
    }

    /// The whole floor, minus the hole.
    static func floorMesh() -> MeshResource {
        let mesh = bandMesh({ normalize(rim($0) - center) * 40 }, rim, normal: [0, 1, 0])
        return mapped(mesh, density: Surface.floor.density, offset: .zero)
    }

    private static func wallMesh(_ top: Float, _ bottom: Float) -> MeshResource {
        bandMesh({ rim($0) + [0, top, 0] }, { rim($0) + [0, bottom, 0] })
    }

    private static func lidMesh() -> MeshResource {
        bandMesh({ _ in center }, rim, normal: [0, 1, 0])
    }

    /// Joins two loops of points. No `normal` means facing the middle.
    private static func bandMesh(
        _ from: (Int) -> simd_float3, _ to: (Int) -> simd_float3, normal: simd_float3? = nil
    ) -> MeshResource {
        var points: [simd_float3] = []
        var normals: [simd_float3] = []
        var indices: [UInt32] = []
        for i in 0..<sides {
            points += [from(i), to(i)]
            let facing: simd_float3 = normal ?? normalize(center - rim(i))
            normals += [facing, facing]
            let a = UInt32(i * 2)
            let b = UInt32((i + 1) % sides * 2)
            indices += [a, a + 1, b, a + 1, b + 1, b]
        }
        return build(points, normals, indices)
    }

    /// Crooked lines out from the puddle.
    private static func crackMesh() -> MeshResource {
        let (arms, steps) = (9, 8)
        var points: [simd_float3] = []
        var indices: [UInt32] = []
        for arm in 0..<arms {
            let angle: Float = Float(arm) / Float(arms) * 2 * .pi + 0.2 * sin(Float(arm) * 5)
            for step in 0...steps {
                let along: Float = Float(step) / Float(steps)
                let bend: Float = angle + 0.22 * sin(Float(step) * 2.3 + Float(arm) * 1.9)
                let width: Float = 0.09 - 0.08 * along
                let spot: simd_float3 = simd_float3(cos(bend) * 5, 0, sin(bend) * 2.4) * along
                let side: simd_float3 = simd_float3(-sin(angle), 0, cos(angle)) * width
                let n = UInt32(points.count)
                points += [spot - side, spot + side]
                if step < steps {
                    indices += [n, n + 1, n + 2, n + 1, n + 3, n + 2]
                }
            }
        }
        return build(points, points.map { _ in [0, 1, 0] }, indices)
    }

    private static func build(_ points: [simd_float3], _ normals: [simd_float3], _ indices: [UInt32]) -> MeshResource {
        var mesh = MeshDescriptor()
        mesh.positions = .init(points)
        mesh.normals = .init(normals)
        mesh.primitives = .triangles(indices)
        // Fixed shapes, so a failure here is a programming error.
        return try! .generate(from: [mesh])
    }
}
