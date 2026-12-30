import Foundation
import os

@main
enum MenuStorageRefreshTests {
    @MainActor
    static func main() {
        let started = OSAllocatedUnfairLock(initialState: 0)
        let allowReturn = DispatchSemaphore(value: 0)
        let fresh = StorageSnapshot(usedRatio: 0.5, primaryText: "5", secondaryText: " / 10 GB")
        let refresh = MenuStorageRefresh {
            let read = started.withLock { count in
                count += 1
                return count
            }
            precondition(allowReturn.wait(timeout: .now() + 5) == .success)
            return read == 3 ? nil : fresh
        }
        var results: [StorageReading] = []
        func pump(until ready: () -> Bool) {
            let deadline = Date().addingTimeInterval(5)
            while !ready(), Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            precondition(ready(), "timed out waiting for the storage reader")
        }

        refresh.close()
        for _ in 0..<5 { refresh.tick() }
        precondition(refresh.reading == .loading)
        refresh.open { results.append($0) }
        pump { started.withLock { $0 } == 1 }

        refresh.close()
        refresh.open { results.append($0) }
        for _ in 0..<5 { refresh.tick() }

        allowReturn.signal()
        pump { started.withLock { $0 } == 2 }
        precondition(results.isEmpty, "previous session's result reached the reopened menu")

        allowReturn.signal()
        pump { results == [.available(fresh)] }
        for _ in 0..<4 { refresh.tick() }
        precondition(started.withLock { $0 } == 2)
        refresh.tick()
        pump { started.withLock { $0 } == 3 }
        allowReturn.signal()
        pump { results == [.available(fresh), .unavailable] }
        precondition(refresh.reading == .unavailable)

        for _ in 0..<5 { refresh.tick() }
        pump { started.withLock { $0 } == 4 }
        allowReturn.signal()
        pump { results.last == .available(fresh) }
        precondition(results == [.available(fresh), .unavailable, .available(fresh)])
        refresh.close()
        for _ in 0..<10 { refresh.tick() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        precondition(started.withLock { $0 } == 4)
        print("PASS storage refresh cadence, single request, closed menu, stale result, and failure recovery")
    }
}
