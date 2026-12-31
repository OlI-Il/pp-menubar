import Darwin
import Foundation

extension Double {
    var unitClamped: Double {
        min(1.0, max(0.0, self))
    }
}

struct CPUTicks: Equatable {
    let user: Int32
    let system: Int32
    let nice: Int32
    let idle: Int32
}

/// Lightweight Mach host CPU usage reader (user + system ticks across all cores).
final class CpuMonitor {
    typealias TickReader = () -> [CPUTicks]?

    private let readTicks: TickReader
    private var previousTicks: [CPUTicks]?

    convenience init() {
        self.init(readTicks: Self.readHostTicks)
    }

    init(readTicks: @escaping TickReader) {
        self.readTicks = readTicks
    }

    /// Returns normalized CPU load in [0.0, 1.0]. A failed sample returns nil.
    /// The first successful sample primes the baseline and returns 0.0.
    func sampleUsage() -> Double? {
        guard let currentTicks = readTicks() else { return nil }

        guard let previousTicks, previousTicks.count == currentTicks.count else {
            self.previousTicks = currentTicks
            return 0.0
        }

        var totalInUse: UInt64 = 0
        var totalTicks: UInt64 = 0

        for (current, previous) in zip(currentTicks, previousTicks) {
            guard current.user >= previous.user,
                  current.system >= previous.system,
                  current.nice >= previous.nice,
                  current.idle >= previous.idle else {
                self.previousTicks = currentTicks
                return nil
            }

            let user = UInt64(current.user - previous.user)
            let system = UInt64(current.system - previous.system)
            let nice = UInt64(current.nice - previous.nice)
            let idle = UInt64(current.idle - previous.idle)
            let inUse = user &+ system &+ nice
            totalInUse &+= inUse
            totalTicks &+= inUse &+ idle
        }

        self.previousTicks = currentTicks
        guard totalTicks > 0 else { return 0.0 }
        return (Double(totalInUse) / Double(totalTicks)).unitClamped
    }

    private static func readHostTicks() -> [CPUTicks]? {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var cpuCount: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(
            host, PROCESSOR_CPU_LOAD_INFO,
            &cpuCount, &cpuInfo, &infoCount
        )
        guard result == KERN_SUCCESS, let info = cpuInfo else { return nil }
        defer {
            let size = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }
        guard cpuCount > 0, Int(infoCount) == Int(cpuCount) * Int(CPU_STATE_MAX) else { return nil }

        return (0..<Int(cpuCount)).map { index in
            let base = index * Int(CPU_STATE_MAX)
            return CPUTicks(
                user: info[base + Int(CPU_STATE_USER)],
                system: info[base + Int(CPU_STATE_SYSTEM)],
                nice: info[base + Int(CPU_STATE_NICE)],
                idle: info[base + Int(CPU_STATE_IDLE)]
            )
        }
    }
}
