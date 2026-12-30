import AppKit
import DishwasherCore
@testable import DishwasherSimulator
import Metal
import RealityKit
import XCTest

/// Part of a frame, as sRGB bytes in BGRA order.
private struct Picture {
    let pixels: [UInt8]

    /// Red, green and blue, from 0 to 1.
    var average: simd_float3 {
        var sum = SIMD3<Int>.zero
        for i in stride(from: 0, to: pixels.count, by: 4) {
            sum &+= SIMD3(Int(pixels[i + 2]), Int(pixels[i + 1]), Int(pixels[i]))
        }
        let scale = Float(pixels.count / 4 * 255)
        return simd_float3(Float(sum.x), Float(sum.y), Float(sum.z)) / scale
    }

    var brightness: Float { average.sum() / 3 }

    var colorCount: Int {
        var colors: Set<UInt32> = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let blue = UInt32(pixels[i])
            let green = UInt32(pixels[i + 1]) << 8
            let red = UInt32(pixels[i + 2]) << 16
            colors.insert(red | green | blue)
        }
        return colors.count
    }

    /// How far apart the two are per channel, from 0 to 1.
    func difference(_ other: Picture) -> Float {
        var sum = 0
        for (a, b) in zip(pixels, other.pixels) {
            sum += abs(Int(a) - Int(b))
        }
        return Float(sum) / Float(pixels.count / 4 * 3 * 255)
    }
}

/// Draws real frames off screen and checks what's in them.
@MainActor
final class RenderTests: XCTestCase {
    private typealias Spots = (simd_float3, simd_float3)
    /// Opposite corners of the kitchen's surfaces.
    private static let window: Spots = ([-8, 8.3, -10.2], [-1.2, 5.9, -10.2])
    private static let floor: Spots = ([-9, 0, -1], [-3, 0, 3])
    private static let machine: Spots = ([1.6, 0.4, -2.5], [5.6, 0.4, 0.8])
    private static let counter: Spots = ([4, 5, -8], [8, 5, -4])
    private static let width = 960
    private static let height = 600

    private var renderer: RealityRenderer!
    private var target: MTLTexture!
    private var kitchen: Kitchen!
    private var reflection: Reflection?

    override func setUp() async throws {
        let look = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: Self.width, height: Self.height, mipmapped: false)
        look.usage = [.renderTarget, .shaderRead]
        look.storageMode = .shared
        guard let device = MTLCreateSystemDefaultDevice(), let texture = device.makeTexture(descriptor: look) else {
            throw XCTSkip("Rendering tests SKIPPED: this machine has no graphics device.")
        }
        target = texture
        renderer = try RealityRenderer()
        let card = ModelEntity(mesh: .generatePlane(width: 9, height: 9), materials: [UnlitMaterial(color: .white)])
        let camera = PerspectiveCamera()
        camera.position.z = 1
        renderer.entities.append(contentsOf: [card, camera])
        renderer.activeCamera = camera
        if try draw().brightness < 0.5 {
            throw XCTSkip("Rendering tests SKIPPED: this graphics device can't draw a white card.")
        }
        await Assets.loadKitchenLights()
    }

    override func tearDown() async throws {
        reflection = nil
        kitchen = nil
        renderer = nil
        target = nil
    }

    private func show(_ kitchen: Kitchen) throws {
        self.kitchen = kitchen
        renderer = try RealityRenderer()
        renderer.entities.append(kitchen.root)
        renderer.activeCamera = kitchen.camera
        reflection = try XCTUnwrap(Reflection(of: kitchen))
        setNight(false)
    }

    private func setNight(_ isNight: Bool) {
        kitchen.setNight(isNight)
        renderer.lighting.resource = Assets.kitchenLight(isNight: isNight)
        reflection?.relight(kitchen)
    }

    /// The reflection is drawn a frame or two behind.
    private func draw(frames: Int = 4, _ deltaTime: Double = 0.001) throws -> Picture {
        for _ in 0..<frames {
            reflection?.update(deltaTime: deltaTime)
            let drawn = expectation(description: "a frame")
            let output = try RealityRenderer.CameraOutput(.singleProjection(colorTexture: target))
            try renderer.updateAndRender(deltaTime: deltaTime, cameraOutput: output, onComplete: { _ in drawn.fulfill() })
            wait(for: [drawn], timeout: 30)
        }
        var pixels = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
        let all = MTLRegionMake2D(0, 0, Self.width, Self.height)
        target.getBytes(&pixels, bytesPerRow: Self.width * 4, from: all, mipmapLevel: 0)
        return Picture(pixels: pixels)
    }

    /// The part of a frame between two spots in the kitchen.
    private func crop(_ picture: Picture, _ spots: Spots) -> Picture {
        let slope = tan(kitchen.camera.camera.fieldOfViewInDegrees * .pi / 360)
        func pixel(_ spot: simd_float3) -> (x: Int, y: Int) {
            let seen = kitchen.camera.convert(position: spot, from: nil)
            let scale: Float = Float(Self.height) / 2 / slope / -seen.z
            let x = Self.width / 2 + Int(seen.x * scale)
            let y = Self.height / 2 - Int(seen.y * scale)
            return (min(max(x, 0), Self.width), min(max(y, 0), Self.height))
        }
        let (a, b) = (pixel(spots.0), pixel(spots.1))
        let (left, right) = (min(a.x, b.x), max(a.x, b.x))
        var pixels: [UInt8] = []
        for y in min(a.y, b.y)..<max(a.y, b.y) {
            let row = y * Self.width
            let start = (row + left) * 4
            let end = (row + right) * 4
            pixels += picture.pixels[start..<end]
        }
        return Picture(pixels: pixels)
    }

    func testEveryPictureLoads() throws {
        for surface: Surface in [.floor, .marble, .backsplash, .steel, .oak, .knit] {
            let maps: [(String, TextureResource.Semantic)] = [("color", .color), ("normal", .normal), ("rough", .raw)]
            for (map, semantic) in maps {
                let texture = try XCTUnwrap(Assets.texture(surface, map, semantic), "\(surface) \(map)").resource
                XCTAssert((256...8192).contains(texture.width) && (256...8192).contains(texture.height), "\(surface) \(map)")
            }
        }
        for name in ["window-day", "window-night"] {
            XCTAssertGreaterThan(try XCTUnwrap(Assets.picture(name), name).width, 256, name)
        }
        XCTAssertNotNil(Assets.kitchenLight(isNight: false))
        XCTAssertNotNil(Assets.kitchenLight(isNight: true))
        XCTAssertGreaterThan(RootView.logo.size.width, RootView.logo.size.height)
        XCTAssertGreaterThan(RootView.logo.size.height, 100)
        let icon = try XCTUnwrap(Assets.url("AppIcon", "icns").flatMap(NSImage.init(contentsOf:)))
        let sizes = icon.representations.map(\.pixelsWide)
        XCTAssert(sizes.contains(1024) && sizes.contains { $0 <= 32 }, "\(sizes)")
        XCTAssert(icon.representations.allSatisfy { $0.pixelsWide == $0.pixelsHigh })
    }

    func testEveryLevelDrawsItsOwnDishwasher() throws {
        var doors: [simd_float3] = []
        for level in Level.allCases {
            try show(Game(level: level).kitchen)
            let frame = try draw()
            XCTAssertGreaterThan(frame.colorCount, 1000, level.rawValue)
            XCTAssert((0.2...0.9).contains(frame.brightness), "\(level.rawValue): \(frame.brightness)")
            let door = crop(frame, Self.machine).average
            for other in doors {
                XCTAssertGreaterThan(distance(door, other), 0.05, level.rawValue)
            }
            doors.append(door)
        }
    }

    func testNightIsDarkerAndChangesTheView() throws {
        try show(Kitchen(level: .new))
        let day = try draw()
        setNight(true)
        let night = try draw()
        let view = crop(night, Self.window)
        XCTAssertLessThan(night.brightness, day.brightness * 0.7)
        XCTAssertLessThan(view.brightness, night.brightness * 0.7, "outside should be darker than inside")
        XCTAssertGreaterThan(crop(day, Self.window).difference(view), 0.1)
        setNight(false)
        let again = day.difference(try draw())
        XCTAssertLessThan(again, 0.01, "and back again")
    }

    func testTheFloorReflectsTheKitchen() throws {
        try show(Kitchen(level: .new))
        // The sheet that shows the reflection stays hidden until there's one to show.
        let mirror = reflection
        reflection = nil
        let dull = crop(try draw(), Self.floor)
        reflection = mirror
        let empty = crop(try draw(), Self.floor)
        XCTAssertGreaterThan(dull.difference(empty), 0.01)
        // Above the part of the floor under test, so only its reflection shows there.
        let sign = ModelEntity(mesh: .generateBox(size: [6, 4, 0.1]), materials: [UnlitMaterial(color: .red)])
        sign.position = [-8, 6, -2.7]
        sign.components.set(DynamicLightShadowComponent(castsShadow: false))
        kitchen.root.addChild(sign)
        let mirrored = crop(try draw(), Self.floor)
        sign.components.set(Unreflected())
        let hidden = crop(try draw(), Self.floor)
        XCTAssertLessThan(mirrored.average.z, empty.average.z - 0.01)
        XCTAssertLessThan(empty.difference(hidden), 0.005)
    }

    func testGrimeShowsUntilItsWashedOff() throws {
        try show(Kitchen(level: .new))
        let plate = DishKind.plate.makeEntity()
        plate.physicsBody = nil
        plate.position = [6, 8, -4]
        plate.orientation = simd_quatf(from: [0, 1, 0], to: normalize(Kitchen.cameraPosition - plate.position))
        kitchen.root.addChild(plate)
        let middle: Spots = (plate.position + [-0.6, 0.4, 0], plate.position + [0.6, -0.4, 0])
        let dirty = crop(try draw(), middle)
        plate.findEntity(named: "gunk")?.removeFromParent()
        let clean = crop(try draw(), middle)
        XCTAssertGreaterThan(clean.brightness, dirty.brightness + 0.05)
    }

    func testEffectsAreVisible() throws {
        if target.device.name.contains("Paravirtual") {
            throw XCTSkip("Virtual Macs, like GitHub's, don't draw particles.")
        }
        try show(Kitchen(level: .new))
        // White steam hardly shows on white marble by day.
        setNight(true)
        let before = crop(try draw(), Self.counter)
        let effects: [(String, Entity)] = [
            ("steam", Effects.steam(width: 3)), ("suds", Effects.suds(width: 3)), ("spray", Effects.spray()),
            ("waterfall", Effects.waterfall(width: 3)), ("sparks", Effects.sparks()), ("dust", Effects.dust()),
            ("sparkle", Effects.sparkle()),
        ]
        for (name, effect) in effects {
            effect.position = [6, 6, -5]
            effect.components.set(Unreflected())
            kitchen.root.addChild(effect)
            // Bursts are soon over, and the rest take a while to build up.
            let early = before.difference(crop(try draw(frames: 20, 1.0 / 30), Self.counter))
            let late = before.difference(crop(try draw(frames: 20, 1.0 / 30), Self.counter))
            XCTAssertGreaterThan(max(early, late), 0.0001, name)
            effect.removeFromParent()
        }
        XCTAssertLessThan(before.difference(crop(try draw(), Self.counter)), 0.00005, "and gone afterwards")
    }
}
