import AppKit
import RealityKit

/// A shaky hand that chases its target and never quite gets there.
@MainActor
final class Hand {
    nonisolated static let start: simd_float3 = [0, 7, -2]

    static let gripOffset: simd_float3 = [0, -0.35, -0.3]

    let speed: HandSpeed
    let palm: ModelEntity
    let arm = box([0.6, 34, 0.6], .knit, corner: 0.3)
    let marker = ModelEntity(mesh: torus(radius: 0.35, pipe: 0.04), materials: [UnlitMaterial(color: .systemYellow)])
    private var knuckles: [(entity: Entity, yaw: simd_quatf)] = []
    private var skin: [ModelEntity] = []
    var look = HandLook() {
        didSet { applyLook() }
    }
    /// Around one finger, for anyone who's been in the disposal.
    private let bandage = box([0.5, 0.5, 0.75], at: [0, 0, -0.6], .white, corner: 0.2)
    var isBandaged: Bool {
        get { bandage.isEnabled }
        set { bandage.isEnabled = newValue }
    }
    private var curl: Float = 0
    private var clock: Float = 0

    /// Where the fingers close.
    var gripPoint: simd_float3 { palm.position + palm.orientation.act(Self.gripOffset) }

    var isEnabled = true {
        didSet { [palm, arm, marker].forEach { $0.isEnabled = isEnabled } }
    }

    init(in root: Entity, speed: HandSpeed) {
        self.speed = speed
        marker.components.set(DynamicLightShadowComponent(castsShadow: false))
        marker.components.set(Unreflected())
        palm = box([0.95, 0.32, 0.9], at: Self.start, .white, corner: 0.14)
        skin = [palm]
        for i in 0..<5 {
            let isThumb = i == 4
            let knuckle = Entity()
            knuckle.position = [-0.36 + Float(i) * 0.24, 0, -0.42]
            let finger = box([0.24, 0.24, isThumb ? 0.65 : 0.85], at: [0, 0, isThumb ? -0.3 : -0.38], .white, corner: 0.12)
            skin.append(finger)
            knuckle.addChild(finger)
            palm.addChild(knuckle)
            knuckles.append((knuckle, simd_quatf(angle: 0, axis: [0, 1, 0])))
        }
        applyLook()
        knuckles[1].entity.addChild(bandage)
        isBandaged = false

        let shape = ShapeResource.generateBox(size: [0.95, 0.35, 1.3])
        // Only a held dish hits things. An empty hand sweeping the sink would smash everything on it.
        palm.collision = CollisionComponent(shapes: [shape], filter: .init(group: .hand, mask: []))
        var body = PhysicsBodyComponent(shapes: [shape], mass: 3, mode: .dynamic)
        body.isAffectedByGravity = false
        palm.physicsBody = body
        palm.physicsMotion = PhysicsMotionComponent()

        for entity in [palm, arm, marker] {
            root.addChild(entity)
        }
    }

    private func applyLook() {
        let side: Float = look.isLeft ? 1 : -1
        knuckles[4].entity.position = [0.5 * side, 0, 0.15]
        knuckles[4].yaw = simd_quatf(angle: -0.8 * side, axis: [0, 1, 0])
        skin.forEach { $0.model?.materials = [material(look.tone.color, roughness: 0.45)] }
        arm.model?.materials = [material(.knit, tint: look.shirt.color)]
    }

    func drive(to target: simd_float3, orientation: simd_quatf, gripping: Bool, isCarrying: Bool, dt: Float) {
        clock += dt
        let tremble = simd_float3(sin(clock * 2.3), sin(clock * 3.1), cos(clock * 1.7)) * 0.12
        var wanted = (target + tremble - palm.position) * speed.chase
        let limit = speed.limit(isCarrying: isCarrying)
        if length(wanted) > limit {
            wanted = normalize(wanted) * limit
        }
        let velocity = palm.physicsMotion?.linearVelocity ?? .zero
        palm.physicsMotion = PhysicsMotionComponent(
            linearVelocity: velocity + (wanted - velocity) * (1 - exp(-speed.response * dt)),
            angularVelocity: rotationVector(from: palm.orientation, to: orientation) * 8
        )

        curl += ((gripping ? 1.35 : 0.15) - curl) * (1 - exp(-18 * dt))
        for knuckle in knuckles {
            knuckle.entity.orientation = knuckle.yaw * simd_quatf(angle: -curl, axis: [1, 0, 0])
        }

        let wrist = palm.position + [0, 0, 0.3]
        let along = normalize(simd_float3(look.isLeft ? -6 : 6, 13, 17) - wrist)
        arm.position = wrist + along * 17
        arm.orientation = simd_quatf(from: [0, 1, 0], to: along)
    }
}

/// Axis times angle, taking the short way round.
func rotationVector(from a: simd_quatf, to b: simd_quatf) -> simd_float3 {
    var delta = b * a.inverse
    if delta.real < 0 {
        delta = simd_quatf(vector: -delta.vector)
    }
    return delta.angle < 0.001 ? .zero : delta.axis * delta.angle
}
