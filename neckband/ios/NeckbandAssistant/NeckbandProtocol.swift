import CoreBluetooth

/// Mirror of firmware/src/protocol.h and docs/BLE_PROTOCOL.md.
enum NeckbandProtocol {
    static let service = CBUUID(string: "6E7B0001-4A2C-4D1E-9C3B-2F1A5D8E7C10")
    static let control = CBUUID(string: "6E7B0002-4A2C-4D1E-9C3B-2F1A5D8E7C10")
    static let photo   = CBUUID(string: "6E7B0003-4A2C-4D1E-9C3B-2F1A5D8E7C10")
    static let audio   = CBUUID(string: "6E7B0004-4A2C-4D1E-9C3B-2F1A5D8E7C10")
    static let status  = CBUUID(string: "6E7B0005-4A2C-4D1E-9C3B-2F1A5D8E7C10")

    enum Command: UInt8 {
        case capturePhoto = 0x01
        case audioStart = 0x02
        case audioStop = 0x03
        case setLED = 0x04
        case ping = 0x05
    }

    enum PhotoFlag {
        static let start: UInt8 = 0x01
        static let end: UInt8 = 0x02
        static let error: UInt8 = 0x80
    }

    enum Event: UInt8 {
        case none = 0
        case buttonShort = 1
        case buttonLong = 2
    }

    static let audioSampleRate: Double = 16_000

    static let photoSizes = ["320×240", "640×480", "800×600", "1024×768", "1280×720", "1600×1200"]
}

/// G.711 µ-law decode (matches firmware/src/ulaw.h).
enum MuLaw {
    static let table: [Int16] = (0...255).map { decode(UInt8($0)) }

    static func decode(_ value: UInt8) -> Int16 {
        let u = ~value
        let sign = u & 0x80
        let exponent = Int((u >> 4) & 0x07)
        let mantissa = Int(u & 0x0F)
        let sample = (((mantissa << 3) + 0x84) << exponent) - 0x84
        return Int16(sign != 0 ? -sample : sample)
    }
}

/// Reassembles a chunked JPEG from Photo notifications.
struct PhotoAssembler {
    enum Outcome {
        case incomplete
        case complete(Data)
        case failed(String)
    }

    private var buffer = Data()
    private var expectedLength = 0
    private var nextSeq = 0
    private var active = false

    mutating func reset() {
        buffer = Data(); expectedLength = 0; nextSeq = 0; active = false
    }

    mutating func ingest(_ packet: Data) -> Outcome {
        let bytes = [UInt8](packet)
        guard bytes.count >= 3 else { return .incomplete }
        let flags = bytes[0]
        let seq = Int(bytes[1]) | Int(bytes[2]) << 8
        var payload = bytes[3...]

        if flags & PhotoProtocolFlags.error != 0 {
            reset()
            let code = payload.first ?? 0
            return .failed(code == 1 ? "Neckband camera not ready" : "Neckband photo capture failed (code \(code))")
        }
        if flags & PhotoProtocolFlags.start != 0 {
            guard payload.count >= 4 else { reset(); return .failed("Bad photo header") }
            let p = Array(payload.prefix(4))
            expectedLength = Int(p[0]) | Int(p[1]) << 8 | Int(p[2]) << 16 | Int(p[3]) << 24
            payload = payload.dropFirst(4)
            buffer = Data(capacity: expectedLength)
            nextSeq = 0
            active = true
        }
        guard active else { return .incomplete }
        guard seq == nextSeq else {
            reset()
            return .failed("Photo packet lost (expected \(nextSeq), got \(seq)). Try again.")
        }
        nextSeq += 1
        buffer.append(contentsOf: payload)

        if flags & PhotoProtocolFlags.end != 0 {
            let data = buffer
            let ok = data.count == expectedLength
            reset()
            return ok ? .complete(data) : .failed("Photo size mismatch (\(data.count) of \(expectedLength) bytes)")
        }
        return .incomplete
    }
}

private typealias PhotoProtocolFlags = NeckbandProtocol.PhotoFlag
