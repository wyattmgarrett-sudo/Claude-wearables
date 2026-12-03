// Mirrors ../../firmware/src/protocol.h and ../../docs/BAND_PROTOCOL.md.
// Change all three together.
import Foundation

public enum BandUUID {
    public static let service = "6E7B1001-4A2C-4D1E-9C3B-2F1A5D8E7C10"
    public static let event = "6E7B1002-4A2C-4D1E-9C3B-2F1A5D8E7C10"
    public static let signal = "6E7B1003-4A2C-4D1E-9C3B-2F1A5D8E7C10"
    public static let control = "6E7B1004-4A2C-4D1E-9C3B-2F1A5D8E7C10"
    public static let status = "6E7B1005-4A2C-4D1E-9C3B-2F1A5D8E7C10"
}

public enum Side: UInt8, Sendable {
    case left = 0
    case right = 1
}

public enum BuzzPattern: UInt8, Sendable {
    case tick = 0, on, off, paused, error
}

/// Builds the bytes the hub writes to a band's Control characteristic.
public enum BandControl {
    public static func stream(_ on: Bool) -> Data { Data([0x01, on ? 1 : 0]) }
    public static let calibrateRest = Data([0x02])
    public static let calibrateLight = Data([0x03])
    public static let clearCalibration = Data([0x04])
    public static func buzz(_ p: BuzzPattern) -> Data { Data([0x05, p.rawValue]) }
    public static func led(_ on: Bool) -> Data { Data([0x06, on ? 1 : 0]) }
    public static let ping = Data([0x07])
    public static func setTiming(groupMs: UInt16, minMs: UInt16) -> Data {
        Data([0x08, UInt8(groupMs & 0xFF), UInt8(groupMs >> 8), UInt8(minMs & 0xFF), UInt8(minMs >> 8)])
    }
}

/// One group of 1-3 clenches reported by a band.
public struct BandEvent: Equatable, Sendable {
    public let side: Side
    public let seq: UInt8
    public let count: Int
    /// Milliseconds from the group's first clench to the moment the band sent this.
    public let ageMs: Int
    public let peak: Int

    public init(side: Side, seq: UInt8 = 0, count: Int, ageMs: Int, peak: Int = 0) {
        self.side = side
        self.seq = seq
        self.count = count
        self.ageMs = ageMs
        self.peak = peak
    }

    /// Parses the 8-byte Event packet. Returns nil for anything malformed.
    public init?(data: Data) {
        let b = [UInt8](data)
        guard b.count >= 8, b[0] == 0, let s = Side(rawValue: b[1]) else { return nil }
        let c = Int(b[3])
        guard c >= 1 && c <= 3 else { return nil }
        self.side = s
        self.seq = b[2]
        self.count = c
        self.ageMs = Int(b[4]) | (Int(b[5]) << 8)
        self.peak = Int(b[6]) | (Int(b[7]) << 8)
    }
}

public struct BandStatus: Equatable, Sendable {
    public let side: Side
    public let streaming: Bool
    public let calibrated: Bool
    public let sensorOK: Bool
    public let calibrating: Bool
    public let batteryPercent: Int?   // nil = unknown (v0 hardware has no battery sensing)
    public let firmware: Int
    public let onThreshold: Int
    public let restLevel: Int

    public init?(data: Data) {
        let b = [UInt8](data)
        guard b.count >= 9, b[0] == 0, let s = Side(rawValue: b[1]) else { return nil }
        side = s
        streaming = b[2] & 0x01 != 0
        calibrated = b[2] & 0x02 != 0
        sensorOK = b[2] & 0x04 != 0
        calibrating = b[2] & 0x08 != 0
        batteryPercent = b[3] == 0xFF ? nil : Int(b[3])
        firmware = Int(b[4])
        onThreshold = Int(b[5]) | (Int(b[6]) << 8)
        restLevel = Int(b[7]) | (Int(b[8]) << 8)
    }
}

/// A batch of raw samples from the Signal characteristic (debug / tuning stream).
public struct SignalPacket: Equatable, Sendable {
    public let seq: UInt16
    public let insideClench: Bool
    public let samples: [UInt16]

    public init?(data: Data) {
        let b = [UInt8](data)
        guard b.count >= 4 else { return nil }
        let n = Int(b[2])
        guard b.count >= 4 + 2 * n else { return nil }
        seq = UInt16(b[0]) | (UInt16(b[1]) << 8)
        insideClench = b[3] & 0x01 != 0
        var out: [UInt16] = []
        for i in 0..<n { out.append(UInt16(b[4 + 2 * i]) | (UInt16(b[5 + 2 * i]) << 8)) }
        samples = out
    }
}
