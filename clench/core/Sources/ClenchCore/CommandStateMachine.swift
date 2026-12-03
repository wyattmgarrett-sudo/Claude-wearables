import Foundation

public enum Mode: Equatable, Sendable { case off, command, paused }

public enum Command: Equatable, Sendable {
    case no, repeatThat, saveForLater, goAhead, takePicture, tellMeMore, cancelAll
}

public enum Earcon: Equatable, Sendable { case on, off, paused, confirm, error }

public enum Action: Equatable, Sendable {
    case run(Command)
    case setMode(Mode)
    case earcon(Earcon)
    case pauseAudio          // freeze speech right now, do not wait for the AI
    case resumeAudio
    case muteMic(Bool)
    case askToConfirm        // the next go-ahead will really send / buy
}

public struct CommandMap: Sendable {
    public var table: [Gesture: Command]
    public init(table: [Gesture: Command]) { self.table = table }

    /// The nine-slot starting map from the project context doc. Both-hand 1 and 2 are
    /// the pause and command-mode toggles, handled by the state machine itself.
    public static let `default` = CommandMap(table: [
        Gesture(.left, 1): .no,
        Gesture(.left, 2): .repeatThat,
        Gesture(.left, 3): .saveForLater,
        Gesture(.right, 1): .goAhead,
        Gesture(.right, 2): .takePicture,
        Gesture(.right, 3): .tellMeMore,
        Gesture(.both, 3): .cancelAll,
    ])
}

public struct CommandStateMachine {
    public private(set) var mode: Mode = .off
    public var map: CommandMap = .default
    public var idleTimeout: TimeInterval = 30
    public var confirmWindow: TimeInterval = 10
    /// The hub sets this when Claude proposes something that sends or buys.
    public var sensitiveActionPending = false

    private var lastActivity: TimeInterval = 0
    private var confirmArmedAt: TimeInterval?

    public init() {}

    public mutating func handle(_ g: Gesture, at now: TimeInterval) -> [Action] {
        switch mode {
        case .off:
            if g == Gesture(.both, 2) {
                mode = .command
                lastActivity = now
                return [.setMode(.command), .earcon(.on)]
            }
            return []   // outside command mode everything but the "on" gesture is ignored

        case .paused:
            if g == Gesture(.both, 1) {
                mode = .command
                lastActivity = now
                return [.resumeAudio, .muteMic(false), .setMode(.command), .earcon(.on)]
            }
            if g == Gesture(.both, 2) {
                mode = .off
                return [.resumeAudio, .muteMic(false), .setMode(.off), .earcon(.off)]
            }
            return []

        case .command:
            lastActivity = now
            if g == Gesture(.both, 2) {
                mode = .off
                return [.setMode(.off), .earcon(.off)]
            }
            if g == Gesture(.both, 1) {
                mode = .paused
                return [.pauseAudio, .muteMic(true), .setMode(.paused), .earcon(.paused)]
            }
            guard let cmd = map.table[g] else { return [] }
            if cmd == .goAhead && sensitiveActionPending {
                if let armed = confirmArmedAt, now - armed <= confirmWindow {
                    confirmArmedAt = nil
                    sensitiveActionPending = false
                } else {
                    confirmArmedAt = now
                    return [.earcon(.confirm), .askToConfirm]
                }
            }
            if cmd == .cancelAll {
                sensitiveActionPending = false
                confirmArmedAt = nil
            }
            return [.run(cmd)]
        }
    }

    /// Call about once a second. Turns command mode off after a quiet period.
    public mutating func tick(at now: TimeInterval) -> [Action] {
        if mode == .command && now - lastActivity > idleTimeout {
            mode = .off
            return [.setMode(.off), .earcon(.off)]
        }
        return []
    }
}
