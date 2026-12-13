import AppKit
import Foundation

private enum TestFailure: Error {
    case assertion(String)
}

private func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw TestFailure.assertion(message) }
}

private func testIdleTimeoutAfterInteraction() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    for trigger in [
        { (engine: PuppyStateEngine, at: Date) in engine.triggerPet(now: at) },
        { (engine: PuppyStateEngine, at: Date) in engine.triggerStretch(now: at) }
    ] {
        let engine = PuppyStateEngine(now: start)
        let at = start.addingTimeInterval(23)
        trigger(engine, at)
        let frames = (0..<5).map { _ in engine.nextStep(now: at).sprite }
        let following = engine.nextStep(now: at).sprite
        try check(frames.count == 5 && following != "sit_yawn" && engine.autoPhase == .sitting,
                  "interaction immediately entered sleep: \(frames), then \(following)")
        print("PASS idle timeout: frames=\(frames), following=\(following), phase=\(engine.autoPhase)")
    }
}

private func testCPUChangeDoesNotInterruptInteraction() throws {
    let now = Date(timeIntervalSince1970: 2_000)
    let engine = PuppyStateEngine(now: now)
    engine.triggerPet(now: now)

    var frames: [String] = []
    frames.append(engine.nextStep(now: now).sprite)
    _ = engine.updateCPU(0.8, now: now)
    frames.append(contentsOf: (0..<4).map { _ in engine.nextStep(now: now).sprite })
    try check(frames == ["sit_happy", "sit_wag", "sit_happy", "sit_wag", "sit_idle"],
              "CPU transition interrupted interaction: \(frames)")

    _ = engine.nextStep(now: now) // Exhaust the interaction after its final frame duration.
    _ = engine.updateCPU(0.8, now: now)
    let afterInteraction = engine.nextStep(now: now).sprite
    try check(engine.autoPhase == .running, "CPU phase did not transition after interaction")
    print("PASS CPU interaction queue: frames=\(frames), next=\(afterInteraction), phase=\(engine.autoPhase)")
}

private func testTickRollbackDoesNotReportFullLoad() throws {
    let samples: [[CPUTicks]?] = [
        [CPUTicks(user: 100, system: 50, nice: 0, idle: 200)],
        [CPUTicks(user: 10, system: 5, nice: 0, idle: 20)],
        [CPUTicks(user: 20, system: 10, nice: 0, idle: 40)]
    ]
    var index = 0
    let monitor = CpuMonitor(readTicks: {
        defer { index += 1 }
        return samples[index]
    })

    _ = monitor.sampleUsage()
    let afterRollback = monitor.sampleUsage()
    let afterReset = monitor.sampleUsage()
    try check(afterRollback == nil, "tick rollback returned \(String(describing: afterRollback))")
    try check(afterReset == 0.42857142857142855,
              "post-reset sample was not computed from the new baseline: \(String(describing: afterReset))")
    print("PASS tick rollback: rollback sample=\(String(describing: afterRollback)), next baseline=\(String(describing: afterReset))")
}

private func testSamplingFailureIsNotZeroLoad() throws {
    let samples: [[CPUTicks]?] = [nil]
    let monitor = CpuMonitor(readTicks: { samples[0] })
    let result = monitor.sampleUsage()
    try check(result == nil, "sampling failure returned \(String(describing: result))")
    print("PASS sampling failure: result=\(String(describing: result))")
}

@main
private enum RunTests {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("idle timeout after pet/stretch", testIdleTimeoutAfterInteraction),
            ("CPU change during interaction", testCPUChangeDoesNotInterruptInteraction),
            ("CPU tick rollback", testTickRollbackDoesNotReportFullLoad),
            ("CPU sampling failure", testSamplingFailureIsNotZeroLoad)
        ]
        do {
            for (name, test) in tests {
                try test()
                print("PASS test: \(name)")
            }
            print("All 4 tests passed")
        } catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }
}
