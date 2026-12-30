import AppKit

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate, PuppyMenuActions {
    private let statusItem: NSStatusItem
    private let cpuMonitor = CpuMonitor()
    private let prefs = PuppyPreferencesStore()
    private let engine: PuppyStateEngine
    private lazy var menuBuilder = PuppyMenuBuilder(actions: self)

    private enum Timing {
        static let storageRefreshIntervalTicks = 5
    }

    private var cpuTimer: Timer?
    private var animTimer: Timer?
    private var lastCPUPercent: Int?
    private var isMenuOpen = false
    private var activity = WorkspaceActivity()
    private var storageRefreshTick = 0

    override init() {
        self.engine = PuppyStateEngine(mode: prefs.mode)
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        configureStatusButton()
        configureWakeObserver()
        _ = cpuMonitor.sampleUsage()
        startCpuTimer()
        advanceAndSchedule()
        updateCpuTitle()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let storage = StorageMonitor.readRootSnapshot()
        menuBuilder.populate(menu, cpuUsage: engine.smoothedCPU, storage: storage, prefs: prefs)
    }

    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        storageRefreshTick = 0
        syncCpuTimerIfNeeded()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
        storageRefreshTick = 0
        syncCpuTimerIfNeeded()
    }

    // MARK: - PuppyMenuActions

    func handlePetPuppy() {
        engine.triggerPet()
        advanceAndSchedule()
        syncCpuTimerIfNeeded()
    }

    func handleStretchPuppy() {
        engine.triggerStretch()
        advanceAndSchedule()
        syncCpuTimerIfNeeded()
    }

    func handleSelectMode(_ mode: PuppyMode) {
        prefs.mode = mode
        engine.setMode(mode)
        advanceAndSchedule()
        syncCpuTimerIfNeeded()
    }

    func handleSelectIconSize(_ size: PuppyIconSize) {
        prefs.iconSize = size
        updateIcon()
    }

    func handleToggleShowCPU() {
        prefs.showCPUText.toggle()
        updateCpuTitle()
        syncCpuTimerIfNeeded()
    }

    func handleToggleMonochrome() {
        prefs.isMonochrome.toggle()
        updateIcon()
    }

    func handleToggleLaunchAtLogin() {
        do {
            try LaunchAtLogin.toggle()
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更改开机自动启动设置"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "好")
            NSApp.activate()
            alert.runModal()
        }
    }

    func handleQuitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Private Coordination

    private func configureStatusButton() {
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.imageScaling = .scaleNone
            button.toolTip = "Puppy"
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    private func configureWakeObserver() {
        let center = NSWorkspace.shared.notificationCenter
        for event in [
            NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification,
            NSWorkspace.didWakeNotification
        ] {
            center.addObserver(self, selector: #selector(workspaceChanged(_:)), name: event, object: nil)
        }
    }

    @objc private func workspaceChanged(_ notification: Notification) {
        switch activity.handle(notification.name, now: Date.timeIntervalSinceReferenceDate) {
        case .none:
            return
        case .pause:
            stopCpuTimer()
            stopAnimTimer()
        case .resume(let stretch):
            if stretch { engine.triggerStretch() }
            advanceAndSchedule()
            syncCpuTimerIfNeeded()
        }
    }

    private var cpuSampleInterval: TimeInterval {
        (engine.isSleeping && !prefs.showCPUText && !isMenuOpen) ? 3.0 : 1.0
    }

    private func stopCpuTimer() {
        cpuTimer?.invalidate()
        cpuTimer = nil
    }

    private func stopAnimTimer() {
        animTimer?.invalidate()
        animTimer = nil
    }

    private func startCpuTimer() {
        stopCpuTimer()
        guard !activity.isPaused else { return }
        let interval = cpuSampleInterval
        // Both timers run on the main loop. A queued task could outlive a replaced timer.
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleCpuTick() }
        }
        timer.tolerance = interval > 1.0 ? 0.5 : 0.2
        cpuTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func syncCpuTimerIfNeeded() {
        if cpuTimer?.timeInterval != cpuSampleInterval {
            startCpuTimer()
        }
    }

    private func sampleCpuTick() {
        defer { syncCpuTimerIfNeeded() }
        guard let cpuUsage = cpuMonitor.sampleUsage() else { return }
        if engine.updateCPU(cpuUsage) {
            advanceAndSchedule()
        }
        updateCpuTitle()
        refreshOpenMenuMetricsIfNeeded()
    }

    private func refreshOpenMenuMetricsIfNeeded() {
        guard isMenuOpen else { return }
        storageRefreshTick += 1
        let storage: StorageSnapshot?
        if storageRefreshTick >= Timing.storageRefreshIntervalTicks {
            storageRefreshTick = 0
            storage = StorageMonitor.readRootSnapshot()
        } else {
            storage = nil
        }
        menuBuilder.updateMetrics(cpuUsage: engine.smoothedCPU, storage: storage, animated: true)
    }

    private func advanceAndSchedule() {
        stopAnimTimer()
        guard !activity.isPaused else { return }
        let step = engine.nextStep()
        updateIcon()

        let timer = Timer(timeInterval: step.duration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.advanceAndSchedule() }
        }
        // Tighter tolerance keeps fast strides and transitions crisp; idle/nap stay wide to coalesce wakeups.
        timer.tolerance = step.duration <= 0.14 ? step.duration * 0.08 : step.duration * 0.3
        animTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let image = MenuSpriteCache.shared.sprite(
            engine.currentSpriteName,
            monochrome: prefs.isMonochrome,
            size: prefs.iconSize
        )
        guard button.image !== image else { return }
        let resized = button.image?.size != image.size
        button.image = image
        if resized { button.invalidateIntrinsicContentSize() }
    }

    private func updateCpuTitle() {
        guard let button = statusItem.button else { return }
        let percent = prefs.showCPUText ? Int((engine.smoothedCPU * 100).rounded()) : nil
        guard percent != lastCPUPercent else { return }
        lastCPUPercent = percent

        if let percent {
            // Figure space keeps single digits aligned with double digits.
            let text = percent < 10 ? " \u{2007}\(percent)%" : " \(percent)%"
            button.attributedTitle = NSAttributedString(string: text, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            ])
        } else {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
        }
        button.invalidateIntrinsicContentSize()
    }
}
