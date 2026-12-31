import AppKit
import Darwin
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

private func testHostSamplesReleaseSendRights() throws {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    func sendReferences() throws -> mach_port_urefs_t {
        var count: mach_port_urefs_t = 0
        let result = mach_port_get_refs(mach_task_self_, host, mach_port_right_t(MACH_PORT_RIGHT_SEND), &count)
        try check(result == KERN_SUCCESS, "could not read host send references: \(result)")
        return count
    }

    let monitor = CpuMonitor()
    let baseline = try sendReferences()
    for batch in 1...5 {
        for _ in 0..<1_000 {
            try check(monitor.sampleUsage() != nil, "host CPU sample failed")
        }
        let current = try sendReferences()
        try check(current == baseline, "host send references after batch \(batch): \(baseline) -> \(current)")
    }
}

private func testSmoothTransitions() throws {
    let t0 = Date(timeIntervalSince1970: 3_000)

    // 1. Frontal stretch inserts sit_turn -> sit_side before stretch
    let stretchEngine = PuppyStateEngine(now: t0)
    stretchEngine.triggerStretch(now: t0)
    let stretchFrames = (0..<9).map { _ in stretchEngine.nextStep(now: t0).sprite }
    try check(stretchFrames == ["sit_turn", "sit_side", "stretch_1", "stretch_2", "stretch_3", "sit_side", "sit_turn", "sit_happy", "sit_idle"],
              "frontal stretch sequence unexpected: \(stretchFrames)")

    // 2. sit -> run includes sit_side -> sit_stand -> pounce_crouch, then run -> sit decelerates through walk -> sit_stand
    let cpuEngine = PuppyStateEngine(now: t0)
    _ = cpuEngine.updateCPU(0.9, now: t0) // smoothedCPU = 0.495 >= 0.36 -> running
    let sitToRun = (0..<8).map { _ in cpuEngine.nextStep(now: t0).sprite }
    try check(sitToRun == ["sit_turn", "sit_side", "sit_stand", "pounce_crouch", "run_1", "run_4", "run_2", "run_3"],
              "sit->run sequence unexpected: \(sitToRun)")
    _ = cpuEngine.updateCPU(0.0, now: t0) // 0.22275 -> walking
    _ = cpuEngine.updateCPU(0.0, now: t0) // 0.1002
    _ = cpuEngine.updateCPU(0.0, now: t0) // 0.0451 < 0.09 -> sitting
    let runToSit = (0..<6).map { _ in cpuEngine.nextStep(now: t0).sprite }
    try check(runToSit.prefix(2).allSatisfy { $0.hasPrefix("walk_") } && Array(runToSit.suffix(4)) == ["sit_stand", "sit_side", "sit_turn", "sit_idle"],
              "run->sit deceleration unexpected: \(runToSit)")

    // 3. walk <-> run preserves stride index across 6-frame walk and 4-frame run
    let strideEngine = PuppyStateEngine(mode: .walk, now: t0)
    let w1 = strideEngine.nextStep(now: t0).sprite
    let w2 = strideEngine.nextStep(now: t0).sprite
    strideEngine.setMode(.alwaysRun, now: t0)
    let pounce = strideEngine.nextStep(now: t0).sprite
    let rNext = strideEngine.nextStep(now: t0).sprite
    strideEngine.setMode(.walk, now: t0)
    let wNext = strideEngine.nextStep(now: t0).sprite
    try check([w1, w2, pounce, rNext, wNext] == ["walk_1", "walk_2", "pounce_crouch", "run_2", "walk_4"],
              "stride continuity unexpected: \([w1, w2, pounce, rNext, wNext])")

    // 4. Wake from sleep plays sleep_crouch first, and interrupted sleep entry avoids stretch
    let sleepEngine = PuppyStateEngine(now: t0)
    let yawn = sleepEngine.nextStep(now: t0.addingTimeInterval(23)).sprite
    try check(yawn == "sit_yawn_1", "expected sleep entry yawn start, got \(yawn)")
    _ = sleepEngine.updateCPU(0.9, now: t0.addingTimeInterval(24))
    let interrupted = (0..<4).map { _ in sleepEngine.nextStep(now: t0.addingTimeInterval(24)).sprite }
    try check(interrupted == ["sit_turn", "sit_side", "sit_stand", "pounce_crouch"],
              "interrupted sleep entry cut unexpectedly: \(interrupted)")

    let napEngine = PuppyStateEngine(mode: .nap, now: t0)
    let napSteps = (0..<4).map { _ in napEngine.nextStep(now: t0) }
    let napCycle = napSteps.map(\.sprite)
    try check(napCycle == ["nap_2", "nap_3", "nap_4", "nap_1"],
              "nap 4-frame cycle unexpected: \(napCycle)")
    try check(Set(napSteps.map(\.duration)).count == 4,
              "nap breath durations should be asymmetric: \(napSteps.map(\.duration))")
    napEngine.setMode(.cozySit, now: t0)
    let wakeFrames = (0..<7).map { _ in napEngine.nextStep(now: t0).sprite }
    try check(wakeFrames == ["sleep_crouch", "stretch_1", "stretch_2", "stretch_3", "sit_side", "sit_turn", "sit_idle"],
              "nap wake sequence unexpected: \(wakeFrames)")

    // 5. Sleep entry transitions through 3-frame yawn -> sit_turn -> sit_side -> sleep_tuck -> sleep_crouch -> nap_1
    let settleEngine = PuppyStateEngine(now: t0)
    let settleFrames = (0..<8).map { _ in settleEngine.nextStep(now: t0.addingTimeInterval(23)).sprite }
    try check(settleFrames == ["sit_yawn_1", "sit_yawn", "sit_yawn_3", "sit_turn", "sit_side", "sleep_tuck", "sleep_crouch", "nap_1"],
              "sleep entry sequence unexpected: \(settleFrames)")

    print("PASS smooth transitions")
}

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
        return state
    }
}

private func advanceToStride(_ engine: PuppyStateEngine, prefix: String, now: Date) throws {
    for _ in 0..<16 {
        if engine.nextStep(now: now).sprite.hasPrefix(prefix) { return }
    }
    throw TestFailure.assertion("did not reach stride with prefix \(prefix) within 16 frames")
}

private func testGroomSequence() throws {
    let t0 = Date(timeIntervalSince1970: 4_000)
    let engine = PuppyStateEngine(mode: .cozySit, now: t0, random: SeededRandom(state: 72))
    var sawGroom = false
    var sawBlink = false
    var sawYawn = false
    var sawTilt = false
    for _ in 0..<600 {
        let step = engine.nextStep(now: t0)
        try check(step.sprite != "sit_turn" && step.sprite != "sit_side" && step.sprite != "sit_stand" && !step.sprite.hasPrefix("walk_"),
                  "cozySit should not turn to side or walk, got \(step.sprite)")
        if !sawGroom && step.sprite == "groom_1" {
            let rest = (0..<8).map { _ in engine.nextStep(now: t0).sprite }
            try check(rest == ["groom_2", "groom_3", "groom_4", "groom_3", "groom_4", "groom_1", "sit_happy", "sit_idle"],
                      "groom 4-frame sequence unexpected: \(rest)")
            sawGroom = true
        } else if !sawBlink && step.sprite == "sit_half_blink" {
            let rest = (0..<3).map { _ in engine.nextStep(now: t0).sprite }
            try check(rest == ["sit_blink", "sit_half_blink", "sit_idle"],
                      "blink sequence unexpected: \(rest)")
            sawBlink = true
        } else if !sawYawn && step.sprite == "sit_yawn_1" {
            let rest = (0..<4).map { _ in engine.nextStep(now: t0).sprite }
            try check(rest == ["sit_yawn", "sit_yawn_3", "sit_happy", "sit_idle"],
                      "yawn sequence unexpected: \(rest)")
            sawYawn = true
        } else if !sawTilt && step.sprite == "sit_half_tilt" {
            let rest = (0..<3).map { _ in engine.nextStep(now: t0).sprite }
            try check(rest == ["sit_tilt", "sit_half_tilt", "sit_idle"],
                      "tilt sequence unexpected: \(rest)")
            sawTilt = true
        }
        if sawGroom && sawBlink && sawYawn && sawTilt { break }
    }
    try check(sawGroom, "groom_1 did not trigger within 600 cozySit steps")
    try check(sawBlink, "sit_half_blink did not trigger within 600 cozySit steps")
    try check(sawYawn, "sit_yawn_1 did not trigger within 600 cozySit steps")
    try check(sawTilt, "sit_half_tilt did not trigger within 600 cozySit steps")
    print("PASS groom, blink, yawn, and tilt sequences")
}

private func testStrideDurationScalesWithCPU() throws {
    let t0 = Date(timeIntervalSince1970: 5_000)

    // Walking: higher smoothedCPU -> shorter duration, always within [0.11, 0.20]
    let walkEngine = PuppyStateEngine(mode: .autoCPU, now: t0)
    _ = walkEngine.updateCPU(0.28, now: t0) // smoothedCPU = 0.154 -> walking
    try check(walkEngine.autoPhase == .walking, "expected walking phase, got \(walkEngine.autoPhase)")
    try advanceToStride(walkEngine, prefix: "walk_", now: t0)
    let slowWalkDuration = walkEngine.nextStep(now: t0).duration

    _ = walkEngine.updateCPU(0.45, now: t0) // smoothedCPU = 0.3168 -> walking
    try check(walkEngine.autoPhase == .walking, "expected walking phase, got \(walkEngine.autoPhase)")
    let fastWalkDuration = walkEngine.nextStep(now: t0).duration

    _ = walkEngine.updateCPU(0.0, now: t0) // smoothedCPU = 0.14256 -> walking
    _ = walkEngine.updateCPU(0.05, now: t0) // smoothedCPU = 0.09165 -> walking (>= 0.09)
    try check(walkEngine.autoPhase == .walking, "expected walking phase, got \(walkEngine.autoPhase)")
    let nearExitWalkDuration = walkEngine.nextStep(now: t0).duration

    try check(slowWalkDuration > fastWalkDuration,
              "expected higher CPU walk duration to be smaller: slow=\(slowWalkDuration), fast=\(fastWalkDuration)")
    try check(nearExitWalkDuration > slowWalkDuration,
              "expected lower CPU walk duration to be larger: nearExit=\(nearExitWalkDuration), slow=\(slowWalkDuration)")
    for d in [slowWalkDuration, fastWalkDuration, nearExitWalkDuration] {
        try check((0.11...0.20).contains(d), "walk duration \(d) out of range 0.11...0.20")
    }

    // Running: higher smoothedCPU -> shorter duration, always within [0.06, 0.10]
    let runEngine = PuppyStateEngine(mode: .autoCPU, now: t0)
    _ = runEngine.updateCPU(0.70, now: t0) // smoothedCPU = 0.385 -> running
    try check(runEngine.autoPhase == .running, "expected running phase, got \(runEngine.autoPhase)")
    try advanceToStride(runEngine, prefix: "run_", now: t0)
    let slowRunDuration = runEngine.nextStep(now: t0).duration

    _ = runEngine.updateCPU(1.0, now: t0) // smoothedCPU = 0.72325 -> running
    let fastRunDuration = runEngine.nextStep(now: t0).duration

    _ = runEngine.updateCPU(2.0, now: t0) // smoothedCPU > 1.0 -> clamped to 0.06
    let clampedRunDuration = runEngine.nextStep(now: t0).duration

    try check(slowRunDuration > fastRunDuration && fastRunDuration > clampedRunDuration,
              "expected higher CPU run duration to be smaller: slow=\(slowRunDuration), fast=\(fastRunDuration), clamped=\(clampedRunDuration)")
    for d in [slowRunDuration, fastRunDuration, clampedRunDuration] {
        try check((0.06...0.10).contains(d), "run duration \(d) out of range 0.06...0.10")
    }

    // Manual modes stay constant regardless of CPU updates
    let manualWalk = PuppyStateEngine(mode: .walk, now: t0)
    let manualWalkBefore = manualWalk.nextStep(now: t0).duration
    _ = manualWalk.updateCPU(0.95, now: t0)
    let manualWalkAfter = manualWalk.nextStep(now: t0).duration
    try check(abs(manualWalkBefore - manualWalkAfter) < 1e-9 && (0.11...0.20).contains(manualWalkBefore),
              "manual walk duration changed or out of range: \(manualWalkBefore) vs \(manualWalkAfter)")

    let manualRun = PuppyStateEngine(mode: .alwaysRun, now: t0)
    let manualRunBefore = manualRun.nextStep(now: t0).duration
    _ = manualRun.updateCPU(0.05, now: t0)
    let manualRunAfter = manualRun.nextStep(now: t0).duration
    try check(abs(manualRunBefore - manualRunAfter) < 1e-9 && (0.06...0.10).contains(manualRunBefore),
              "manual run duration changed or out of range: \(manualRunBefore) vs \(manualRunAfter)")

    print("PASS stride duration scaling")
}

private func testManualModePreservesCPUHistory() throws {
    let start = Date(timeIntervalSince1970: 5_500)
    let engine = PuppyStateEngine(mode: .cozySit, now: start)
    for second in 1...3 {
        let changed = engine.updateCPU(0.45, now: start.addingTimeInterval(Double(second)))
        try check(!changed, "manual sit should ignore CPU phase changes")
    }

    engine.setMode(.autoCPU, now: start.addingTimeInterval(3))
    try check(engine.autoPhase == .running, "Auto lost the CPU history collected during manual sit")
}

private func testIsSleeping() throws {
    let t0 = Date(timeIntervalSince1970: 6_000)

    try check(PuppyStateEngine(mode: .nap, now: t0).isSleeping, "nap mode should be sleeping")
    try check(!PuppyStateEngine(mode: .cozySit, now: t0).isSleeping, "cozySit should not be sleeping")
    try check(!PuppyStateEngine(mode: .walk, now: t0).isSleeping, "walk should not be sleeping")
    try check(!PuppyStateEngine(mode: .alwaysRun, now: t0).isSleeping, "alwaysRun should not be sleeping")

    let autoEngine = PuppyStateEngine(mode: .autoCPU, now: t0)
    try check(!autoEngine.isSleeping, "autoCPU initial sitting should not be sleeping")

    _ = autoEngine.nextStep(now: t0.addingTimeInterval(23))
    try check(autoEngine.autoPhase == .sleeping && autoEngine.isSleeping, "autoCPU sleeping phase should be sleeping")

    autoEngine.triggerPet(now: t0.addingTimeInterval(24))
    try check(!autoEngine.isSleeping, "pet should wake autoCPU from sleeping")

    for _ in 0..<9 { _ = autoEngine.nextStep(now: t0.addingTimeInterval(25)) }
    _ = autoEngine.updateCPU(0.9, now: t0.addingTimeInterval(25))
    try check(autoEngine.autoPhase == .running && !autoEngine.isSleeping, "autoCPU running should not be sleeping")

    print("PASS isSleeping")
}

private func testSmoothTransitionAfterInteraction() throws {
    let t0 = Date(timeIntervalSince1970: 7_000)

    let walkEngine = PuppyStateEngine(mode: .walk, now: t0)
    _ = walkEngine.nextStep(now: t0)
    walkEngine.triggerPet(now: t0)
    var walkFrames: [String] = []
    for _ in 0..<20 {
        let sprite = walkEngine.nextStep(now: t0).sprite
        walkFrames.append(sprite)
        if sprite.hasPrefix("walk_") { break }
    }
    guard let lastWalkSitIdle = walkFrames.lastIndex(of: "sit_idle"),
          let firstWalk = walkFrames.firstIndex(where: { $0.hasPrefix("walk_") }),
          firstWalk > lastWalkSitIdle else {
        throw TestFailure.assertion("walk transition missing sit_idle or walk_: \(walkFrames)")
    }
    let walkBetween = walkFrames[(lastWalkSitIdle + 1)..<firstWalk]
    try check(walkBetween.contains("sit_stand"),
              "walk transition after pet missing sit_stand: \(walkFrames)")

    let runEngine = PuppyStateEngine(mode: .alwaysRun, now: t0)
    _ = runEngine.nextStep(now: t0)
    runEngine.triggerPet(now: t0)
    var runFrames: [String] = []
    for _ in 0..<20 {
        let sprite = runEngine.nextStep(now: t0).sprite
        runFrames.append(sprite)
        if sprite.hasPrefix("run_") { break }
    }
    guard let lastRunSitIdle = runFrames.lastIndex(of: "sit_idle"),
          let firstRun = runFrames.firstIndex(where: { $0.hasPrefix("run_") }),
          firstRun > lastRunSitIdle else {
        throw TestFailure.assertion("alwaysRun transition missing sit_idle or run_: \(runFrames)")
    }
    let runBetween = runFrames[(lastRunSitIdle + 1)..<firstRun]
    try check(runBetween.contains("sit_stand"),
              "alwaysRun transition after pet missing sit_stand: \(runFrames)")

    let napEngine = PuppyStateEngine(mode: .nap, now: t0)
    _ = napEngine.nextStep(now: t0)
    napEngine.triggerPet(now: t0)
    var napFrames: [String] = []
    for _ in 0..<25 {
        let sprite = napEngine.nextStep(now: t0).sprite
        napFrames.append(sprite)
        if sprite == "nap_1" {
            let nextBreath = napEngine.nextStep(now: t0).sprite
            try check(nextBreath == "nap_2",
                      "nap breath after transition nap_1 expected nap_2, got \(nextBreath): \(napFrames)")
            break
        }
    }
    try check(napFrames.contains("nap_1"),
              "nap transition after pet did not reach nap_1: \(napFrames)")

    print("PASS smooth transition after interaction")
}

private func testBlinkAndWagVariants() throws {
    let t0 = Date(timeIntervalSince1970: 8_000)
    let engine = PuppyStateEngine(mode: .cozySit, now: t0, random: SeededRandom(state: 105))
    var sawNormalBlink = false
    var sawSlowBlink = false
    var sawDoubleBlink = false
    var wagCounts: Set<Int> = []

    for _ in 0..<2500 {
        let step = engine.nextStep(now: t0)
        if step.sprite == "sit_half_blink" {
            let blink = engine.nextStep(now: t0)
            let close = engine.nextStep(now: t0)
            let after = engine.nextStep(now: t0)
            try check(blink.sprite == "sit_blink" && close.sprite == "sit_half_blink" && after.sprite == "sit_idle",
                      "unexpected blink frames: \([step.sprite, blink.sprite, close.sprite, after.sprite])")
            if blink.duration >= 0.35 {
                sawSlowBlink = true
            } else if after.duration <= 0.15 {
                let b2Open = engine.nextStep(now: t0)
                let b2 = engine.nextStep(now: t0)
                let b2Close = engine.nextStep(now: t0)
                let b2After = engine.nextStep(now: t0)
                try check([b2Open.sprite, b2.sprite, b2Close.sprite, b2After.sprite] == ["sit_half_blink", "sit_blink", "sit_half_blink", "sit_idle"],
                          "unexpected double blink second half: \([b2Open.sprite, b2.sprite, b2Close.sprite, b2After.sprite])")
                sawDoubleBlink = true
            } else {
                sawNormalBlink = true
            }
        } else if step.sprite == "sit_wag" {
            var count = 1
            while count <= 4 {
                let idle = engine.nextStep(now: t0)
                try check(idle.sprite == "sit_idle", "expected sit_idle after sit_wag, got \(idle.sprite)")
                if idle.duration > 0.5 { break }
                let nextWag = engine.nextStep(now: t0)
                try check(nextWag.sprite == "sit_wag", "expected consecutive sit_wag, got \(nextWag.sprite)")
                count += 1
            }
            try check((2...4).contains(count), "wag count \(count) out of range 2...4")
            wagCounts.insert(count)
        }
        if sawNormalBlink && sawSlowBlink && sawDoubleBlink && wagCounts.count >= 2 {
            break
        }
    }
    try check(sawNormalBlink, "normal blink did not trigger")
    try check(sawSlowBlink, "slow blink did not trigger")
    try check(sawDoubleBlink, "double blink did not trigger")
    try check(wagCounts.count >= 2, "expected varied wag counts, saw \(wagCounts)")
    print("PASS blink variants and wag counts=\(wagCounts.sorted())")
}

private func testRandomSpritesAreRegistered() throws {
    let start = Date(timeIntervalSince1970: 9_000)
    let registered = Set(SpriteAssets.names)
    for mode in PuppyMode.allCases {
        let engine = PuppyStateEngine(mode: mode, now: start)
        var now = start
        for index in 0..<300 {
            if index == 100 { engine.triggerPet(now: now) }
            if index == 200 { engine.triggerStretch(now: now) }
            let frame = engine.nextStep(now: now)
            try check(registered.contains(frame.sprite), "sprite is missing from registry: \(frame.sprite)")
            try check(frame.duration > 0, "invalid frame duration for \(frame.sprite)")
            now.addTimeInterval(frame.duration)
        }
    }
}

@main
private enum RunTests {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            ("idle timeout after pet/stretch", testIdleTimeoutAfterInteraction),
            ("CPU change during interaction", testCPUChangeDoesNotInterruptInteraction),
            ("CPU tick rollback", testTickRollbackDoesNotReportFullLoad),
            ("CPU sampling failure", testSamplingFailureIsNotZeroLoad),
            ("host samples release send rights", testHostSamplesReleaseSendRights),
            ("smooth phase and mode transitions", testSmoothTransitions),
            ("groom 4-frame sequence", testGroomSequence),
            ("stride duration scales with CPU", testStrideDurationScalesWithCPU),
            ("manual mode preserves CPU history", testManualModePreservesCPUHistory),
            ("isSleeping state", testIsSleeping),
            ("smooth transition after interaction", testSmoothTransitionAfterInteraction),
            ("blink and wag variants", testBlinkAndWagVariants),
            ("random sprites are registered", testRandomSpritesAreRegistered)
        ]
        do {
            for (name, test) in tests {
                try test()
                print("PASS test: \(name)")
            }
            print("All \(tests.count) tests passed")
        } catch {
            fputs("FAIL: \(error)\n", stderr)
            exit(1)
        }
    }
}
