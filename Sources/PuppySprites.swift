import AppKit

/// Shares image representations across icon sizes and caches each displayed variant.
@MainActor
final class MenuSpriteCache {
    static let shared = MenuSpriteCache()

    private struct CacheKey: Hashable {
        let name: String
        let monochrome: Bool
        let size: PuppyIconSize
    }

    private var baseImages: [String: NSImage] = [:]
    private var sizedImages: [CacheKey: NSImage] = [:]

    private init() {}

    func sprite(_ name: String, monochrome: Bool, size: PuppyIconSize) -> NSImage {
        let key = CacheKey(name: name, monochrome: monochrome, size: size)
        if let cached = sizedImages[key] {
            return cached
        }
        guard let image = buildSizedImage(name: name, monochrome: monochrome, size: size) else {
            return NSImage(size: size.pointSize)
        }
        sizedImages[key] = image
        return image
    }

    private func buildSizedImage(name: String, monochrome: Bool, size: PuppyIconSize) -> NSImage? {
        let lookupKey = monochrome ? "mono_\(name)" : name
        let resource = "\(lookupKey)@2x"
        guard let source = baseImages[lookupKey] ?? loadBaseImage(resourceName: resource),
              let copy = source.copy() as? NSImage else {
            return nil
        }
        baseImages[lookupKey] = source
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
