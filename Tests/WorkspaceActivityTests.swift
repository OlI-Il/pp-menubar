import AppKit

@main
enum WorkspaceActivityTests {
    static func main() {
        let sleep = NSWorkspace.screensDidSleepNotification
        let wake = NSWorkspace.screensDidWakeNotification
        let inactive = NSWorkspace.sessionDidResignActiveNotification
        let active = NSWorkspace.sessionDidBecomeActiveNotification
        let systemWake = NSWorkspace.didWakeNotification

        for (first, second) in [(sleep, inactive), (inactive, sleep)] {
            for (early, last) in [(wake, active), (active, wake)] {
                var activity = WorkspaceActivity()
                precondition(activity.handle(first, now: 0) == .pause)
                precondition(activity.handle(second, now: 1) == .none)
                precondition(activity.handle(systemWake, now: 2) == .none)
                precondition(activity.handle(early, now: 3) == .none)
                precondition(activity.handle(early, now: 4) == .none)
                precondition(activity.isPaused)
                precondition(activity.handle(last, now: 5) == .resume(stretch: true))
                precondition(!activity.isPaused)
                precondition(activity.handle(last, now: 10) == .none)
            }
        }

        var activity = WorkspaceActivity()
        precondition(activity.handle(systemWake, now: 0) == .resume(stretch: true))
        precondition(activity.handle(systemWake, now: 1) == .none)
        precondition(activity.handle(sleep, now: 1) == .pause)
        precondition(activity.handle(wake, now: 2) == .resume(stretch: false))
        precondition(!activity.isPaused)
        precondition(activity.handle(inactive, now: 3) == .pause)
        precondition(activity.handle(active, now: 4) == .resume(stretch: true))
        print("PASS independent pause reasons, duplicate notifications, wake cooldown and resume decisions")
    }
}
