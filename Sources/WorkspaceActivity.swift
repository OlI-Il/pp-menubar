import AppKit

struct WorkspaceActivity {
    enum Action: Equatable {
        case none
        case pause
        case resume(stretch: Bool)
    }

    private enum PauseReason { case display, session }
    private var reasons: Set<PauseReason> = []
    private var lastStretch: TimeInterval = -.infinity

    var isPaused: Bool { !reasons.isEmpty }

    mutating func handle(_ event: Notification.Name, now: TimeInterval) -> Action {
        let wasPaused = isPaused
        switch event {
        case NSWorkspace.screensDidSleepNotification: reasons.insert(.display)
        case NSWorkspace.screensDidWakeNotification: reasons.remove(.display)
        case NSWorkspace.sessionDidResignActiveNotification: reasons.insert(.session)
        case NSWorkspace.sessionDidBecomeActiveNotification: reasons.remove(.session)
        case NSWorkspace.didWakeNotification: break
        default: return .none
        }

        if isPaused { return wasPaused ? .none : .pause }
        let stretch = now - lastStretch > 3
        guard wasPaused || (event == NSWorkspace.didWakeNotification && stretch) else { return .none }
        if stretch { lastStretch = now }
        return .resume(stretch: stretch)
    }
}
