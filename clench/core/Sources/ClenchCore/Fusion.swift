import Foundation

public enum Hand: Hashable, Sendable { case left, right, both }

public struct Gesture: Hashable, Sendable {
    public let hand: Hand
    public let count: Int
    public init(_ hand: Hand, _ count: Int) { self.hand = hand; self.count = count }
}

/// Combines the two bands' events into left / right / both gestures.
/// Time is passed in (seconds, any steady clock) so this is easy to test.
public struct GestureFusion {
    public enum Output: Equatable, Sendable {
        case gesture(Gesture)
        /// Both hands moved at the same moment but reported different counts. Do nothing risky.
        case ambiguous
    }

    /// First clenches closer together than this count as the same moment.
    public var bothWindow: TimeInterval
    /// How long to wait for the other band before acting on a single hand.
    public var waitWindow: TimeInterval

    private struct Pending {
        let event: BandEvent
        let received: TimeInterval
        var onset: TimeInterval { received - Double(event.ageMs) / 1000.0 }
    }
    private var left: Pending?
    private var right: Pending?

    public init(bothWindow: TimeInterval = 0.2, waitWindow: TimeInterval = 0.25) {
        self.bothWindow = bothWindow
        self.waitWindow = waitWindow
    }

    public mutating func ingest(_ e: BandEvent, at now: TimeInterval) -> [Output] {
        let mine = Pending(event: e, received: now)
        let other: Pending? = (e.side == .left) ? right : left
        if let other = other, abs(other.onset - mine.onset) <= bothWindow {
            if e.side == .left { right = nil } else { left = nil }
            if other.event.count == e.count { return [.gesture(Gesture(.both, e.count))] }
            return [.ambiguous]
        }
        if e.side == .left { left = mine } else { right = mine }
        return []
    }

    /// Call regularly (every 10-20 ms is plenty) to release single-hand gestures.
    public mutating func poll(at now: TimeInterval) -> [Output] {
        var out: [Output] = []
        if let p = left, now - p.received >= waitWindow {
            out.append(.gesture(Gesture(.left, p.event.count)))
            left = nil
        }
        if let p = right, now - p.received >= waitWindow {
            out.append(.gesture(Gesture(.right, p.event.count)))
            right = nil
        }
        return out
    }
}
