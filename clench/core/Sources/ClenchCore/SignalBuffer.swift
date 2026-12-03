import Foundation

/// Rolling window of one band's raw signal plus its smoothed envelope, for live charts.
/// Same filter settings as the firmware detector (DC tracker 1 s, envelope 60 ms) so the chart
/// shows what the band "sees". Not thread safe: call from one queue (the main actor in a UI).
public struct SignalBuffer {
    public let sampleRate: Double
    public let capacity: Int
    public private(set) var raw: [Float] = []        // centered on the resting level
    public private(set) var envelope: [Float] = []
    public private(set) var droppedPackets = 0
    public private(set) var packets = 0
    public private(set) var insideClench = false

    private var dc: Float?
    private var env: Float = 0
    private let aDc: Float
    private let aEnv: Float
    private var lastSeq: UInt16?

    public init(sampleRate: Double = 500, seconds: Double = 5) {
        self.sampleRate = sampleRate
        self.capacity = Int(sampleRate * seconds)
        self.aDc = Float(1 - exp(-1.0 / (1.0 * sampleRate)))
        self.aEnv = Float(1 - exp(-1.0 / (0.060 * sampleRate)))
        raw.reserveCapacity(capacity + 64)
        envelope.reserveCapacity(capacity + 64)
    }

    public mutating func append(_ packet: SignalPacket) {
        packets += 1
        if let last = lastSeq {
            let gap = Int(packet.seq &- last &- 1)
            droppedPackets += gap
        }
        lastSeq = packet.seq
        insideClench = packet.insideClench
        for s in packet.samples { push(Float(s)) }
        if raw.count > capacity {
            let extra = raw.count - capacity
            raw.removeFirst(extra)
            envelope.removeFirst(extra)
        }
    }

    private mutating func push(_ x: Float) {
        if dc == nil { dc = x }
        dc! += aDc * (x - dc!)
        env += aEnv * (abs(x - dc!) - env)
        raw.append(x - dc!)
        envelope.append(env)
    }

    /// Time in seconds of sample index `i` relative to "now" (0 = newest, negative = older).
    public func time(ofIndex i: Int) -> Double { -Double(raw.count - 1 - i) / sampleRate }
}
