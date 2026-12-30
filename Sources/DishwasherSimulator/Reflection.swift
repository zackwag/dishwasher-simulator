import Metal
import MetalPerformanceShaders
import RealityKit

/// Marks things the floor shouldn't reflect: the floor itself, lights and the camera.
struct Unreflected: Component {}

/// A real-time planar reflection. RealityKit has none built in, so a second renderer draws a copy of the
/// scene from a camera mirrored below the floor, and a sheet over the tiles shows the result.
@MainActor
final class Reflection {
    /// Wider than any window needs, so one texture serves every window shape.
    private static let aspect: Float = 2.4
    private static let size = (width: 1536, height: 640)

    @MainActor
    private final class Mirror {
        let source: Entity
        let copy = Entity()
        var children: [Mirror] = []

        init(_ source: Entity) {
            self.source = source
            copy.components[ModelComponent.self] = source.components[ModelComponent.self]
        }

        func update() {
            copy.transform = source.transform
            copy.isEnabled = source.isEnabled
            let current = source.children.filter { !$0.components.has(Unreflected.self) }
            if current.count != children.count || !zip(current, children).allSatisfy({ $0 === $1.source }) {
                let old = Dictionary(uniqueKeysWithValues: children.map { ($0.source.id, $0) })
                children.forEach { $0.copy.removeFromParent() }
                children = current.map { old[$0.id] ?? Mirror($0) }
                children.forEach { copy.addChild($0.copy) }
            }
            children.forEach { $0.update() }
        }
    }

    private let renderer: RealityRenderer
    private let mirror: Mirror
    private let queue: MTLCommandQueue
    private let blur: MPSImageGaussianBlur
    private let output: LowLevelTexture
    /// One is drawn into while the other, a frame old, is blurred for display.
    private var frames: [MTLTexture]
    private var hasDrawn = false
    private let sheet: ModelEntity
    private let sun = DirectionalLight()

    init?(of kitchen: Kitchen) {
        let target = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float, width: Self.size.width, height: Self.size.height, mipmapped: false)
        target.usage = [.renderTarget, .shaderRead]
        target.storageMode = .private
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let first = device.makeTexture(descriptor: target), let second = device.makeTexture(descriptor: target),
              let renderer = try? RealityRenderer(),
              let output = try? LowLevelTexture(descriptor: .init(
                  pixelFormat: .rgba16Float, width: Self.size.width, height: Self.size.height,
                  textureUsage: [.shaderRead, .shaderWrite])),
              let texture = try? TextureResource(from: output) else {
            return nil
        }
        self.queue = queue
        self.renderer = renderer
        self.output = output
        frames = [first, second]
        // A little blur reads as polished stone; none reads as a mirror.
        blur = MPSImageGaussianBlur(device: device, sigma: 2.2)
        blur.edgeMode = .clamp

        mirror = Mirror(kitchen.root)
        renderer.entities.append(mirror.copy)
        // The sheet is tone mapped along with the rest of the scene.
        renderer.cameraSettings.isToneMappingEnabled = false
        sun.look(at: .zero, from: Kitchen.sunPosition, relativeTo: nil)
        renderer.entities.append(sun)

        let camera = PerspectiveCamera()
        camera.camera.fieldOfViewInDegrees = kitchen.camera.camera.fieldOfViewInDegrees
        let flip: simd_float3 = [1, -1, 1]
        camera.look(at: Kitchen.cameraTarget * flip, from: Kitchen.cameraPosition * flip, relativeTo: nil)
        renderer.entities.append(camera)
        renderer.activeCamera = camera

        var look = UnlitMaterial()
        look.color = .init(tint: .white, texture: .init(texture))
        look.blending = .transparent(opacity: 0.4)
        sheet = ModelEntity(mesh: Self.sheet(seenFrom: camera), materials: [look])
        sheet.position.y = 0.004
        sheet.components.set(Unreflected())
        sheet.components.set(DynamicLightShadowComponent(castsShadow: false))
        sheet.isEnabled = false
        kitchen.root.addChild(sheet)
        relight(kitchen)
        kitchen.onFloorOpened = { [weak sheet] in
            sheet?.model?.mesh = Self.sheet(seenFrom: camera, aroundHole: true)
        }
    }

    func relight(_ kitchen: Kitchen) {
        renderer.lighting.resource = Assets.kitchenLight(isNight: kitchen.isNight)
        sun.light = kitchen.sunlight(share: 1)
    }

    /// Must not be called from a scene event: RealityKit won't start one render inside another.
    func update(deltaTime: TimeInterval) {
        mirror.update()
        guard let target = try? RealityRenderer.CameraOutput(.singleProjection(colorTexture: frames[0])),
              (try? renderer.updateAndRender(deltaTime: deltaTime, cameraOutput: target)) != nil else {
            return
        }
        // The first frame has nothing older to show, and an undrawn texture is full of garbage.
        if hasDrawn, let commands = queue.makeCommandBuffer() {
            blur.encode(commandBuffer: commands, sourceTexture: frames[1], destinationTexture: output.replace(using: commands))
            commands.commit()
            sheet.isEnabled = true
        }
        hasDrawn = true
        frames.swapAt(0, 1)
    }

    /// Covers the visible floor. Each corner's texture coordinate is where the mirrored camera sees it,
    /// which never changes because neither camera moves. The fine grid hides perspective error.
    private static func sheet(seenFrom camera: PerspectiveCamera, aroundHole: Bool = false) -> MeshResource {
        let (columns, rows) = (aroundHole ? Collapse.sides : 72, 48)
        let slope = tan(camera.camera.fieldOfViewInDegrees * .pi / 360)
        var points: [simd_float3] = []
        var coordinates: [simd_float2] = []
        var indices: [UInt32] = []
        for row in 0...rows {
            for column in 0...columns {
                var point: simd_float3 = [Float(column) / Float(columns) * 32 - 16, 0, Float(row) / Float(rows) * 12.4 - 3.2]
                if aroundHole {
                    // Rings instead of rows, from the hole's edge outward. Backward, to face up.
                    let rim = Collapse.rim(columns - column)
                    let outward: simd_float3 = normalize(rim - Collapse.center) * 20
                    let edge: simd_float3 = simd_clamp(Collapse.center + outward, [-16, 0, -3.2], [16, 0, 9.2])
                    point = rim + (edge - rim) * (Float(row) / Float(rows))
                }
                let seen = camera.convert(position: point, from: nil)
                points.append(point)
                coordinates.append([seen.x / -seen.z / slope / aspect, seen.y / -seen.z / slope] / 2 + 0.5)
                if row < rows, column < columns {
                    let n = UInt32(row * (columns + 1) + column)
                    let below = n + UInt32(columns + 1)
                    indices += [n, below, n + 1, n + 1, below, below + 1]
                }
            }
        }
        var mesh = MeshDescriptor()
        mesh.positions = .init(points)
        mesh.normals = .init(points.map { _ in [0, 1, 0] })
        mesh.textureCoordinates = .init(coordinates)
        mesh.primitives = .triangles(indices)
        // A fixed grid, so a failure here is a programming error.
        return try! .generate(from: [mesh])
    }
}
