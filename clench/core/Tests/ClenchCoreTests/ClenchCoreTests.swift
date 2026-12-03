import XCTest
@testable import ClenchCore

final class FusionTests: XCTestCase {
    private func run(_ events: [(BandEvent, TimeInterval)], until end: TimeInterval) -> [GestureFusion.Output] {
        var f = GestureFusion()
        var out: [GestureFusion.Output] = []
        var t = 0.0
        var queue = events.sorted { $0.1 < $1.1 }
        while t <= end {
            while let first = queue.first, first.1 <= t + 1e-9 {
                queue.removeFirst()
                out += f.ingest(first.0, at: first.1)
            }
            out += f.poll(at: t)
            t += 0.01
        }
        return out
    }

    func testSingleHandIsReleasedAfterWaitWindow() {
        let out = run([(BandEvent(side: .left, count: 2, ageMs: 700), 10.0)], until: 11)
        XCTAssertEqual(out, [.gesture(Gesture(.left, 2))])
    }

    func testBothHandsSameMomentSameCount() {
        let out = run([(BandEvent(side: .left, count: 2, ageMs: 700), 10.00),
                       (BandEvent(side: .right, count: 2, ageMs: 740), 10.03)], until: 11)
        XCTAssertEqual(out, [.gesture(Gesture(.both, 2))])
    }

    func testBothHandsDifferentCountsIsAmbiguous() {
        let out = run([(BandEvent(side: .left, count: 2, ageMs: 700), 10.00),
                       (BandEvent(side: .right, count: 1, ageMs: 730), 10.03)], until: 11)
        XCTAssertEqual(out, [.ambiguous])
    }

    func testSeparateMomentsStaySeparate() {
        let out = run([(BandEvent(side: .left, count: 1, ageMs: 500), 10.0),
                       (BandEvent(side: .right, count: 1, ageMs: 500), 11.0)], until: 12)
        XCTAssertEqual(out, [.gesture(Gesture(.left, 1)), .gesture(Gesture(.right, 1))])
    }
}

final class StateMachineTests: XCTestCase {
    func testIgnoredWhileOffThenCommandModeOn() {
        var m = CommandStateMachine()
        XCTAssertEqual(m.handle(Gesture(.right, 1), at: 100), [])
        XCTAssertEqual(m.handle(Gesture(.both, 1), at: 100), [])
        XCTAssertEqual(m.handle(Gesture(.both, 2), at: 100), [.setMode(.command), .earcon(.on)])
        XCTAssertEqual(m.handle(Gesture(.right, 1), at: 101), [.run(.goAhead)])
        XCTAssertEqual(m.handle(Gesture(.left, 3), at: 102), [.run(.saveForLater)])
    }

    func testPauseFreezesAudioFirstAndOnlyUnpauseOrOffAreAccepted() {
        var m = CommandStateMachine()
        _ = m.handle(Gesture(.both, 2), at: 0)
        let acts = m.handle(Gesture(.both, 1), at: 1)
        XCTAssertEqual(acts.first, .pauseAudio)
        XCTAssertEqual(m.mode, .paused)
        XCTAssertEqual(m.handle(Gesture(.right, 1), at: 2), [])
        XCTAssertEqual(m.handle(Gesture(.both, 3), at: 2), [])
        XCTAssertEqual(m.handle(Gesture(.both, 1), at: 3).first, .resumeAudio)
        XCTAssertEqual(m.mode, .command)
    }

    func testIdleTimeout() {
        var m = CommandStateMachine()
        _ = m.handle(Gesture(.both, 2), at: 0)
        XCTAssertEqual(m.tick(at: 29), [])
        XCTAssertEqual(m.tick(at: 31), [.setMode(.off), .earcon(.off)])
    }

    func testSensitiveActionNeedsSecondGoAhead() {
        var m = CommandStateMachine()
        _ = m.handle(Gesture(.both, 2), at: 0)
        m.sensitiveActionPending = true
        XCTAssertEqual(m.handle(Gesture(.right, 1), at: 1), [.earcon(.confirm), .askToConfirm])
        XCTAssertEqual(m.handle(Gesture(.right, 1), at: 3), [.run(.goAhead)])
        m.sensitiveActionPending = true
        _ = m.handle(Gesture(.right, 1), at: 10)
        XCTAssertEqual(m.handle(Gesture(.right, 1), at: 25), [.earcon(.confirm), .askToConfirm])  // expired
        XCTAssertEqual(m.handle(Gesture(.both, 3), at: 26), [.run(.cancelAll)])
        XCTAssertFalse(m.sensitiveActionPending)
    }
}

final class ProtocolTests: XCTestCase {
    func testEventPacket() {
        let e = BandEvent(data: Data([0, 1, 7, 2, 0xE0, 0x04, 0x2C, 0x01]))
        XCTAssertEqual(e?.side, .right)
        XCTAssertEqual(e?.count, 2)
        XCTAssertEqual(e?.ageMs, 1248)
        XCTAssertEqual(e?.peak, 300)
        XCTAssertNil(BandEvent(data: Data([0, 1, 7, 9, 0, 0, 0, 0])))   // count out of range
        XCTAssertNil(BandEvent(data: Data([0, 1])))                      // too short
    }

    func testStatusPacket() {
        let s = BandStatus(data: Data([0, 0, 0x06, 0xFF, 1, 25, 0, 4, 0]))
        XCTAssertEqual(s?.side, .left)
        XCTAssertEqual(s?.calibrated, true)
        XCTAssertEqual(s?.sensorOK, true)
        XCTAssertNil(s?.batteryPercent)
        XCTAssertEqual(s?.onThreshold, 25)
    }

    func testSignalPacket() {
        let p = SignalPacket(data: Data([1, 0, 2, 1, 0x00, 0x08, 0x01, 0x08]))
        XCTAssertEqual(p?.seq, 1)
        XCTAssertEqual(p?.insideClench, true)
        XCTAssertEqual(p?.samples, [2048, 2049])
    }
}

final class SignalBufferTests: XCTestCase {
    func testKeepsOnlyTheWindowAndCountsDroppedPackets() {
        var b = SignalBuffer(sampleRate: 500, seconds: 1)   // 500 samples
        func packet(_ seq: UInt16, _ v: UInt16) -> SignalPacket {
            var d = Data([UInt8(seq & 0xFF), UInt8(seq >> 8), 20, 0])
            for _ in 0..<20 { d.append(contentsOf: [UInt8(v & 0xFF), UInt8(v >> 8)]) }
            return SignalPacket(data: d)!
        }
        for s in 0..<40 { b.append(packet(UInt16(s), 2048)) }   // 800 samples pushed
        b.append(packet(42, 2048))                               // sequence 41 never arrived
        XCTAssertEqual(b.raw.count, 500)
        XCTAssertEqual(b.envelope.count, 500)
        XCTAssertEqual(b.droppedPackets, 1)
        XCTAssertEqual(b.packets, 41)
        XCTAssertEqual(b.time(ofIndex: 499), 0, accuracy: 1e-9)
        XCTAssertLessThan(abs(b.raw.last!), 1)                  // flat signal centres on zero
    }
}
