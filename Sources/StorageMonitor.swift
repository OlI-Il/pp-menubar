import Foundation

struct StorageSnapshot: Equatable, Sendable {
    let usedRatio: Double
    let primaryText: String
    let secondaryText: String
}

enum StorageMonitor {
    static func readRootSnapshot() -> StorageSnapshot? {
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
        let ratio = (Double(used) / Double(total)).unitClamped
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
}
