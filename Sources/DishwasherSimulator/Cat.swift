import AppKit
import RealityKit

/// Wanders in, pushes things off the counter, and naps in the rack. Has no physics, only opinions.
@MainActor
final class Cat {
    enum Mood { case prowling, swatting, showingOff, jumpingIn, napping, held, landing, leaving }

    /// Where to pick it up, in its own space.
    private static let scruff: simd_float3 = [0, 1.9, 0.6]

    let entity = Entity()
    var mood = Mood.prowling
    /// Things it still means to push off.
    var grudges = 2
    /// Sometimes there's something it wants the player to see first.
    var isShameless = Bool.random()
    var moodTime: Float = 0
    /// Where it comes down once it's let go of.
    var landing: simd_float3 = .zero
    var isCatchable: Bool { mood != .landing && mood != .leaving }
    var scruff: simd_float3 { entity.convert(position: Self.scruff, to: nil) }
    private var legs: [Entity] = []
    private let tail = Entity()
    private var clock: Float = 0
    private var jump: (from: simd_float3, progress: Float)?

    init(at position: simd_float3) {
        entity.position = position
        let fur = material(NSColor(red: 0.82, green: 0.45, blue: 0.16, alpha: 1), roughness: 0.95)
        let cream = material(NSColor(red: 0.95, green: 0.86, blue: 0.72, alpha: 1), roughness: 0.95)
        let dark = material(NSColor(white: 0.05, alpha: 1), roughness: 0.2)
        func ball(_ size: simd_float3, at position: simd_float3, _ look: PhysicallyBasedMaterial, in parent: Entity? = nil) {
            let part = ModelEntity(mesh: .generateSphere(radius: 0.5), materials: [look])
            part.scale = size
            part.position = position
            (parent ?? entity).addChild(part)
        }
        // It faces +z.
        ball([0.85, 0.85, 1.9], at: [0, 0.95, 0], fur)
        ball([0.6, 0.55, 0.7], at: [0, 0.85, 0.65], cream)
        ball([0.78, 0.7, 0.7], at: [0, 1.55, 1], fur)
        ball([0.36, 0.26, 0.26], at: [0, 1.43, 1.3], cream)
        ball([0.09, 0.07, 0.07], at: [0, 1.5, 1.43], dark)
        for side: Float in [-1, 1] {
            ball([0.12, 0.15, 0.08], at: [side * 0.18, 1.66, 1.3], dark)
            let ear = ModelEntity(mesh: .generateCone(height: 0.34, radius: 0.15), materials: [fur])
            ear.position = [side * 0.23, 1.95, 0.97]
            entity.addChild(ear)
            for z: Float in [-0.6, 0.6] {
                let leg = Entity()
                leg.position = [side * 0.25, 0.75, z]
                ball([0.22, 0.8, 0.24], at: [0, -0.37, 0], fur, in: leg)
                ball([0.24, 0.16, 0.32], at: [0, -0.68, 0.05], cream, in: leg)
                legs.append(leg)
                entity.addChild(leg)
            }
        }
        let pink = material(NSColor(red: 0.75, green: 0.2, blue: 0.3, alpha: 1), roughness: 0.8)
        for angle: Float in [-.pi / 4, .pi / 4] {
            let line = ModelEntity(mesh: .generateBox(size: [0.4, 0.1, 0.1], cornerRadius: 0.05), materials: [pink])
            line.position = [0, 0.86, -0.94]
            line.orientation = simd_quatf(angle: angle, axis: [0, 0, 1])
            entity.addChild(line)
        }
        tail.position = [0, 1.15, -0.85]
        for i in 0..<7 {
            let bend = Float(i) / 6
            ball([0.2, 0.3, 0.2], at: [0, bend * 1.1, -0.35 * sin(bend * .pi / 2)], i == 6 ? cream : fur, in: tail)
        }
        entity.addChild(tail)
    }

    func become(_ mood: Mood) {
        self.mood = mood
        moodTime = 0
        jump = nil
    }

    /// Hangs sideways with its back end down, on the side the arm doesn't hide.
    func dangle(from grip: simd_float3, isLeftHand: Bool) {
        let turn = simd_quatf(angle: isLeftHand ? -.pi / 2 : .pi / 2, axis: [0, 1, 0])
        entity.orientation = turn * simd_quatf(angle: -0.7, axis: [1, 0, 0])
        entity.position = grip - entity.orientation.act(Self.scruff)
    }

    func idle(_ dt: Float) {
        clock += dt
        moodTime += dt
        let lift: Float = mood == .showingOff ? min(moodTime * 2, 1) : 0
        tail.orientation = simd_quatf(angle: lift, axis: [1, 0, 0]) * simd_quatf(angle: sin(clock * 2.2) * 0.4, axis: [0, 0, 1])
        let isLoaf = mood == .napping
        legs.forEach { $0.isEnabled = !isLoaf }
    }

    /// Turns its back on the player.
    func showOff(_ dt: Float) {
        entity.orientation = simd_slerp(entity.orientation, simd_quatf(angle: .pi, axis: [0, 1, 0]), min(dt * 8, 1))
    }

    /// True once it gets there. Big changes in height are jumped.
    func move(to goal: simd_float3, _ dt: Float, speed: Float = 3.5) -> Bool {
        let offset = goal - entity.position
        let flat = simd_float3(offset.x, 0, offset.z)
        if length(flat) > 0.05 {
            let turn = simd_quatf(angle: atan2(flat.x, flat.z), axis: [0, 1, 0])
            entity.orientation = simd_slerp(entity.orientation, turn, min(dt * 8, 1))
        }
        if jump != nil || abs(offset.y) > 0.5 {
            var leap = jump ?? (entity.position, 0)
            leap.progress = min(leap.progress + dt / 0.7, 1)
            entity.position = mix(leap.from, goal, t: leap.progress) + [0, sin(leap.progress * .pi) * 1.8, 0]
            jump = leap.progress < 1 ? leap : nil
            return leap.progress == 1
        }
        for (i, leg) in legs.enumerated() {
            leg.orientation = simd_quatf(angle: sin(clock * 11 + (i == 0 || i == 3 ? 0 : .pi)) * 0.45, axis: [1, 0, 0])
        }
        let step = speed * dt
        guard length(offset) > step else {
            entity.position = goal
            return true
        }
        entity.position += normalize(offset) * step
        return false
    }
}
