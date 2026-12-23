import AppKit

enum PuppyMode: String, CaseIterable {
    case autoCPU = "auto"
    case walk = "walk"
    case alwaysRun = "run"
    case cozySit = "sit"
    case nap = "nap"

    var label: String {
        switch self {
        case .autoCPU: return "跟随 CPU 智能作息"
        case .walk: return "悠闲慢步"
        case .alwaysRun: return "快乐小跑"
        case .cozySit: return "坐着卖萌"
        case .nap: return "安心打盹"
        }
    }
}

enum PuppyIconSize: String, CaseIterable {
    case standard = "standard"
    case large = "large"
    case max = "max"

    var label: String {
        switch self {
        case .standard: return "标准 (21pt)"
        case .large: return "偏大 (27pt)"
        case .max: return "最大 (32pt)"
        }
    }

    var pointSize: NSSize {
        switch self {
        case .standard: return NSSize(width: 30, height: 21)
        case .large: return NSSize(width: 39, height: 27)
        case .max: return NSSize(width: 46, height: 32)
        }
    }
}

final class PuppyPreferencesStore {
    private enum Keys {
        static let mode = "puppy.mode"
        static let iconSize = "puppy.iconSize"
        static let monochrome = "puppy.monochrome"
        static let showCPU = "puppy.showCPU"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var mode: PuppyMode {
        get { PuppyMode(rawValue: defaults.string(forKey: Keys.mode) ?? "") ?? .autoCPU }
        set { defaults.set(newValue.rawValue, forKey: Keys.mode) }
    }

    var iconSize: PuppyIconSize {
        get { PuppyIconSize(rawValue: defaults.string(forKey: Keys.iconSize) ?? "") ?? .max }
        set { defaults.set(newValue.rawValue, forKey: Keys.iconSize) }
    }

    var isMonochrome: Bool {
        get { defaults.bool(forKey: Keys.monochrome) }
        set { defaults.set(newValue, forKey: Keys.monochrome) }
    }

    var showCPUText: Bool {
        get { defaults.bool(forKey: Keys.showCPU) }
        set { defaults.set(newValue, forKey: Keys.showCPU) }
    }
}
