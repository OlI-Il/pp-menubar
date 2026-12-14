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
        static let napBreathInterval: TimeInterval = 0.70
    }

    private enum Threshold {
        static let enterWalkCPU = 0.14
        static let exitWalkCPU = 0.09
        static let enterRunCPU = 0.36
        static let exitRunCPU = 0.28
    }

    private enum Posture {
        case frontSit
        case turnSit
        case sideSit
        case sitStand
        case pounceCrouch
        case sleepCrouch
        case sleeping
        case stretching
        case walking
        case running

        var isStride: Bool {
            self == .walking || self == .running || self == .pounceCrouch
        }
    }

    private static let walkFrames = ["walk_1", "walk_2", "walk_3", "walk_4", "walk_5", "walk_6"]
    private static let runFrames = ["run_1", "run_4", "run_2", "run_3"]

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
        let posture = currentPosture()
        mode = nextMode
        isInteractionActive = false
        idleBeganAt = now

        let targetPhase: AutoPhase
        switch nextMode {
        case .walk:
            targetPhase = .walking
        case .alwaysRun:
            targetPhase = .running
        case .cozySit:
            targetPhase = .sitting
        case .nap:
            targetPhase = .sleeping
            sleepBeganAt = now
        case .autoCPU:
            autoPhase = initialAutoPhase(for: posture)
            autoPhase = resolvedAutoPhase()
            targetPhase = autoPhase
            if targetPhase == .sleeping && posture != .sleeping {
                sleepBeganAt = now
            }
        }

        applyPhaseTransition(to: targetPhase, now: now)
    }

    func triggerPet(now: Date = Date()) {
        let posture = currentPosture()
        idleBeganAt = now
        wakeFromSleepIfNeeded(now: now)
        isInteractionActive = true
        var steps: [AnimStep] = []
        switch posture {
        case .sleeping:
            steps.append(AnimStep(sprite: "sleep_crouch", duration: 0.30))
            steps.append(AnimStep(sprite: "sit_side", duration: 0.14))
            steps.append(AnimStep(sprite: "sit_turn", duration: 0.14))
        case .sleepCrouch, .stretching, .walking, .running, .pounceCrouch, .sitStand:
            steps.append(AnimStep(sprite: "sit_side", duration: 0.14))
            steps.append(AnimStep(sprite: "sit_turn", duration: 0.14))
        case .sideSit, .turnSit:
            steps.append(AnimStep(sprite: "sit_turn", duration: 0.12))
        case .frontSit:
            break
        }
        steps.append(contentsOf: [
            AnimStep(sprite: "sit_happy", duration: 0.70),
            AnimStep(sprite: "sit_wag", duration: 0.28),
            AnimStep(sprite: "sit_happy", duration: 0.65),
            AnimStep(sprite: "sit_wag", duration: 0.28),
            AnimStep(sprite: "sit_idle", duration: 1.0)
        ])
        queuedSteps = steps
    }

    func triggerStretch(now: Date = Date()) {
        let posture = currentPosture()
        idleBeganAt = now
        wakeFromSleepIfNeeded(now: now)
        isInteractionActive = true
        var steps: [AnimStep] = []
        switch posture {
        case .frontSit:
            steps.append(AnimStep(sprite: "sit_turn", duration: 0.12))
            steps.append(AnimStep(sprite: "sit_side", duration: 0.12))
        case .turnSit:
            steps.append(AnimStep(sprite: "sit_side", duration: 0.12))
        case .sleeping:
            steps.append(AnimStep(sprite: "sleep_crouch", duration: 0.32))
        case .sideSit, .sitStand, .sleepCrouch, .stretching, .walking, .running, .pounceCrouch:
            break
        }
        steps.append(contentsOf: [
            AnimStep(sprite: "stretch_1", duration: 0.20),
            AnimStep(sprite: "stretch_2", duration: 0.55),
            AnimStep(sprite: "stretch_3", duration: 0.25),
            AnimStep(sprite: "sit_side", duration: 0.16),
            AnimStep(sprite: "sit_turn", duration: 0.16),
            AnimStep(sprite: "sit_happy", duration: 0.45),
            AnimStep(sprite: "sit_idle", duration: 1.0)
        ])
        queuedSteps = steps
    }

    /// Updates smoothed CPU load and returns true if Puppy immediately transitioned phase.
    func updateCPU(_ rawSample: Double, now: Date = Date()) -> Bool {
        smoothedCPU = smoothedCPU * 0.45 + rawSample * 0.55
        guard mode == .autoCPU, !isInteractionActive else { return false }

        let desired = resolvedAutoPhase()
        guard desired != autoPhase else { return false }

        autoPhase = desired
        applyPhaseTransition(to: desired, now: now)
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

    private func currentPosture() -> Posture {
        switch currentSpriteName {
        case "sit_turn":
            return .turnSit
        case "sit_side":
            return .sideSit
        case "sit_stand":
            return .sitStand
        case "pounce_crouch":
            return .pounceCrouch
        case "sleep_crouch":
            return .sleepCrouch
        case let name where name.hasPrefix("nap_"):
            return .sleeping
        case let name where name == "stretch" || name.hasPrefix("stretch_"):
            return .stretching
        case let name where name.hasPrefix("walk_"):
            return .walking
        case let name where name.hasPrefix("run_"):
            return .running
        default:
            return .frontSit
        }
    }

    private func initialAutoPhase(for posture: Posture) -> AutoPhase {
        switch posture {
        case .sleeping, .sleepCrouch: return .sleeping
        case .running: return .running
        case .walking, .pounceCrouch: return .walking
        case .frontSit, .turnSit, .sideSit, .sitStand, .stretching: return .sitting
        }
    }

    private func applyPhaseTransition(to desired: AutoPhase, now: Date) {
        let posture = currentPosture()
        if (desired == .walking || desired == .running), !posture.isStride {
            strideIndex = 0
        }
        if desired == .sitting {
            idleBeganAt = now
        } else if desired == .sleeping {
            napBreathPhase = 0
        }
        queuedSteps = transitionSteps(from: posture, to: desired)
    }

    private func transitionSteps(from posture: Posture, to desired: AutoPhase) -> [AnimStep] {
        switch desired {
        case .walking:
            switch posture {
            case .sleeping:
                return [
                    AnimStep(sprite: "sleep_crouch", duration: 0.32),
                    AnimStep(sprite: "stretch_1", duration: 0.18),
                    AnimStep(sprite: "stretch_2", duration: 0.38),
                    AnimStep(sprite: "stretch_3", duration: 0.19)
                ]
            case .sleepCrouch:
                return [
                    AnimStep(sprite: "stretch_1", duration: 0.18),
                    AnimStep(sprite: "stretch_2", duration: 0.38),
                    AnimStep(sprite: "stretch_3", duration: 0.19)
                ]
            case .frontSit:
                return [
                    AnimStep(sprite: "sit_turn", duration: 0.14),
                    AnimStep(sprite: "sit_side", duration: 0.14),
                    AnimStep(sprite: "sit_stand", duration: 0.12)
                ]
            case .turnSit:
                return [
                    AnimStep(sprite: "sit_side", duration: 0.14),
                    AnimStep(sprite: "sit_stand", duration: 0.12)
                ]
            case .sideSit:
                return [AnimStep(sprite: "sit_stand", duration: 0.12)]
            case .sitStand, .stretching, .walking, .running, .pounceCrouch:
                return []
            }
        case .running:
            switch posture {
            case .sleeping:
                return [
                    AnimStep(sprite: "sleep_crouch", duration: 0.30),
                    AnimStep(sprite: "stretch_1", duration: 0.16),
                    AnimStep(sprite: "stretch_2", duration: 0.36),
                    AnimStep(sprite: "stretch_3", duration: 0.18),
                    AnimStep(sprite: "pounce_crouch", duration: 0.15)
                ]
            case .sleepCrouch:
                return [
                    AnimStep(sprite: "stretch_1", duration: 0.16),
                    AnimStep(sprite: "stretch_2", duration: 0.36),
                    AnimStep(sprite: "stretch_3", duration: 0.18),
                    AnimStep(sprite: "pounce_crouch", duration: 0.15)
                ]
            case .stretching:
                return [AnimStep(sprite: "pounce_crouch", duration: 0.15)]
            case .frontSit:
                return [
                    AnimStep(sprite: "sit_turn", duration: 0.11),
                    AnimStep(sprite: "sit_side", duration: 0.11),
                    AnimStep(sprite: "sit_stand", duration: 0.10),
                    AnimStep(sprite: "pounce_crouch", duration: 0.14)
                ]
            case .turnSit:
                return [
                    AnimStep(sprite: "sit_side", duration: 0.11),
                    AnimStep(sprite: "sit_stand", duration: 0.10),
                    AnimStep(sprite: "pounce_crouch", duration: 0.14)
                ]
            case .sideSit:
                return [
                    AnimStep(sprite: "sit_stand", duration: 0.10),
                    AnimStep(sprite: "pounce_crouch", duration: 0.14)
                ]
            case .sitStand, .walking:
                return [AnimStep(sprite: "pounce_crouch", duration: 0.12)]
            case .running, .pounceCrouch:
                return []
            }
        case .sitting:
            var steps: [AnimStep] = []
            switch posture {
            case .sleeping:
                steps.append(AnimStep(sprite: "sleep_crouch", duration: 0.35))
                steps.append(AnimStep(sprite: "stretch_1", duration: 0.20))
                steps.append(AnimStep(sprite: "stretch_2", duration: 0.43))
                steps.append(AnimStep(sprite: "stretch_3", duration: 0.22))
                steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .sleepCrouch:
                steps.append(AnimStep(sprite: "stretch_1", duration: 0.20))
                steps.append(AnimStep(sprite: "stretch_2", duration: 0.43))
                steps.append(AnimStep(sprite: "stretch_3", duration: 0.22))
                steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .stretching:
                steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .walking, .pounceCrouch:
                steps.append(AnimStep(sprite: "sit_stand", duration: 0.12))
                steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .running:
                steps.append(nextStrideStep(frames: Self.walkFrames, duration: 0.13))
                steps.append(nextStrideStep(frames: Self.walkFrames, duration: 0.17))
                steps.append(AnimStep(sprite: "sit_stand", duration: 0.12))
                steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .sitStand:
                steps.append(AnimStep(sprite: "sit_side", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .sideSit:
                steps.append(AnimStep(sprite: "sit_turn", duration: 0.16))
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .turnSit:
                steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
            case .frontSit:
                if currentSpriteName != "sit_idle" {
                    steps.append(AnimStep(sprite: "sit_idle", duration: 1.4))
                }
            }
            return steps
        case .sleeping:
            switch posture {
            case .frontSit:
                return [
                    AnimStep(sprite: "sit_yawn", duration: 0.65),
                    AnimStep(sprite: "sit_turn", duration: 0.18),
                    AnimStep(sprite: "sit_side", duration: 0.22),
                    AnimStep(sprite: "sleep_crouch", duration: 0.55),
                    AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)
                ]
            case .turnSit:
                return [
                    AnimStep(sprite: "sit_side", duration: 0.22),
                    AnimStep(sprite: "sleep_crouch", duration: 0.55),
                    AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)
                ]
            case .sideSit, .sitStand, .stretching:
                return [
                    AnimStep(sprite: "sleep_crouch", duration: 0.55),
                    AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)
                ]
            case .walking, .pounceCrouch:
                return [
                    AnimStep(sprite: "sit_side", duration: 0.18),
                    AnimStep(sprite: "sleep_crouch", duration: 0.55),
                    AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)
                ]
            case .running:
                return [
                    nextStrideStep(frames: Self.walkFrames, duration: 0.14),
                    nextStrideStep(frames: Self.walkFrames, duration: 0.19),
                    AnimStep(sprite: "sit_side", duration: 0.18),
                    AnimStep(sprite: "sleep_crouch", duration: 0.55),
                    AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)
                ]
            case .sleepCrouch:
                return [AnimStep(sprite: "nap_1", duration: Timing.napBreathInterval)]
            case .sleeping:
                return []
            }
        }
    }

    private func computeModeStep(now: Date) -> AnimStep {
        switch mode {
        case .walk:
            return nextStrideStep(frames: Self.walkFrames, duration: 0.13)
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
            return nextStrideStep(frames: Self.walkFrames, duration: 0.17 - t * 0.07)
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

    private static let napFrames = ["nap_1", "nap_2", "nap_3", "nap_4"]

    private func nextNapBreathStep() -> AnimStep {
        napBreathPhase = (napBreathPhase + 1) % Self.napFrames.count
        let sprite = Self.napFrames[napBreathPhase]
        return AnimStep(sprite: sprite, duration: Timing.napBreathInterval)
    }

    private func nextSleepingStep(now: Date) -> AnimStep {
        if now.timeIntervalSince(sleepBeganAt) >= sleepDurationTarget {
            autoPhase = .sitting
            idleBeganAt = now
            var steps = transitionSteps(from: currentPosture(), to: .sitting)
            if !steps.isEmpty {
                let first = steps.removeFirst()
                queuedSteps = steps
                return first
            }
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
        napBreathPhase = 0
        var steps = transitionSteps(from: currentPosture(), to: .sleeping)
        if !steps.isEmpty {
            let first = steps.removeFirst()
            queuedSteps = steps
            return first
        }
        return nextNapBreathStep()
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
                AnimStep(sprite: "groom_2", duration: 0.34),
                AnimStep(sprite: "groom_3", duration: 0.36),
                AnimStep(sprite: "groom_4", duration: 0.34),
                AnimStep(sprite: "groom_3", duration: 0.36),
                AnimStep(sprite: "groom_4", duration: 0.32),
                AnimStep(sprite: "groom_1", duration: 0.22),
                AnimStep(sprite: "sit_happy", duration: 0.55),
                AnimStep(sprite: "sit_idle", duration: 1.8)
            ]
            return AnimStep(sprite: "groom_1", duration: 0.24)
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
                AnimStep(sprite: "sit_stand", duration: 0.12),
                AnimStep(sprite: "walk_1", duration: 0.14),
                AnimStep(sprite: "walk_2", duration: 0.14),
                AnimStep(sprite: "walk_3", duration: 0.14),
                AnimStep(sprite: "walk_4", duration: 0.14),
                AnimStep(sprite: "walk_5", duration: 0.14),
                AnimStep(sprite: "walk_6", duration: 0.14),
                AnimStep(sprite: "sit_stand", duration: 0.12),
                AnimStep(sprite: "sit_side", duration: 0.16),
                AnimStep(sprite: "sit_turn", duration: 0.16),
                AnimStep(sprite: "sit_idle", duration: 2.0)
            ]
            return AnimStep(sprite: "sit_turn", duration: 0.14)
        }
    }
}
