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

    init(actions: PuppyMenuActions) {
        self.actions = actions
    }

    func populate(_ menu: NSMenu, statusText: String, prefs: PuppyPreferencesStore) {
        menu.removeAllItems()
        addHeaderAndInteractions(to: menu, statusText: statusText)
        menu.addItem(.separator())
        addModeItems(to: menu, activeMode: prefs.mode)
        menu.addItem(.separator())
        addAppearanceItems(to: menu, prefs: prefs)
        menu.addItem(.separator())
        addSystemItems(to: menu)
    }

    private func addHeaderAndInteractions(to menu: NSMenu, statusText: String) {
        let header = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        menu.addItem(makeItem("摸摸 Puppy (^ ^)", action: #selector(onPet)))
        menu.addItem(makeItem("伸个大懒腰", action: #selector(onStretch)))
    }

    private func addModeItems(to menu: NSMenu, activeMode: PuppyMode) {
        for mode in PuppyMode.allCases {
            let item = makeItem(mode.label, action: #selector(onSelectMode(_:)))
            item.representedObject = mode.rawValue
            item.state = (mode == activeMode) ? .on : .off
            menu.addItem(item)
        }
    }

    private func addAppearanceItems(to menu: NSMenu, prefs: PuppyPreferencesStore) {
        let sizeParent = NSMenuItem(title: "图标大小（\(prefs.iconSize.label)）", action: nil, keyEquivalent: "")
        let sizeSubmenu = NSMenu()
        for size in PuppyIconSize.allCases {
            let item = makeItem(size.label, action: #selector(onSelectSize(_:)))
            item.representedObject = size.rawValue
            item.state = (size == prefs.iconSize) ? .on : .off
            sizeSubmenu.addItem(item)
        }
        sizeParent.submenu = sizeSubmenu
        menu.addItem(sizeParent)

        let cpuItem = makeItem("在图标旁显示 CPU %", action: #selector(onToggleCPU))
        cpuItem.state = prefs.showCPUText ? .on : .off
        menu.addItem(cpuItem)

        let monoItem = makeItem("黑白极简剪影风格", action: #selector(onToggleMonochrome))
        monoItem.state = prefs.isMonochrome ? .on : .off
        menu.addItem(monoItem)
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
