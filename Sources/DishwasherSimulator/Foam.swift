import AppKit
import RealityKit

/// What dish soap does in a dishwasher, or in a sink.
@MainActor
final class Foam {
    let entity = Entity()
    private var blobs: [(entity: ModelEntity, size: Float, delay: Float)] = []
    private var time: Float = 0

    private init(_ spots: [(position: simd_float3, size: Float, delay: Float)]) {
        entity.components.set(Unreflected())
        let suds = material(NSColor(red: 0.96, green: 0.98, blue: 1, alpha: 1), roughness: 0.55)
        let mesh = MeshResource.generateSphere(radius: 1)
        for spot in spots {
            let blob = ModelEntity(mesh: mesh, materials: [suds])
            blob.position = spot.position
            blob.scale = .zero
            entity.addChild(blob)
            blobs.append((blob, spot.size, spot.delay))
        }
    }

    /// Creeps out across the floor from the middle of the door.
    convenience init(from door: simd_float3) {
        self.init((0..<260).map { _ in
            let reach = Float.random(in: 0...1).squareRoot() * 8.5
            let angle = Float.random(in: 0 ... .pi)
            let spot = door + [cos(angle) * reach * 1.15, 0.1, sin(angle) * reach]
            return (spot, .random(in: 0.35...0.85) * (1.25 - reach / 14), reach / 1.9)
        })
    }

    /// Spreads across the sink from wherever the soap went in. `entity` has to follow the water's surface.
    convenience init(inSinkFrom soap: simd_float3) {
        let room = Kitchen.sinkSize / 2 - 0.4
        self.init((0..<110).map { _ in
            let spot: simd_float3 = [Kitchen.sinkFloor.x + .random(in: -room.x...room.x), 0, Kitchen.sinkFloor.z + .random(in: -room.y...room.y)]
            let reach = distance(simd_float2(spot.x, spot.z), simd_float2(soap.x, soap.z))
            return (spot, .random(in: 0.15...0.4), reach / 3)
        })
    }

    func update(_ dt: Float) {
        time += dt
        for blob in blobs {
            let growth = simd_smoothstep(0, 1.2, time - blob.delay)
            blob.entity.scale = simd_float3(1, 0.8, 1) * blob.size * growth * (1 + 0.04 * sin(time * 2 + blob.delay * 9))
        }
    }
}
