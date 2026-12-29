import AppKit
import RealityKit

/// What dish soap does in a dishwasher.
@MainActor
final class Foam {
    let entity = Entity()
    private var blobs: [(entity: ModelEntity, size: Float, delay: Float)] = []
    private var time: Float = 0

    /// Creeps out across the floor from the middle of the door.
    init(from door: simd_float3) {
        entity.components.set(Unreflected())
        let suds = material(NSColor(red: 0.96, green: 0.98, blue: 1, alpha: 1), roughness: 0.55)
        let mesh = MeshResource.generateSphere(radius: 1)
        for _ in 0..<260 {
            let reach = Float.random(in: 0...1).squareRoot() * 8.5
            let angle = Float.random(in: 0 ... .pi)
            let blob = ModelEntity(mesh: mesh, materials: [suds])
            blob.position = door + [cos(angle) * reach * 1.15, 0.1, sin(angle) * reach]
            blob.scale = .zero
            entity.addChild(blob)
            blobs.append((blob, .random(in: 0.35...0.85) * (1.25 - reach / 14), reach / 1.9))
        }
    }

    func update(_ dt: Float) {
        time += dt
        for blob in blobs {
            let growth = simd_smoothstep(0, 1.2, time - blob.delay)
            blob.entity.scale = simd_float3(1, 0.8, 1) * blob.size * growth * (1 + 0.04 * sin(time * 2 + blob.delay * 9))
        }
    }
}
