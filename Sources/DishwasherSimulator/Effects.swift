import AppKit
import RealityKit

/// GPU particle emitters. Each returns an entity to place, then remove once it has faded.
@MainActor
enum Effects {
    private typealias Color = ParticleEmitterComponent.ParticleEmitter.ParticleColor

    /// Billows out when the dishwasher opens.
    static func steam(width: Float) -> Entity {
        emitter(shape: .box, size: [width, 2.5, 0.5], speed: 1.2, direction: [0, 0.5, 1]) {
            $0.emissionDuration = 1.6
            $0.main.birthRate = 130
            $0.main.lifeSpan = 2.4
            $0.main.size = 0.9
            $0.main.sizeVariation = 0.4
            $0.main.sizeMultiplierAtEndOfLifespan = 2.6
            $0.main.acceleration = [0, 1.4, 0]
            $0.main.noiseStrength = 0.4
            $0.main.color = .constant(.single(NSColor(white: 1, alpha: 0.13)))
            $0.main.blendMode = .alpha
        }
    }

    /// Leaks past the door while it washes.
    static func suds(width: Float) -> Entity {
        emitter(shape: .box, size: [width, 0.2, 0.2], speed: 0.9, direction: [0, 0.6, 1]) {
            $0.emissionDuration = 3.2
            $0.main.birthRate = 45
            $0.main.lifeSpan = 1.8
            $0.main.size = 0.1
            $0.main.sizeVariation = 0.07
            $0.main.acceleration = [0, 0.7, 0]
            $0.main.spreadingAngle = 0.7
            $0.main.noiseStrength = 0.5
            $0.main.color = .constant(.single(NSColor(red: 0.85, green: 0.95, blue: 1, alpha: 0.75)))
            $0.main.blendMode = .alpha
        }
    }

    /// Fans out of the burst faucet until someone shuts it off.
    static func spray() -> Entity {
        emitter(shape: .sphere, size: [0.3, 0.3, 0.3], speed: 8, direction: [0.15, 1, 0.7]) {
            $0.emissionDuration = .infinity
            $0.main.birthRate = 1600
            $0.main.lifeSpan = 1.3
            $0.main.size = 0.2
            $0.main.sizeVariation = 0.1
            $0.main.acceleration = [0, -14, 0]
            $0.main.spreadingAngle = 0.6
            $0.main.color = .constant(.single(NSColor(red: 0.8, green: 0.92, blue: 1, alpha: 0.8)))
            $0.main.blendMode = .alpha
        }
    }

    static func waterfall(width: Float) -> Entity {
        emitter(shape: .box, size: [width, 0.05, 0.1], speed: 0.8, direction: [0, -0.2, 1]) {
            $0.emissionDuration = .infinity
            $0.main.birthRate = 1300
            $0.main.lifeSpan = 0.8
            $0.main.size = 0.16
            $0.main.sizeVariation = 0.08
            $0.main.acceleration = [0, -14, 0]
            $0.main.color = .constant(.single(NSColor(red: 0.8, green: 0.92, blue: 1, alpha: 0.7)))
            $0.main.blendMode = .alpha
        }
    }

    /// One toaster's last act.
    static func sparks() -> Entity {
        emitter(shape: .sphere, size: [1, 0.6, 0.6], speed: 9, burst: 700) {
            $0.main.lifeSpan = 1.4
            $0.main.lifeSpanVariation = 0.5
            $0.main.size = 0.24
            $0.main.sizeVariation = 0.12
            $0.main.acceleration = [0, -12, 0]
            $0.main.color = .constant(.single(NSColor(red: 1, green: 0.62, blue: 0.1, alpha: 1)))
            $0.main.blendMode = .alpha
        }
    }

    /// Ceramic dust from a shattered dish.
    static func dust() -> Entity {
        emitter(shape: .sphere, size: [0.5, 0.5, 0.5], speed: 2.5, burst: 140) {
            $0.main.lifeSpan = 0.9
            $0.main.size = 0.13
            $0.main.sizeVariation = 0.1
            $0.main.sizeMultiplierAtEndOfLifespan = 2.5
            $0.main.acceleration = [0, -3, 0]
            $0.main.dampingFactor = 3
            $0.main.color = .constant(.single(NSColor(white: 0.95, alpha: 0.4)))
            $0.main.blendMode = .alpha
        }
    }

    /// Twinkles over a dish that came out clean.
    static func sparkle() -> Entity {
        emitter(shape: .sphere, size: [1.4, 1.4, 1.4], speed: 0.5, burst: 26) {
            $0.main.lifeSpan = 1.3
            $0.main.lifeSpanVariation = 0.6
            $0.main.size = 0.09
            $0.main.sizeVariation = 0.05
            $0.main.color = .constant(.single(NSColor(red: 1, green: 0.95, blue: 0.7, alpha: 1)))
            $0.main.blendMode = .additive
        }
    }

    private struct Settings {
        var main: ParticleEmitterComponent.ParticleEmitter
        var emissionDuration = 0.1
    }

    private static func emitter(
        shape: ParticleEmitterComponent.EmitterShape, size: simd_float3, speed: Float,
        direction: simd_float3? = nil, burst: Int? = nil, _ configure: (inout Settings) -> Void
    ) -> Entity {
        var particles = ParticleEmitterComponent()
        var settings = Settings(main: particles.mainEmitter)
        settings.main.opacityCurve = .quickFadeInOut
        configure(&settings)
        particles.emitterShape = shape
        particles.emitterShapeSize = size
        particles.birthLocation = .volume
        particles.birthDirection = direction == nil ? .normal : .world
        particles.emissionDirection = normalize(direction ?? [0, 1, 0])
        particles.speed = speed
        particles.speedVariation = speed * 0.4
        particles.mainEmitter = settings.main
        particles.timing = settings.emissionDuration.isFinite
            ? .once(warmUp: 0, emit: .init(duration: settings.emissionDuration)) : .repeating(warmUp: 0, emit: .init(duration: 1))
        if let burst {
            particles.mainEmitter.birthRate = 0
            particles.burstCount = burst
            particles.burst()
        }
        let entity = Entity()
        entity.components.set(particles)
        return entity
    }
}
