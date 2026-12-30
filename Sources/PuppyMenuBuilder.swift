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

    func populate(_ menu: NSMenu, cpuUsage: Double, storage: StorageReading, prefs: PuppyPreferencesStore) {
        menu.removeAllItems()
        menu.addItem(metricsItem)
        metricsView.layoutSubtreeIfNeeded()
        metricsView.updateCPU(cpuUsage, animated: false)
        metricsView.updateStorage(storage, animated: false)

        menu.addItem(.separator())
        addModeAndActionsItems(to: menu, activeMode: prefs.mode)
        menu.addItem(.separator())
        addIconOptionsSubmenu(to: menu, prefs: prefs)
        menu.addItem(.separator())
        addSystemItems(to: menu)
    }

    func updateCPU(_ cpuUsage: Double, animated: Bool) {
        metricsView.updateCPU(cpuUsage, animated: animated)
    }

    func updateStorage(_ reading: StorageReading, animated: Bool) {
        metricsView.updateStorage(reading, animated: animated)
    }

    private func addModeAndActionsItems(to menu: NSMenu, activeMode: PuppyMode) {
        menu.addItem(makeSelectionItem(
            title: PuppyMode.autoCPU.label,
            rawValue: PuppyMode.autoCPU.rawValue,
            isSelected: activeMode == .autoCPU,
            action: #selector(onSelectMode(_:))
        ))

        let actionsTitle = activeMode == .autoCPU ? "动作" : "动作（\(activeMode.label)）"
        let actionsParent = NSMenuItem(title: actionsTitle, action: nil, keyEquivalent: "")
        let actionsSubmenu = NSMenu()
        actionsSubmenu.addItem(makeItem("摸摸 Puppy (^ ^)", action: #selector(onPet)))
        actionsSubmenu.addItem(makeItem("伸个大懒腰", action: #selector(onStretch)))
        actionsSubmenu.addItem(.separator())

        for mode in PuppyMode.allCases where mode != .autoCPU {
            actionsSubmenu.addItem(makeSelectionItem(
                title: mode.label,
                rawValue: mode.rawValue,
                isSelected: mode == activeMode,
                action: #selector(onSelectMode(_:))
            ))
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
            sizeSubmenu.addItem(makeSelectionItem(
                title: size.label,
                rawValue: size.rawValue,
                isSelected: size == prefs.iconSize,
                action: #selector(onSelectSize(_:))
            ))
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
        let status = LaunchAtLogin.status
        let title = status == .requiresApproval ? "开机自动启动（需在系统设置中批准）" : "开机自动启动"
        let loginItem = makeItem(title, action: #selector(onToggleLaunchAtLogin))
        switch status {
        case .enabled: loginItem.state = .on
        case .requiresApproval: loginItem.state = .mixed
        default: loginItem.state = .off
        }
        menu.addItem(loginItem)

        menu.addItem(.separator())
        menu.addItem(makeItem("退出 Puppy", action: #selector(onQuit), keyEquivalent: "q"))
    }

    private func makeSelectionItem(
        title: String,
        rawValue: String,
        isSelected: Bool,
        action: Selector
    ) -> NSMenuItem {
        let item = makeItem(title, action: action)
        item.representedObject = rawValue
        item.state = isSelected ? .on : .off
        return item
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
