import AppKit

enum StorageReading: Equatable, Sendable {
    case loading
    case available(StorageSnapshot)
    case unavailable
}

@MainActor
final class MenuStorageRefresh {
    private let read: @Sendable () -> StorageSnapshot?
    private var onUpdate: ((StorageReading) -> Void)?
    private var session = 0
    private var isReading = false
    private var ticks = 0

    private(set) var reading = StorageReading.loading

    init(read: @escaping @Sendable () -> StorageSnapshot? = { StorageMonitor.readRootSnapshot() }) {
        self.read = read
    }

    func open(onUpdate: @escaping (StorageReading) -> Void) {
        session += 1
        ticks = 0
        self.onUpdate = onUpdate
        refresh()
    }

    func close() {
        onUpdate = nil
    }

    func tick() {
        guard onUpdate != nil else { return }
        ticks += 1
        if ticks == 5 {
            ticks = 0
            refresh()
        }
    }

    private func refresh() {
        guard onUpdate != nil, !isReading else { return }
        isReading = true
        let requestSession = session

        DispatchQueue.global(qos: .utility).async { [read, weak self] in
            let result = read().map(StorageReading.available) ?? .unavailable
            RunLoop.main.perform(inModes: [.common, .eventTracking]) { [weak self] in
                MainActor.assumeIsolated {
                    self?.finish(result, session: requestSession)
                }
            }
        }
    }

    private func finish(_ result: StorageReading, session requestSession: Int) {
        isReading = false
        guard let onUpdate else { return }
        guard requestSession == session else {
            refresh()
            return
        }
        reading = result
        onUpdate(result)
    }
}
