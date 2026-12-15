import AppKit

/// Preloads high-resolution @2x sprites and caches sized copies per icon preset.
final class MenuSpriteCache {
    static let shared = MenuSpriteCache()

    private struct CacheKey: Hashable {
        let name: String
        let monochrome: Bool
        let size: PuppyIconSize
    }

    private var baseImages: [String: NSImage] = [:]
    private var sizedImages: [CacheKey: NSImage] = [:]

    private init() {
        let spriteNames = [
            "run_1", "run_2", "run_3", "run_4",
            "walk_1", "walk_2", "walk_3", "walk_4", "walk_5", "walk_6",
            "sit_idle", "sit_half_blink", "sit_blink", "sit_happy", "sit_wag", "sit_half_tilt", "sit_tilt",
            "sit_yawn_1", "sit_yawn", "sit_yawn_3", "sit_turn", "sit_side", "sit_stand", "pounce_crouch",
            "groom_1", "groom_2", "groom_3", "groom_4",
            "sleep_tuck", "sleep_crouch", "nap_1", "nap_2", "nap_3", "nap_4",
            "stretch", "stretch_1", "stretch_2", "stretch_3"
        ]
        for name in spriteNames {
            baseImages[name] = loadBaseImage(resourceName: "\(name)@2x")
            baseImages["mono_\(name)"] = loadBaseImage(resourceName: "mono_\(name)@2x")
        }
    }

    func sprite(_ name: String, monochrome: Bool, size: PuppyIconSize) -> NSImage {
        let key = CacheKey(name: name, monochrome: monochrome, size: size)
        if let cached = sizedImages[key] {
            return cached
        }
        let image = buildSizedImage(name: name, monochrome: monochrome, size: size)
        sizedImages[key] = image
        return image
    }

    private func buildSizedImage(name: String, monochrome: Bool, size: PuppyIconSize) -> NSImage {
        let lookupKey = monochrome ? "mono_\(name)" : name
        guard let source = baseImages[lookupKey],
              let copy = source.copy() as? NSImage else {
            return NSImage(size: size.pointSize)
        }
        copy.size = size.pointSize
        copy.isTemplate = monochrome
        return copy
    }

    private func loadBaseImage(resourceName: String) -> NSImage? {
        let url = Bundle.main.url(forResource: resourceName, withExtension: "png", subdirectory: "Sprites")
            ?? Bundle.main.url(forResource: resourceName, withExtension: "png")
        guard let url else { return nil }
        return NSImage(contentsOf: url)
    }
}
