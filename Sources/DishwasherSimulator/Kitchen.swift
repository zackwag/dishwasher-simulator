import AppKit
import DishwasherCore
import RealityKit

/// Static scenery plus the moving rack and door. Everything hangs off `root`.
@MainActor
final class Kitchen {
    static let rackHome: simd_float3 = [3.6, 0.9, 0]
    /// Middle of the basin's floor.
    static let sinkFloor: simd_float3 = [-4.6, 4, -6.2]
    /// Inside width and depth.
    static let sinkSize: simd_float2 = [7, 5.2]
    static let counterTop: Float = 5
    static let faucet: simd_float3 = [sinkFloor.x, counterTop, sinkFloor.z - sinkSize.y / 2 - 0.4]
    /// The garbage disposal's button.
    static let disposal: simd_float3 = faucet + [2.3, 0, 0]
    /// Where the Rental's leak pools, in front of the sink.
    static let puddle: simd_float3 = [-2.6, 0, -0.6]
    /// Front edge of the countertop, which overhangs the cabinets a little.
    static let counterEdge: Float = -2.8
    private static let counterBack: Float = -10.2
    private static let paint = NSColor(red: 0.36, green: 0.56, blue: 0.52, alpha: 1)
    /// How far the rack travels to be fully inside.
    static let rackTravel: Float = 6.2
    /// Front of the tines, relative to the rack's center. Everything nearer the player is open.
    static func tineEdge(_ level: Level) -> Float { -level.rackSize.z / 2 + 2.15 }

    static let cameraPosition: simd_float3 = [0, 19, 11.5]
    static let cameraTarget: simd_float3 = [0, 3.4, -2.9]
    static let sunPosition: simd_float3 = [-7, 20, 9]

    let root = Entity()
    let camera = PerspectiveCamera()
    let rack = ModelEntity()
    let door = Entity()
    let machine = Entity()
    private var tiles = ModelEntity()
    /// Told when the floor opens up, for whoever draws the reflection lying on it.
    var onFloorOpened: () -> Void = {}
    /// The water's surface, and the stream from the tap.
    private let water = ModelEntity()
    private let stream = ModelEntity()
    private var suns: [DirectionalLight] = []
    /// The two views through the window.
    private let day = ModelEntity()
    private let night = ModelEntity()
    private(set) var isNight = false
    static let shallow: Float = 0.22
    static let brimming: Float = 0.96

    init(level: Level) {
        var physics = PhysicsSimulationComponent()
        physics.gravity = [0, -20, 0]
        root.components.set(physics)
        addLightsAndCamera()
        addRoom(level)
        addRack(level)
        root.addChild(machine)
    }

    private func addLightsAndCamera() {
        camera.camera.fieldOfViewInDegrees = 46
        camera.look(at: Self.cameraTarget, from: Self.cameraPosition, relativeTo: nil)
        camera.components.set(Unreflected())
        root.addChild(camera)

        // RealityKit's shadows have one fixed edge, so a cluster of suns stands in for one wide light.
        // Their shadows line up where things touch and spread apart with distance.
        let count = 8
        for i in 0..<count {
            let angle = Float(i) * 2.4
            let radius = 1.7 * ((Float(i) + 0.5) / Float(count)).squareRoot()
            let sun = DirectionalLight()
            sun.light = sunlight(share: 1 / Float(count))
            sun.shadow = .init(shadowProjection: .fixed(zNear: 1, zFar: 45, orthographicScale: 15), depthBias: 1.5)
            sun.look(at: .zero, from: Self.sunPosition + [cos(angle) * radius, 0, sin(angle) * radius], relativeTo: nil)
            sun.components.set(Unreflected())
            root.addChild(sun)
            suns.append(sun)
        }
    }

    func setNight(_ isNight: Bool) {
        self.isNight = isNight
        day.isEnabled = !isNight
        night.isEnabled = isNight
        suns.forEach { $0.light = sunlight(share: 1 / Float(suns.count)) }
    }

    /// Moonlight, at night.
    func sunlight(share: Float) -> DirectionalLightComponent {
        if isNight {
            return DirectionalLightComponent(color: NSColor(red: 0.6, green: 0.74, blue: 1, alpha: 1), intensity: 1500 * share)
        }
        return DirectionalLightComponent(color: NSColor(red: 1, green: 0.94, blue: 0.85, alpha: 1), intensity: 4200 * share)
    }

    private func addSolid(_ entity: ModelEntity, size: simd_float3, group: CollisionGroup = .scenery) {
        let shape = ShapeResource.generateBox(size: size)
        entity.collision = CollisionComponent(shapes: [shape], filter: .init(group: group, mask: .all))
        entity.physicsBody = PhysicsBodyComponent(shapes: [shape], mass: 1, material: .generate(friction: 0.5, restitution: 0), mode: .static)
        root.addChild(entity)
    }

    private func addBox(
        _ size: simd_float3, at position: simd_float3, _ surface: Surface, tint: NSColor = .white, roughness: Float = 1
    ) {
        addSolid(box(size, at: position, surface, tint: tint, roughness: roughness), size: size)
    }

    private func addInvisibleBox(_ size: simd_float3, at position: simd_float3, group: CollisionGroup = .scenery) {
        let entity = ModelEntity()
        entity.position = position
        addSolid(entity, size: size, group: group)
    }

    private func addRoom(_ level: Level) {
        let floor = box([60, 1, 40], at: [0, -0.5, 0], .floor)
        floor.components.set(Unreflected())
        addSolid(floor, size: [60, 1, 40], group: .floor)
        tiles = floor

        // Matte, or the floor picks up the window's glare from it.
        var tiles = material(.backsplash)
        tiles.roughness = 0.75
        // Big enough that the floor never reflects past its edges.
        let wall = box([160, 120, 0.2], at: [0, 58, -10.4], .backsplash)
        wall.model?.materials = [tiles]
        root.addChild(wall)
        addWindow()
        // Stops whatever gets thrown at it.
        addInvisibleBox([60, 30, 0.4], at: [0, 20, -10.5])

        let paint = Self.paint
        let opening = level.rackSize.x + 0.4
        let (left, right) = (Self.rackHome.x - opening / 2, Self.rackHome.x + opening / 2)
        let (front, depth, top): (Float, Float, Float) = (-3.2, 7, 4.6)
        let middle = front - depth / 2
        // The left cabinets stop short of the sink's basin, which hangs down into them.
        let (sink, half) = (Self.sinkFloor, Self.sinkSize.x / 2)
        for (from, to, height) in [
            (Float(-20), sink.x - half, top), (sink.x - half, sink.x + half, sink.y - 0.2),
            (sink.x + half, left, top), (right, Float(20), top),
        ] {
            addBox([to - from, height, depth], at: [(from + to) / 2, height / 2, middle], .oak, tint: paint)
        }
        root.addChild(box([half * 2, top, 0.1], at: [sink.x, top / 2, front - 0.05], .oak, tint: paint))
        addCabinetDoors(from: -20, to: left, front: front, height: top, paint)
        addCabinetDoors(from: right, to: 20, front: front, height: top, paint)
        addCounter()
        addSink()
        machine.addChild(box([opening, top, 0.2], at: [Self.rackHome.x, top / 2, front - depth + 0.1], .steel, metallic: 1))
        machine.addChild(box([opening, 0.3, depth], at: [Self.rackHome.x, 0.15, middle], .steel, metallic: 1))

        // Keeps dishes out of the open tub; the rack only enters it after dishes stop simulating.
        addInvisibleBox([opening, top, depth], at: [Self.rackHome.x, top / 2, middle])

        let doorLook = switch level {
        case .new: material(.steel, metallic: 1, roughness: 0.9)
        case .rental: material(NSColor(red: 0.85, green: 0.82, blue: 0.73, alpha: 1), roughness: 0.35)
        case .seventies: material(NSColor(red: 0.62, green: 0.4, blue: 0.07, alpha: 1), roughness: 0.35)
        }
        door.position = [Self.rackHome.x, 0.3, front + 0.1]
        door.addChild(box([opening, 0.2, 4.3], at: [0, 0, 2.15], doorLook, corner: 0.06))
        door.addChild(box([opening * 0.6, 0.15, 0.15], at: [0, -0.2, 3.8], .steel, metallic: 1, corner: 0.07))
        machine.addChild(door)
        addInvisibleBox([opening, 0.2, 4.3], at: [Self.rackHome.x, 0.3, front + 2.25], group: .floor)
    }

    /// Flat pictures of the garden, above the sink.
    private func addWindow() {
        let (width, height): (Float, Float) = (7.4, 2.9)
        let center: simd_float3 = [Self.sinkFloor.x, 7.05, -10.28]
        for (view, name) in [(day, "window-day"), (night, "window-night")] {
            var look = UnlitMaterial()
            if let picture = Assets.picture(name) {
                look.color = .init(texture: .init(picture))
            }
            view.model = ModelComponent(mesh: .generatePlane(width: width, height: height), materials: [look])
            view.position = center
            root.addChild(view)
        }
        night.isEnabled = false

        let paint = material(NSColor(white: 0.9, alpha: 1), roughness: 0.5)
        for side: Float in [-1, 1] {
            root.addChild(box([0.3, height + 0.3, 0.3], at: center + [side * width / 2, 0, 0.1], paint, corner: 0.03))
            root.addChild(box([width, 0.3, 0.3], at: center + [0, side * height / 2, 0.1], paint, corner: 0.03))
        }
        root.addChild(box([0.16, height, 0.16], at: center + [0, 0, 0.08], paint, corner: 0.03))
        root.addChild(box([width + 0.9, 0.16, 0.6], at: center + [0, -height / 2 - 0.2, 0.25], paint, corner: 0.04))
    }

    private func addCabinetDoors(from left: Float, to right: Float, front: Float, height: Float, _ paint: NSColor) {
        let count = ((right - left) / 3).rounded(.up)
        let width = (right - left) / count
        for i in 0..<Int(count) {
            let x = left + (Float(i) + 0.5) * width
            let (w, h) = (width - 0.16, height - 0.7)
            let y = height / 2 + 0.2
            for side: Float in [-1, 1] {
                root.addChild(box([w, 0.5, 0.14], at: [x, y + side * (h / 2 - 0.25), front], .oak, tint: paint))
                root.addChild(box([0.5, h, 0.14], at: [x + side * (w / 2 - 0.25), y, front], .oak, tint: paint))
            }
            let knob = ModelEntity(mesh: .generateSphere(radius: 0.11), materials: [material(.steel, metallic: 1, roughness: 0.7)])
            knob.position = [x + (i.isMultiple(of: 2) ? 1 : -1) * (w / 2 - 0.25), y + h / 2 - 0.8, front + 0.17]
            root.addChild(knob)
        }
    }

    /// Four slabs of marble around the hole for the sink.
    private func addCounter() {
        let (sink, half) = (Self.sinkFloor, Self.sinkSize / 2)
        let (left, right) = (sink.x - half.x, sink.x + half.x)
        let (back, front) = (sink.z - half.y, sink.z + half.y)
        for (x0, x1, z0, z1) in [
            (Float(-20), left, Self.counterBack, Self.counterEdge), (right, Float(20), Self.counterBack, Self.counterEdge),
            (left, right, Self.counterBack, back), (left, right, front, Self.counterEdge),
        ] {
            let size: simd_float3 = [x1 - x0, 0.4, z1 - z0]
            // Square edges, so the slabs meet without a visible seam.
            let slab = box(size, at: [(x0 + x1) / 2, Self.counterTop - 0.2, (z0 + z1) / 2], .marble, roughness: 0.6, corner: 0)
            addSolid(slab, size: size)
        }
    }

    private func addSink() {
        let (c, s) = (Self.sinkFloor, Self.sinkSize)
        let wall: Float = 0.2
        let depth = Self.counterTop - c.y - 0.06
        let y = c.y + depth / 2
        func steel(_ size: simd_float3, at position: simd_float3) {
            addSolid(box(size, at: position, .steel, metallic: 1), size: size)
        }
        steel([s.x, 0.2, s.y], at: [c.x, c.y - 0.1, c.z])
        for side: Float in [-1, 1] {
            // Set just inside the marble, like an undermount sink's lip.
            steel([s.x, depth, wall], at: [c.x, y, c.z + side * (s.y - wall + 0.1) / 2])
            steel([wall, depth, s.y], at: [c.x + side * (s.x - wall + 0.1) / 2, y, c.z])
        }

        water.model = ModelComponent(mesh: .generateBox(size: [s.x - wall * 2, 0.02, s.y - wall * 2]), materials: [Self.wet])
        stream.model = ModelComponent(mesh: .generateBox(size: [0.16, 1, 0.16], cornerRadius: 0.07), materials: [Self.wet])
        for entity in [water, stream] {
            entity.components.set(DynamicLightShadowComponent(castsShadow: false))
            root.addChild(entity)
        }
        setWater(depth: Self.shallow, isRunning: false)
        addFaucet(at: Self.faucet)

        let drain = ModelEntity(mesh: .generateCylinder(height: 0.02, radius: 0.55), materials: [material(NSColor(white: 0.02, alpha: 1), roughness: 0.4)])
        drain.position = c + [0, 0.01, 0]
        root.addChild(drain)
        root.addChild(box([0.7, 0.24, 0.5], at: Self.disposal + [0, 0.12, 0], .steel, metallic: 1, roughness: 0.6, corner: 0.06))
        let button = ModelEntity(mesh: .generateCylinder(height: 0.16, radius: 0.17), materials: [material(NSColor(red: 0.8, green: 0.08, blue: 0.06, alpha: 1), roughness: 0.3)])
        button.position = Self.disposal + [0, 0.3, 0]
        root.addChild(button)
    }

    /// Walls that only dishes notice, up around the sink while the opening pile tumbles in.
    func makeSinkFence() -> Entity {
        let (s, height) = (Self.sinkSize, Float(12))
        let shapes = [Float(-1), 1].flatMap { side in [
            ShapeResource.generateBox(size: [s.x + 1, height, 0.5]).offsetBy(translation: [0, height / 2, side * (s.y / 2 + 0.05)]),
            ShapeResource.generateBox(size: [0.5, height, s.y + 1]).offsetBy(translation: [side * (s.x / 2 + 0.05), height / 2, 0]),
        ] }
        let fence = ModelEntity()
        fence.position = Self.sinkFloor
        fence.collision = CollisionComponent(shapes: shapes, filter: .init(group: .fence, mask: .dish))
        fence.physicsBody = PhysicsBodyComponent(shapes: shapes, mass: 1, material: .generate(friction: 0, restitution: 0), mode: .static)
        return fence
    }

    private static var wet: PhysicallyBasedMaterial {
        var water = material(NSColor(red: 0.55, green: 0.68, blue: 0.7, alpha: 1), roughness: 0.06, opacity: 0.3)
        water.clearcoat = 1.0
        return water
    }

    func setWater(depth: Float, isRunning: Bool) {
        let surface = Self.sinkFloor.y + depth
        let spout = Self.faucet + [0, 1.2, 1.2]
        water.position = [Self.sinkFloor.x, surface, Self.sinkFloor.z]
        stream.isEnabled = isRunning
        stream.position = [spout.x, (spout.y + surface) / 2, spout.z]
        stream.scale.y = spout.y - surface
    }

    /// Swaps the floor for one with a hole in it.
    func openFloor() {
        tiles.model?.mesh = Collapse.floorMesh()
        tiles.position = .zero
        onFloorOpened()
    }

    /// Pours over the counter's front edge.
    static func makeOverflow() -> Entity {
        let size: simd_float3 = [sinkSize.x, 0.02, counterEdge - sinkFloor.z - sinkSize.y / 2 + 0.1]
        let sheet = ModelEntity(mesh: .generateBox(size: size), materials: [wet])
        sheet.position = [0, 0.02, -size.z / 2]
        let overflow = Effects.waterfall(width: sinkSize.x)
        overflow.position = [sinkFloor.x, counterTop, counterEdge + 0.1]
        overflow.addChild(sheet)
        return overflow
    }

    /// Scenery only, so it can't snag a dish.
    private func addFaucet(at base: simd_float3) {
        let chrome = material(NSColor(white: 0.85, alpha: 1), roughness: 0.12, metallic: 1)
        root.addChild(box([1.7, 0.12, 0.42], at: base + [0, 0.1, 0], chrome, corner: 0.06))
        root.addChild(box([0.24, 1.5, 0.24], at: base + [0, 0.8, 0], chrome, corner: 0.12))
        for side: Float in [-1, 1] {
            root.addChild(box([0.2, 0.4, 0.2], at: base + [side * 0.65, 0.3, 0], chrome, corner: 0.1))
            root.addChild(box([0.5, 0.12, 0.12], at: base + [side * 0.78, 0.5, 0], chrome, corner: 0.06))
        }
        let (radius, steps): (Float, Int) = (0.6, 14)
        for i in 0...steps {
            let angle = Float(i) / Float(steps) * .pi
            let bend = box([0.22, 0.32, 0.22], at: base + [0, 1.5 + sin(angle) * radius, radius - cos(angle) * radius], chrome, corner: 0.11)
            bend.orientation = simd_quatf(angle: angle, axis: [1, 0, 0])
            root.addChild(bend)
        }
        root.addChild(box([0.24, 0.4, 0.24], at: base + [0, 1.35, radius * 2], chrome, corner: 0.08))
    }

    private func addRack(_ level: Level) {
        let size = level.rackSize
        var wire = material(NSColor(red: 0.3, green: 0.36, blue: 0.45, alpha: 1), roughness: 0.3)
        wire.clearcoat = 1.0
        var solids = [ShapeResource.generateBox(size: [size.x, 0.1, size.z]).offsetBy(translation: [0, -0.05, 0])]

        for side: Float in [-1, 1] {
            solids.append(.generateBox(size: [size.x, 0.7, 0.1]).offsetBy(translation: [0, 0.35, side * size.z / 2]))
            solids.append(.generateBox(size: [0.1, 0.7, size.z]).offsetBy(translation: [side * size.x / 2, 0.35, 0]))
            for y: Float in [0.05, 0.35, 0.65] {
                rack.addChild(box([size.x, 0.08, 0.08], at: [0, y, side * size.z / 2], wire, corner: 0.04))
                rack.addChild(box([0.08, 0.08, size.z], at: [side * size.x / 2, y, 0], wire, corner: 0.04))
            }
        }
        for x in stride(from: -size.x / 2, through: size.x / 2, by: 0.4) {
            rack.addChild(box([0.05, 0.05, size.z], at: [x, -0.03, 0], wire, corner: 0.025))
        }
        for z in stride(from: -size.z / 2, through: size.z / 2, by: 0.8) {
            rack.addChild(box([size.x, 0.05, 0.05], at: [0, -0.05, z], wire, corner: 0.025))
        }

        // Tines fill the back half, spaced for plates. The open front half is for everything else.
        for x in stride(from: -size.x / 2 + 0.5, through: size.x / 2 - 0.4, by: 0.6) {
            for z in [-size.z / 2 + 0.7, Self.tineEdge(level) - 0.05] where Float.random(in: 0..<1) >= level.missingTines {
                rack.addChild(box([0.1, 1, 0.1], at: [x, 0.5, z], wire, corner: 0.05))
                solids.append(.generateCapsule(height: 1, radius: 0.05).offsetBy(translation: [x, 0.5, z]))
            }
        }
        rack.position = Self.rackHome
        rack.orientation = simd_quatf(angle: -level.sag, axis: [0, 0, 1])
        rack.collision = CollisionComponent(shapes: solids, filter: .init(group: .scenery, mask: .all))
        rack.physicsBody = PhysicsBodyComponent(
            shapes: solids, mass: 10, material: .generate(friction: 0.6, restitution: 0), mode: .kinematic
        )
        root.addChild(rack)
    }
}
