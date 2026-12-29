import AppKit
import CoreImage
import RealityKit

/// A scanned material tiled in world units, so a wide box doesn't stretch it.
enum Surface: String {
    case floor, marble, backsplash, steel, oak, knit

    /// Texture repeats per unit of length.
    var density: Float {
        switch self {
        case .floor: 0.1
        case .marble: 0.12
        case .backsplash: 0.13
        case .steel: 0.3
        case .oak: 0.22
        case .knit: 0.8
        }
    }
}

@MainActor
enum Assets {
    private static var textures: [String: TextureResource] = [:]
    private static var kitchenLights: [Bool: EnvironmentResource] = [:]

    static func url(_ name: String, _ type: String) -> URL? {
        // The app carries its own copy, and there `Bundle.module` would crash. `swift run` and tests use the package's.
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Bundle.main.url(forResource: name, withExtension: type)
        }
        return Bundle.module.url(forResource: name, withExtension: type, subdirectory: "Resources")
    }

    static func texture(_ surface: Surface, _ map: String, _ semantic: TextureResource.Semantic) -> MaterialParameters.Texture? {
        let name = "\(surface.rawValue)-\(map)"
        if textures[name] == nil, let image = url(name, "jpg").flatMap(loadImage) {
            textures[name] = try? TextureResource(image: image, options: .init(semantic: semantic))
        }
        return textures[name].map { texture in
            let sampler = MTLSamplerDescriptor()
            sampler.sAddressMode = .repeat
            sampler.tAddressMode = .repeat
            sampler.minFilter = .linear
            sampler.magFilter = .linear
            sampler.mipFilter = .linear
            sampler.maxAnisotropy = 8
            return .init(texture, sampler: .init(sampler))
        }
    }

    /// A photographed room used as the light source, so shiny things have something to reflect.
    static func loadKitchenLights() async {
        guard kitchenLights.isEmpty, let image = url("kitchen-light", "hdr").flatMap(loadImage) else {
            return
        }
        kitchenLights[false] = try? await EnvironmentResource(equirectangular: image)
        // The same room, dim and blue.
        let dim = CIImage(cgImage: image).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.16, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0.21, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0.36, w: 0),
        ])
        if let night = CIContext().createCGImage(dim, from: dim.extent, format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)) {
            kitchenLights[true] = try? await EnvironmentResource(equirectangular: night)
        }
    }

    static func kitchenLight(isNight: Bool) -> EnvironmentResource? { kitchenLights[isNight] }

    static func picture(_ name: String) -> TextureResource? {
        if textures[name] == nil, let image = url(name, "jpg").flatMap(loadImage) {
            textures[name] = try? TextureResource(image: image, options: .init(semantic: .color))
        }
        return textures[name]
    }

    private static func loadImage(_ url: URL) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldAllowFloat: true] as CFDictionary)
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, [kCGImageSourceShouldAllowFloat: true] as CFDictionary) }
    }
}

@MainActor
func material(_ surface: Surface, tint: NSColor = .white, metallic: Float = 0, roughness: Float = 1) -> PhysicallyBasedMaterial {
    var m = PhysicallyBasedMaterial()
    m.baseColor = .init(tint: tint, texture: Assets.texture(surface, "color", .color))
    m.normal = .init(texture: Assets.texture(surface, "normal", .normal))
    m.roughness = .init(scale: roughness, texture: Assets.texture(surface, "rough", .raw))
    m.metallic = .init(floatLiteral: metallic)
    m.faceCulling = .none
    return m
}
