import Foundation

struct AnimStep: Equatable {
    let sprite: String
    let duration: TimeInterval
}

enum AutoPhase: Equatable {
    case sitting
    case sleeping
    case walking
    case running
}

/// Pure, deterministic-friendly state machine governing Puppy's behavior and transitions.
final class PuppyStateEngine {
    private enum Timing {
        static let idleToSleepSeconds: TimeInterval = 22.0
        static let sleepDurationRange: ClosedRange<TimeInterval> = 40.0...65.0
        static let napBreathInterval: TimeInterval = 1.15
    }

    private enum Threshold {
        static let enterWalkCPU = 0.14
        static let exitWalkCPU = 0.09
        static let enterRunCPU = 0.36
        static let exitRunCPU = 0.28
    }

    private static let walkFrames = ["walk_1", "walk_2_up", "walk_3", "walk_6"]
    private static let runFrames = ["run_1", "run_2", "run_3", "run_4"]

    private(set) var mode: PuppyMode
    private(set) var autoPhase: AutoPhase = .sitting
    private(set) var smoothedCPU: Double = 0.0
    private(set) var currentSpriteName: String = "sit_idle"

    private var idleBeganAt: Date
    private var sleepBeganAt: Date
    private var sleepDurationTarget: TimeInterval = 50.0
    private var queuedSteps: [AnimStep] = []
    private var isInteractionActive = false
    private var strideIndex: Int = 0
    private var napBreathPhase: Int = 0

    init(mode: PuppyMode = .autoCPU, now: Date = Date()) {
        self.mode = mode
        self.idleBeganAt = now
        self.sleepBeganAt = now
    }

    func setMode(_ nextMode: PuppyMode, now: Date = Date()) {
        mode = nextMode
        queuedSteps.removeAll()
        isInteractionActive = false
        strideIndex = 0
        idleBeganAt = now
        if nextMode == .autoCPU {
            autoPhase = resolvedAutoPhase()
        }
    }

    func triggerPet(now: Date = Date()) {
        idleBeganAt = now
        wakeFromSleepIfNeeded(now: now)
        isInteractionActive = true
        queuedSteps = [
            AnimStep(sprite: "sit_happy", duration: 0.70),
            AnimStep(sprite: "sit_wag", duration: 0.28),
            AnimStep(sprite: "sit_happy", duration: 0.65),
            AnimStep(sprite: "sit_wag", duration: 0.28),
            AnimStep(sprite: "sit_idle", duration: 1.0)
        ]
    }

    func triggerStretch(now: Date = Date()) {
        idleBeganAt = now
        wakeFromSleepIfNeeded(now: now)
        isInteractionActive = true
        queuedSteps = [
            AnimStep(sprite: "stretch", duration: 1.05),
            AnimStep(sprite: "sit_side", duration: 0.16),
            AnimStep(sprite: "sit_turn", duration: 0.16),
            AnimStep(sprite: "sit_happy", duration: 0.45),
            AnimStep(sprite: "sit_idle", duration: 1.0)
        ]
    }

    /// Updates smoothed CPU load and returns true if Puppy immediately transitioned phase.
    func updateCPU(_ rawSample: Double, now: Date = Date()) -> Bool {
        smoothedCPU = smoothedCPU * 0.45 + rawSample * 0.55
        guard mode == .autoCPU, !isInteractionActive else { return false }

        let desired = resolvedAutoPhase()
        guard desired != autoPhase else { return false }

        let previous = autoPhase
        autoPhase = desired
        applyPhaseTransition(from: previous, to: desired, now: now)
        return true
    }

    func nextStep(now: Date = Date()) -> AnimStep {
        if !queuedSteps.isEmpty {
            let step = queuedSteps.removeFirst()
            currentSpriteName = step.sprite
            return step
        }

        isInteractionActive = false

        let step = computeModeStep(now: now)
        currentSpriteName = step.sprite
        return step
    }

    func statusDescription() -> String {
        let pct = Int((smoothedCPU * 100).rounded())
        switch mode {
        case .autoCPU:
            return "\(autoPhaseDescription) · CPU \(pct)%"
        case .walk:
            return "Puppy 正在悠闲慢步 · CPU \(pct)%"
        case .alwaysRun:
            return "Puppy 正在快乐小跑 · CPU \(pct)%"
        case .cozySit:
            return "Puppy 正坐着卖萌 · CPU \(pct)%"
        case .nap:
            return "Puppy 正在安心打盹 · CPU \(pct)%"
        }
    }

    // MARK: - Private Helpers

    private var autoPhaseDescription: String {
        switch autoPhase {
        case .sitting: return "Puppy 正乖乖坐着"
        case .sleeping: return "Puppy 正在打盹"
        case .walking: return "Puppy 正在悠闲散步"
        case .running: return "Puppy 正在撒欢小跑"
        }
    }

    private func wakeFromSleepIfNeeded(now: Date) {
        if autoPhase == .sleeping {
            autoPhase = .sitting
            idleBeganAt = now
        }
    }

    private func resolvedAutoPhase() -> AutoPhase {
        switch autoPhase {
        case .sitting, .sleeping:
            if smoothedCPU >= Threshold.enterRunCPU { return .running }
            if smoothedCPU >= Threshold.enterWalkCPU { return .walking }
            return autoPhase
        case .walking:
            if smoothedCPU >= Threshold.enterRunCPU { return .running }
            if smoothedCPU < Threshold.exitWalkCPU { return .sitting }
            return .walking
        case .running:
            if smoothedCPU < Threshold.exitWalkCPU { return .sitting }
            if smoothedCPU < Threshold.exitRunCPU { return .walking }
            return .running
        }
    }

    private func applyPhaseTransition(from previous: AutoPhase, to desired: AutoPhase, now: Date) {
        switch desired {
        case .walking:
            strideIndex = 0
            if previous == .sleeping {
                queuedSteps = [AnimStep(sprite: "stretch", duration: 0.75)]
            } else if previous == .sitting {
                queuedSteps = [
                    AnimStep(sprite: "sit_turn", duration: 0.14),
                    AnimStep(sprite: "sit_side", duration: 0.14)
                ]
            } else {
                queuedSteps = []
            }
        case .running:
            strideIndex = 0
            if previous == .sleeping {
                queuedSteps = [
                    AnimStep(sprite: "stretch", duration: 0.75),
                    AnimStep(sprite: "pounce_crouch", duration: 0.15)
                ]
            } else if previous == .sitting {
                queuedSteps = [
                    AnimStep(sprite: "sit_turn", duration: 0.11),
                    AnimStep(sprite: "pounce_crouch", duration: 0.16)
                ]
            } else {
                queuedSteps = [AnimStep(sprite: "pounce_crouch", duration: 0.12)]
            }
        case .sitting:
            idleBeganAt = now
            var steps: [AnimStep] = []
            if previous == .sleeping {
                steps.append(AnimStep(sprite: "stretch", duration: 0.90))
            }
            steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
            steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
            steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            queuedSteps = steps
        case .sleeping:
            break
        }
    }

    private func computeModeStep(now: Date) -> AnimStep {
        switch mode {
        case .walk:
            return nextStrideStep(frames: Self.walkFrames, duration: 0.17)
        case .alwaysRun:
            return nextStrideStep(frames: Self.runFrames, duration: 0.11)
        case .cozySit:
            return nextSittingMicroAction(allowNap: false, now: now)
        case .nap:
            return nextNapBreathStep()
        case .autoCPU:
            return nextAutoCPUStep(now: now)
        }
    }

    private func nextAutoCPUStep(now: Date) -> AnimStep {
        switch autoPhase {
        case .running:
            let t = min(1.0, max(0.0, (smoothedCPU - 0.30) / 0.65))
            return nextStrideStep(frames: Self.runFrames, duration: 0.13 - t * 0.075)
        case .walking:
            let t = min(1.0, max(0.0, (smoothedCPU - 0.10) / 0.26))
            return nextStrideStep(frames: Self.walkFrames, duration: 0.22 - t * 0.09)
        case .sleeping:
            return nextSleepingStep(now: now)
        case .sitting:
            return nextSittingMicroAction(allowNap: true, now: now)
        }
    }

    private func nextStrideStep(frames: [String], duration: TimeInterval) -> AnimStep {
        let sprite = frames[strideIndex % frames.count]
        strideIndex += 1
        return AnimStep(sprite: sprite, duration: duration)
    }

    private func nextNapBreathStep() -> AnimStep {
        napBreathPhase = (napBreathPhase + 1) % 2
        let sprite = (napBreathPhase == 0) ? "nap_1" : "nap_2"
        return AnimStep(sprite: sprite, duration: Timing.napBreathInterval)
    }

    private func nextSleepingStep(now: Date) -> AnimStep {
        if now.timeIntervalSince(sleepBeganAt) >= sleepDurationTarget {
            autoPhase = .sitting
            idleBeganAt = now
            queuedSteps = [
                AnimStep(sprite: "sit_side", duration: 0.18),
                AnimStep(sprite: "sit_turn", duration: 0.16),
                AnimStep(sprite: "sit_idle", duration: 1.6)
            ]
            return AnimStep(sprite: "stretch", duration: 0.95)
        }
        return nextNapBreathStep()
    }

    private func nextSittingMicroAction(allowNap: Bool, now: Date) -> AnimStep {
        if allowNap && now.timeIntervalSince(idleBeganAt) > Timing.idleToSleepSeconds {
            return beginSleepSequence(now: now)
        }
        if currentSpriteName != "sit_idle" {
            return AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.8...3.4))
        }
        return pickRandomMicroAction()
    }

    private func beginSleepSequence(now: Date) -> AnimStep {
        autoPhase = .sleeping
        sleepBeganAt = now
        sleepDurationTarget = TimeInterval.random(in: Timing.sleepDurationRange)
        queuedSteps = [
            AnimStep(sprite: "sit_turn", duration: 0.18),
            AnimStep(sprite: "sit_side", duration: 0.22),
            AnimStep(sprite: "sleep_crouch", duration: 0.55),
            AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)
        ]
        return AnimStep(sprite: "sit_yawn", duration: 0.65)
    }

    private func pickRandomMicroAction() -> AnimStep {
        let roll = Int.random(in: 0..<100)
        switch roll {
        case 0..<26:
            queuedSteps = [AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.6...3.0))]
            return AnimStep(sprite: "sit_blink", duration: 0.14)
        case 26..<44:
            queuedSteps = [
                AnimStep(sprite: "sit_idle", duration: 0.22),
                AnimStep(sprite: "sit_wag", duration: 0.24),
                AnimStep(sprite: "sit_idle", duration: 1.8)
            ]
            return AnimStep(sprite: "sit_wag", duration: 0.24)
        case 44..<58:
            queuedSteps = [AnimStep(sprite: "sit_idle", duration: 2.0)]
            return AnimStep(sprite: "sit_tilt", duration: 1.25)
        case 58..<72:
            queuedSteps = [
                AnimStep(sprite: "groom_wash", duration: 0.42),
                AnimStep(sprite: "groom_lick", duration: 0.38),
                AnimStep(sprite: "groom_wash", duration: 0.45),
                AnimStep(sprite: "sit_happy", duration: 0.55),
                AnimStep(sprite: "sit_idle", duration: 1.8)
            ]
            return AnimStep(sprite: "groom_lick", duration: 0.42)
        case 72..<82:
            queuedSteps = [
                AnimStep(sprite: "sit_happy", duration: 0.40),
                AnimStep(sprite: "sit_idle", duration: 2.0)
            ]
            return AnimStep(sprite: "sit_yawn", duration: 0.72)
        case 82..<90:
            queuedSteps = [
                AnimStep(sprite: "sit_side", duration: 0.90),
                AnimStep(sprite: "sit_turn", duration: 0.22),
                AnimStep(sprite: "sit_idle", duration: 1.8)
            ]
            return AnimStep(sprite: "sit_turn", duration: 0.22)
        case 90..<95:
            queuedSteps = [AnimStep(sprite: "sit_idle", duration: 2.0)]
            return AnimStep(sprite: "sit_happy", duration: 0.70)
        default:
            queuedSteps = [
                AnimStep(sprite: "sit_side", duration: 0.14),
                AnimStep(sprite: "walk_1", duration: 0.18),
                AnimStep(sprite: "walk_2_up", duration: 0.18),
                AnimStep(sprite: "walk_3", duration: 0.18),
                AnimStep(sprite: "walk_6", duration: 0.18),
                AnimStep(sprite: "sit_side", duration: 0.16),
                AnimStep(sprite: "sit_turn", duration: 0.16),
                AnimStep(sprite: "sit_idle", duration: 2.0)
            ]
            return AnimStep(sprite: "sit_turn", duration: 0.14)
        }
    }
}
