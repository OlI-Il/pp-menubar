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
        static let napBreathDurations: [TimeInterval] = [0.90, 0.55, 0.60, 0.85]
    }

    private enum Threshold {
        static let enterWalkCPU = 0.14
        static let exitWalkCPU = 0.09
        static let enterRunCPU = 0.36
        static let exitRunCPU = 0.28
    }

    private enum Smoothing {
        static let previousWeight = 0.45
        static let sampleWeight = 0.55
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
    private static let napFrames = ["nap_1", "nap_2", "nap_3", "nap_4"]

    private(set) var mode: PuppyMode
    private(set) var autoPhase: AutoPhase = .sitting
    private(set) var smoothedCPU: Double = 0.0
    private(set) var currentSpriteName: String = "sit_idle"

    var isSleeping: Bool {
        mode == .nap || (mode == .autoCPU && autoPhase == .sleeping)
    }

    private var idleBeganAt: Date
    private var sleepBeganAt: Date
    private var sleepDurationTarget: TimeInterval = 50.0
    private var queuedSteps: [AnimStep] = []
    private var isInteractionActive = false
    private var strideIndex: Int = 0
    private var napBreathPhase: Int = 0
    private struct EngineRandom: RandomNumberGenerator {
        var source: any RandomNumberGenerator

        mutating func next() -> UInt64 { source.next() }
    }

    private var random: EngineRandom

    init(
        mode: PuppyMode = .autoCPU,
        now: Date = Date(),
        random: any RandomNumberGenerator = SystemRandomNumberGenerator()
    ) {
        self.mode = mode
        self.random = EngineRandom(source: random)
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
            autoPhase = resolvedAutoPhase(from: initialAutoPhase(for: posture))
            targetPhase = autoPhase
            if targetPhase == .sleeping && posture != .sleeping {
                sleepBeganAt = now
            }
        }

        applyPhaseTransition(to: targetPhase, now: now)
    }

    func triggerPet(now: Date = Date()) {
        let posture = beginInteraction(now: now)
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
        let posture = beginInteraction(now: now)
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
        smoothedCPU = smoothedCPU * Smoothing.previousWeight + rawSample * Smoothing.sampleWeight
        guard mode == .autoCPU, !isInteractionActive else { return false }

        let desired = resolvedAutoPhase(from: autoPhase)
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

        let wasInteractionActive = isInteractionActive
        isInteractionActive = false

        if wasInteractionActive {
            let resumePhase = activePhase
            if resumePhase == .walking || resumePhase == .running || resumePhase == .sleeping {
                let steps = transitionSteps(from: currentPosture(), to: resumePhase)
                if !steps.isEmpty {
                    if resumePhase == .sleeping {
                        napBreathPhase = 0
                    } else {
                        strideIndex = 0
                    }
                    let step = startSequence(steps) { computeModeStep(now: now) }
                    currentSpriteName = step.sprite
                    return step
                }
            }
        }

        let step = computeModeStep(now: now)
        currentSpriteName = step.sprite
        return step
    }

    // MARK: - Private Helpers

    private func beginInteraction(now: Date) -> Posture {
        let posture = currentPosture()
        idleBeganAt = now
        wakeFromSleepIfNeeded(now: now)
        isInteractionActive = true
        return posture
    }

    private var activePhase: AutoPhase {
        switch mode {
        case .walk: return .walking
        case .alwaysRun: return .running
        case .cozySit: return .sitting
        case .nap: return .sleeping
        case .autoCPU: return autoPhase
        }
    }

    private func wakeFromSleepIfNeeded(now: Date) {
        if autoPhase == .sleeping {
            autoPhase = .sitting
            idleBeganAt = now
        }
    }

    private func resolvedAutoPhase(from phase: AutoPhase) -> AutoPhase {
        switch phase {
        case .sitting, .sleeping:
            if smoothedCPU >= Threshold.enterRunCPU { return .running }
            if smoothedCPU >= Threshold.enterWalkCPU { return .walking }
            return phase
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
        case "sleep_tuck", "sleep_crouch":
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
        case .walking: return stepsToWalk(from: posture)
        case .running: return stepsToRun(from: posture)
        case .sitting: return stepsToSit(from: posture)
        case .sleeping: return stepsToSleep(from: posture)
        }
    }

    private func wakeStretchSteps(
        includeCrouch: Bool,
        crouch: TimeInterval,
        stretch1: TimeInterval,
        stretch2: TimeInterval,
        stretch3: TimeInterval
    ) -> [AnimStep] {
        var steps: [AnimStep] = includeCrouch
            ? [AnimStep(sprite: "sleep_crouch", duration: crouch)]
            : []
        steps.append(contentsOf: [
            AnimStep(sprite: "stretch_1", duration: stretch1),
            AnimStep(sprite: "stretch_2", duration: stretch2),
            AnimStep(sprite: "stretch_3", duration: stretch3)
        ])
        return steps
    }

    private func sitToStandSteps(
        from posture: Posture,
        turn: TimeInterval,
        side: TimeInterval,
        stand: TimeInterval
    ) -> [AnimStep] {
        switch posture {
        case .frontSit:
            return [
                AnimStep(sprite: "sit_turn", duration: turn),
                AnimStep(sprite: "sit_side", duration: side),
                AnimStep(sprite: "sit_stand", duration: stand)
            ]
        case .turnSit:
            return [
                AnimStep(sprite: "sit_side", duration: side),
                AnimStep(sprite: "sit_stand", duration: stand)
            ]
        case .sideSit:
            return [AnimStep(sprite: "sit_stand", duration: stand)]
        default:
            return []
        }
    }

    private func stepsToWalk(from posture: Posture) -> [AnimStep] {
        switch posture {
        case .sleeping, .sleepCrouch:
            return wakeStretchSteps(
                includeCrouch: posture == .sleeping,
                crouch: 0.32,
                stretch1: 0.18,
                stretch2: 0.38,
                stretch3: 0.19
            )
        case .frontSit, .turnSit, .sideSit:
            return sitToStandSteps(from: posture, turn: 0.14, side: 0.14, stand: 0.12)
        case .sitStand, .stretching, .walking, .running, .pounceCrouch:
            return []
        }
    }

    private func stepsToRun(from posture: Posture) -> [AnimStep] {
        let pounce = AnimStep(sprite: "pounce_crouch", duration: 0.14)
        switch posture {
        case .sleeping, .sleepCrouch:
            return wakeStretchSteps(
                includeCrouch: posture == .sleeping,
                crouch: 0.30,
                stretch1: 0.16,
                stretch2: 0.36,
                stretch3: 0.18
            ) + [AnimStep(sprite: "pounce_crouch", duration: 0.15)]
        case .stretching:
            return [AnimStep(sprite: "pounce_crouch", duration: 0.15)]
        case .frontSit, .turnSit, .sideSit:
            return sitToStandSteps(from: posture, turn: 0.11, side: 0.11, stand: 0.10) + [pounce]
        case .sitStand, .walking:
            return [AnimStep(sprite: "pounce_crouch", duration: 0.12)]
        case .running, .pounceCrouch:
            return []
        }
    }

    private func stepsToSit(from posture: Posture) -> [AnimStep] {
        let settleToFront = [
            AnimStep(sprite: "sit_side", duration: 0.16),
            AnimStep(sprite: "sit_turn", duration: 0.16),
            AnimStep(sprite: "sit_idle", duration: 1.4)
        ]
        switch posture {
        case .sleeping, .sleepCrouch:
            return wakeStretchSteps(
                includeCrouch: posture == .sleeping,
                crouch: 0.35,
                stretch1: 0.20,
                stretch2: 0.43,
                stretch3: 0.22
            ) + settleToFront
        case .stretching, .sitStand:
            return settleToFront
        case .walking, .pounceCrouch:
            return [AnimStep(sprite: "sit_stand", duration: 0.12)] + settleToFront
        case .running:
            return [
                nextStrideStep(frames: Self.walkFrames, duration: 0.13),
                nextStrideStep(frames: Self.walkFrames, duration: 0.17),
                AnimStep(sprite: "sit_stand", duration: 0.12)
            ] + settleToFront
        case .sideSit:
            return [
                AnimStep(sprite: "sit_turn", duration: 0.16),
                AnimStep(sprite: "sit_idle", duration: 1.4)
            ]
        case .turnSit:
            return [AnimStep(sprite: "sit_idle", duration: 1.4)]
        case .frontSit:
            return currentSpriteName == "sit_idle" ? [] : [AnimStep(sprite: "sit_idle", duration: 1.4)]
        }
    }

    private func stepsToSleep(from posture: Posture) -> [AnimStep] {
        let settleToNap = [
            AnimStep(sprite: "sleep_tuck", duration: 0.22),
            AnimStep(sprite: "sleep_crouch", duration: 0.45),
            AnimStep(sprite: "nap_1", duration: Timing.napBreathDurations[0])
        ]
        switch posture {
        case .frontSit:
            return [
                AnimStep(sprite: "sit_yawn_1", duration: 0.18),
                AnimStep(sprite: "sit_yawn", duration: 0.50),
                AnimStep(sprite: "sit_yawn_3", duration: 0.18),
                AnimStep(sprite: "sit_turn", duration: 0.18),
                AnimStep(sprite: "sit_side", duration: 0.22)
            ] + settleToNap
        case .turnSit:
            return [AnimStep(sprite: "sit_side", duration: 0.22)] + settleToNap
        case .sideSit, .sitStand, .stretching:
            return settleToNap
        case .walking, .pounceCrouch:
            return [AnimStep(sprite: "sit_side", duration: 0.18)] + settleToNap
        case .running:
            return [
                nextStrideStep(frames: Self.walkFrames, duration: 0.14),
                nextStrideStep(frames: Self.walkFrames, duration: 0.19),
                AnimStep(sprite: "sit_side", duration: 0.18)
            ] + settleToNap
        case .sleepCrouch:
            return [AnimStep(sprite: "nap_1", duration: Timing.napBreathDurations[0])]
        case .sleeping:
            return []
        }
    }

    private func computeModeStep(now: Date) -> AnimStep {
        switch mode {
        case .walk:
            return nextStrideStep(frames: Self.walkFrames, duration: strideDuration(for: .walking))
        case .alwaysRun:
            return nextStrideStep(frames: Self.runFrames, duration: strideDuration(for: .running))
        case .cozySit:
            return nextSittingMicroAction(allowNap: false, allowSideTurn: false, now: now)
        case .nap:
            return nextNapBreathStep()
        case .autoCPU:
            return nextAutoCPUStep(now: now)
        }
    }

    private func nextAutoCPUStep(now: Date) -> AnimStep {
        switch autoPhase {
        case .running:
            return nextStrideStep(frames: Self.runFrames, duration: strideDuration(for: .running))
        case .walking:
            return nextStrideStep(frames: Self.walkFrames, duration: strideDuration(for: .walking))
        case .sleeping:
            return nextSleepingStep(now: now)
        case .sitting:
            return nextSittingMicroAction(allowNap: true, allowSideTurn: true, now: now)
        }
    }

    private func strideDuration(for phase: AutoPhase) -> TimeInterval {
        let cpu: Double
        switch mode {
        case .walk:
            cpu = 0.2
        case .alwaysRun:
            cpu = 0.6
        case .autoCPU, .cozySit, .nap:
            cpu = smoothedCPU
        }

        switch phase {
        case .walking:
            let t = ((cpu - Threshold.exitWalkCPU) / (Threshold.enterRunCPU - Threshold.exitWalkCPU)).unitClamped
            return 0.20 - t * (0.20 - 0.11)
        case .running:
            let t = ((cpu - Threshold.enterRunCPU) / (1.0 - Threshold.enterRunCPU)).unitClamped
            return 0.10 - t * (0.10 - 0.06)
        case .sitting, .sleeping:
            return 0.20
        }
    }

    private func nextStrideStep(frames: [String], duration: TimeInterval) -> AnimStep {
        let sprite = frames[strideIndex % frames.count]
        strideIndex += 1
        return AnimStep(sprite: sprite, duration: duration)
    }

    private func nextNapBreathStep() -> AnimStep {
        napBreathPhase = (napBreathPhase + 1) % Self.napFrames.count
        let sprite = Self.napFrames[napBreathPhase]
        return AnimStep(sprite: sprite, duration: Timing.napBreathDurations[napBreathPhase])
    }

    private func nextSleepingStep(now: Date) -> AnimStep {
        if now.timeIntervalSince(sleepBeganAt) >= sleepDurationTarget {
            autoPhase = .sitting
            idleBeganAt = now
            let steps = transitionSteps(from: currentPosture(), to: .sitting)
            return startSequence(steps) { nextNapBreathStep() }
        }
        return nextNapBreathStep()
    }

    private func nextSittingMicroAction(allowNap: Bool, allowSideTurn: Bool, now: Date) -> AnimStep {
        if allowNap && now.timeIntervalSince(idleBeganAt) > Timing.idleToSleepSeconds {
            return beginSleepSequence(now: now)
        }
        if currentSpriteName != "sit_idle" {
            return AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.8...3.4, using: &random))
        }
        return pickRandomMicroAction(allowSideTurn: allowSideTurn)
    }

    private func beginSleepSequence(now: Date) -> AnimStep {
        autoPhase = .sleeping
        sleepBeganAt = now
        sleepDurationTarget = TimeInterval.random(in: Timing.sleepDurationRange, using: &random)
        napBreathPhase = 0
        let steps = transitionSteps(from: currentPosture(), to: .sleeping)
        return startSequence(steps) { nextNapBreathStep() }
    }

    private func startSequence(_ steps: [AnimStep], fallback: () -> AnimStep) -> AnimStep {
        guard let first = steps.first else { return fallback() }
        queuedSteps = Array(steps.dropFirst())
        return first
    }

    private enum IdleMicroAction {
        case blink
        case wag
        case headTilt
        case groom
        case yawn
        case smile
        case sideGlance
        case shortStroll

        var weight: Int {
            switch self {
            case .blink: return 26
            case .wag: return 18
            case .headTilt: return 14
            case .groom: return 14
            case .yawn: return 10
            case .smile: return 5
            case .sideGlance: return 8
            case .shortStroll: return 5
            }
        }

        static let frontOnly: [IdleMicroAction] = [.blink, .wag, .headTilt, .groom, .yawn, .smile]
        static let all: [IdleMicroAction] = frontOnly + [.sideGlance, .shortStroll]

        func steps(using random: inout EngineRandom) -> [AnimStep] {
            switch self {
            case .blink:
                let roll = Int.random(in: 0..<100, using: &random)
                if roll < 25 {
                    // Slow affectionate blink
                    return [
                        AnimStep(sprite: "sit_half_blink", duration: 0.10),
                        AnimStep(sprite: "sit_blink", duration: 0.42),
                        AnimStep(sprite: "sit_half_blink", duration: 0.12),
                        AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.8...3.2, using: &random))
                    ]
                } else if roll < 45 {
                    // Double blink
                    return [
                        AnimStep(sprite: "sit_half_blink", duration: 0.05),
                        AnimStep(sprite: "sit_blink", duration: 0.10),
                        AnimStep(sprite: "sit_half_blink", duration: 0.05),
                        AnimStep(sprite: "sit_idle", duration: 0.12),
                        AnimStep(sprite: "sit_half_blink", duration: 0.05),
                        AnimStep(sprite: "sit_blink", duration: 0.10),
                        AnimStep(sprite: "sit_half_blink", duration: 0.05),
                        AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.6...2.8, using: &random))
                    ]
                }
                return [
                    AnimStep(sprite: "sit_half_blink", duration: 0.06),
                    AnimStep(sprite: "sit_blink", duration: 0.12),
                    AnimStep(sprite: "sit_half_blink", duration: 0.06),
                    AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.6...3.0, using: &random))
                ]
            case .wag:
                let count = Int.random(in: 2...4, using: &random)
                var steps: [AnimStep] = []
                for i in 0..<count {
                    let isLast = i == count - 1
                    steps.append(AnimStep(sprite: "sit_wag", duration: isLast ? 0.26 : 0.18))
                    if !isLast {
                        steps.append(AnimStep(sprite: "sit_idle", duration: 0.16))
                    }
                }
                steps.append(AnimStep(sprite: "sit_idle", duration: TimeInterval.random(in: 1.6...2.4, using: &random)))
                return steps
            case .headTilt:
                return [
                    AnimStep(sprite: "sit_half_tilt", duration: 0.08),
                    AnimStep(sprite: "sit_tilt", duration: 1.15),
                    AnimStep(sprite: "sit_half_tilt", duration: 0.08),
                    AnimStep(sprite: "sit_idle", duration: 2.0)
                ]
            case .groom:
                return [
                    AnimStep(sprite: "groom_1", duration: 0.18),
                    AnimStep(sprite: "groom_2", duration: 0.30),
                    AnimStep(sprite: "groom_3", duration: 0.22),
                    AnimStep(sprite: "groom_4", duration: 0.25),
                    AnimStep(sprite: "groom_3", duration: 0.21),
                    AnimStep(sprite: "groom_4", duration: 0.26),
                    AnimStep(sprite: "groom_1", duration: 0.18),
                    AnimStep(sprite: "sit_happy", duration: 0.55),
                    AnimStep(sprite: "sit_idle", duration: 1.8)
                ]
            case .yawn:
                return [
                    AnimStep(sprite: "sit_yawn_1", duration: 0.18),
                    AnimStep(sprite: "sit_yawn", duration: 0.52),
                    AnimStep(sprite: "sit_yawn_3", duration: 0.20),
                    AnimStep(sprite: "sit_happy", duration: 0.40),
                    AnimStep(sprite: "sit_idle", duration: 2.0)
                ]
            case .smile:
                return [
                    AnimStep(sprite: "sit_happy", duration: 0.70),
                    AnimStep(sprite: "sit_idle", duration: 2.0)
                ]
            case .sideGlance:
                return [
                    AnimStep(sprite: "sit_turn", duration: 0.22),
                    AnimStep(sprite: "sit_side", duration: 0.90),
                    AnimStep(sprite: "sit_turn", duration: 0.22),
                    AnimStep(sprite: "sit_idle", duration: 1.8)
                ]
            case .shortStroll:
                return [
                    AnimStep(sprite: "sit_turn", duration: 0.14),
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
            }
        }
    }

    private func pickRandomMicroAction(allowSideTurn: Bool) -> AnimStep {
        let candidates = allowSideTurn ? IdleMicroAction.all : IdleMicroAction.frontOnly
        let totalWeight = candidates.reduce(0) { $0 + $1.weight }
        var remaining = Int.random(in: 0..<totalWeight, using: &random)
        let selected = candidates.first { action in
            remaining -= action.weight
            return remaining < 0
        } ?? .blink
        return startSequence(selected.steps(using: &random)) { AnimStep(sprite: "sit_idle", duration: 2.0) }
    }
}
