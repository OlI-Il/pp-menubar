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
        static let wakeStretchCooldownSeconds: TimeInterval = 3.0
    }

    private var cpuTimer: Timer?
    private var animTimer: Timer?
    private var lastWakeStretchAt: Date = .distantPast
    private var lastCpuTitle: String?
    private var isMenuOpen = false
    private var isScreenAsleep = false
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
        renderCurrentFrame()
        // Icon dimensions only change here; avoid per-frame layout invalidation during animation.
        statusItem.button?.invalidateIntrinsicContentSize()
    }

    func handleToggleShowCPU() {
        prefs.showCPUText.toggle()
        renderCurrentFrame()
        syncCpuTimerIfNeeded()
    }

    func handleToggleMonochrome() {
        prefs.isMonochrome.toggle()
        renderCurrentFrame()
    }

    func handleToggleLaunchAtLogin() {
        LaunchAtLogin.toggle()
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
        center.addObserver(self, selector: #selector(onWorkspaceWake), name: NSWorkspace.didWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(onWorkspaceWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(onWorkspaceWake), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(onScreensDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        // Pause animation and CPU polling while locked even if displays stay awake.
        center.addObserver(self, selector: #selector(onScreensDidSleep), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
    }

    @objc private func onScreensDidSleep() {
        isScreenAsleep = true
        stopCpuTimer()
        stopAnimTimer()
    }

    @objc private func onWorkspaceWake() {
        // Clear sleep flag and restore timers before cooldown guard so wake always resumes animation.
        isScreenAsleep = false
        if cpuTimer == nil { startCpuTimer() }
        if animTimer == nil { advanceAndSchedule() }

        let now = Date()
        guard now.timeIntervalSince(lastWakeStretchAt) > Timing.wakeStretchCooldownSeconds else { return }
        lastWakeStretchAt = now
        engine.triggerStretch(now: now)
        advanceAndSchedule()
        syncCpuTimerIfNeeded()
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
        guard !isScreenAsleep else { return }
        let interval = cpuSampleInterval
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sampleCpuTick()
            }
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
        } else if prefs.showCPUText {
            renderCurrentFrame()
        }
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
        guard !isScreenAsleep else { return }
        let step = engine.nextStep()
        renderCurrentFrame()

        let timer = Timer(timeInterval: step.duration, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.advanceAndSchedule()
            }
        }
        // Tighter tolerance keeps fast strides and transitions crisp; idle/nap stay wide to coalesce wakeups.
        timer.tolerance = step.duration <= 0.14 ? step.duration * 0.08 : step.duration * 0.3
        animTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func renderCurrentFrame() {
        guard let button = statusItem.button else { return }
        button.image = MenuSpriteCache.shared.sprite(
            engine.currentSpriteName,
            monochrome: prefs.isMonochrome,
            size: prefs.iconSize
        )
        applyCpuTitle(to: button)
    }

    private func applyCpuTitle(to button: NSStatusBarButton) {
        if prefs.showCPUText {
            let cpuPercent = Int((engine.smoothedCPU * 100).rounded())
            // Pad single digits with figure space (U+2007) so 0%–99% keeps identical width and never shifts Puppy.
            let text = cpuPercent < 10 ? " \u{2007}\(cpuPercent)%" : " \(cpuPercent)%"
            if text != lastCpuTitle {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                ]
                button.attributedTitle = NSAttributedString(string: text, attributes: attrs)
                lastCpuTitle = text
                // Only re-layout the status item when the rendered CPU text actually changes.
                button.invalidateIntrinsicContentSize()
            }
        } else if lastCpuTitle != nil {
            button.attributedTitle = NSAttributedString(string: "")
            button.title = ""
            lastCpuTitle = nil
            button.invalidateIntrinsicContentSize()
        }
    }
}
