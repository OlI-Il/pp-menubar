import AppKit

@MainActor
protocol PuppyMenuActions: AnyObject {
    func handlePetPuppy()
    func handleStretchPuppy()
    func handleSelectMode(_ mode: PuppyMode)
    func handleSelectIconSize(_ size: PuppyIconSize)
    func handleToggleShowCPU()
    func handleToggleMonochrome()
    func handleToggleLaunchAtLogin()
    func handleQuitApp()
}

/// Builds the status bar NSMenu from current engine state and preferences.
@MainActor
final class PuppyMenuBuilder: NSObject {
    private weak var actions: PuppyMenuActions?
    private let metricsView = MenuMetricsView()
    private let metricsItem = NSMenuItem()

    init(actions: PuppyMenuActions) {
        self.actions = actions
        super.init()
        metricsItem.view = metricsView
    }

    func populate(_ menu: NSMenu, cpuUsage: Double, storage: StorageSnapshot?, prefs: PuppyPreferencesStore) {
        menu.removeAllItems()
        menu.addItem(metricsItem)
        metricsView.layoutSubtreeIfNeeded()
        metricsView.update(cpuUsage: cpuUsage, storage: storage, animated: false)

        menu.addItem(.separator())
        addModeAndActionsItems(to: menu, activeMode: prefs.mode)
        menu.addItem(.separator())
        addIconOptionsSubmenu(to: menu, prefs: prefs)
        menu.addItem(.separator())
        addSystemItems(to: menu)
    }

    func updateMetrics(cpuUsage: Double, storage: StorageSnapshot?, animated: Bool) {
        metricsView.update(cpuUsage: cpuUsage, storage: storage, animated: animated)
    }

    static func readStorageSnapshot() -> StorageSnapshot? {
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
        ]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity.map(Int64.init), total > 0,
              let available = values.volumeAvailableCapacityForImportantUsage
                ?? values.volumeAvailableCapacity.map(Int64.init) else {
            return nil
        }
        let used = max(0, total - available)
        let ratio = min(1.0, max(0.0, Double(used) / Double(total)))
        let usedParts = formatBytesParts(used)
        let totalParts = formatBytesParts(total)
        let primaryText = (usedParts.unit == totalParts.unit)
            ? usedParts.number
            : "\(usedParts.number) \(usedParts.unit)"
        let secondaryText = " / \(totalParts.number) \(totalParts.unit)"
        return StorageSnapshot(
            usedRatio: ratio,
            primaryText: primaryText,
            secondaryText: secondaryText
        )
    }

    private static func formatBytesParts(_ bytes: Int64) -> (number: String, unit: String) {
        let gb = Double(bytes) / 1_000_000_000.0
        if gb >= 1000 {
            return (String(format: "%.1f", gb / 1000.0), "TB")
        } else if gb >= 10 {
            return (String(format: "%.0f", gb), "GB")
        } else if gb >= 1 {
            return (String(format: "%.1f", gb), "GB")
        } else {
            let mb = max(0, Double(bytes) / 1_000_000.0)
            return (String(format: "%.0f", mb), "MB")
        }
    }

    private func addModeAndActionsItems(to menu: NSMenu, activeMode: PuppyMode) {
        let autoItem = makeItem(PuppyMode.autoCPU.label, action: #selector(onSelectMode(_:)))
        autoItem.representedObject = PuppyMode.autoCPU.rawValue
        autoItem.state = (activeMode == .autoCPU) ? .on : .off
        menu.addItem(autoItem)

        let actionsTitle = activeMode == .autoCPU ? "动作" : "动作（\(activeMode.label)）"
        let actionsParent = NSMenuItem(title: actionsTitle, action: nil, keyEquivalent: "")
        let actionsSubmenu = NSMenu()
        actionsSubmenu.addItem(makeItem("摸摸 Puppy (^ ^)", action: #selector(onPet)))
        actionsSubmenu.addItem(makeItem("伸个大懒腰", action: #selector(onStretch)))
        actionsSubmenu.addItem(.separator())

        for mode in PuppyMode.allCases where mode != .autoCPU {
            let item = makeItem(mode.label, action: #selector(onSelectMode(_:)))
            item.representedObject = mode.rawValue
            item.state = (mode == activeMode) ? .on : .off
            actionsSubmenu.addItem(item)
        }

        actionsParent.submenu = actionsSubmenu
        menu.addItem(actionsParent)
    }

    private func addIconOptionsSubmenu(to menu: NSMenu, prefs: PuppyPreferencesStore) {
        let iconOptionsParent = NSMenuItem(title: "图标选项", action: nil, keyEquivalent: "")
        let iconSubmenu = NSMenu()

        let sizeParent = NSMenuItem(title: "图标大小（\(prefs.iconSize.label)）", action: nil, keyEquivalent: "")
        let sizeSubmenu = NSMenu()
        for size in PuppyIconSize.allCases {
            let item = makeItem(size.label, action: #selector(onSelectSize(_:)))
            item.representedObject = size.rawValue
            item.state = (size == prefs.iconSize) ? .on : .off
            sizeSubmenu.addItem(item)
        }
        sizeParent.submenu = sizeSubmenu
        iconSubmenu.addItem(sizeParent)

        let cpuItem = makeItem("在图标旁显示 CPU %", action: #selector(onToggleCPU))
        cpuItem.state = prefs.showCPUText ? .on : .off
        iconSubmenu.addItem(cpuItem)

        let monoItem = makeItem("黑白极简剪影风格", action: #selector(onToggleMonochrome))
        monoItem.state = prefs.isMonochrome ? .on : .off
        iconSubmenu.addItem(monoItem)

        iconOptionsParent.submenu = iconSubmenu
        menu.addItem(iconOptionsParent)
    }

    private func addSystemItems(to menu: NSMenu) {
        let loginItem = makeItem("开机自动启动", action: #selector(onToggleLaunchAtLogin))
        loginItem.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("退出 Puppy", action: #selector(onQuit), keyEquivalent: "q"))
    }

    private func makeItem(_ title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    @objc private func onPet() { actions?.handlePetPuppy() }
    @objc private func onStretch() { actions?.handleStretchPuppy() }
    @objc private func onToggleCPU() { actions?.handleToggleShowCPU() }
    @objc private func onToggleMonochrome() { actions?.handleToggleMonochrome() }
    @objc private func onToggleLaunchAtLogin() { actions?.handleToggleLaunchAtLogin() }
    @objc private func onQuit() { actions?.handleQuitApp() }

    @objc private func onSelectMode(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let mode = PuppyMode(rawValue: rawValue) else { return }
        actions?.handleSelectMode(mode)
    }

    @objc private func onSelectSize(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let size = PuppyIconSize(rawValue: rawValue) else { return }
        actions?.handleSelectIconSize(size)
    }
}
