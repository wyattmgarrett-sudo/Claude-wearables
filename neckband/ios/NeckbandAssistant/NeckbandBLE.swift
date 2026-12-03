import AVFoundation
import CoreBluetooth

/// Talks to the neckband over Bluetooth Low Energy: finds it, connects,
/// streams its mic audio, and requests photos. Also tracks diagnostics
/// (packets, drops, photo transfer speed) for bench testing.
@MainActor
final class NeckbandBLE: NSObject, ObservableObject {
    enum ConnectionState: String {
        case bluetoothOff = "Bluetooth off"
        case idle = "Not connected"
        case scanning = "Searching…"
        case connecting = "Connecting…"
        case connected = "Connected"
    }

    @Published private(set) var state: ConnectionState = .idle
    @Published private(set) var deviceName: String?
    @Published private(set) var mtu = 0
    @Published private(set) var cameraOK = false
    @Published private(set) var micOK = false
    @Published private(set) var battery: Int?
    @Published private(set) var audioPackets = 0
    @Published private(set) var droppedAudioPackets = 0
    @Published private(set) var lastPhotoInfo: String?

    /// Decoded audio from the neckband mic (16 kHz mono float).
    var onAudio: ((AVAudioPCMBuffer) -> Void)?
    /// Button presses on the neckband.
    var onEvent: ((NeckbandProtocol.Event) -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var controlChar: CBCharacteristic?
    private var wantConnection = false
    private var lastAudioSeq: Int?
    private var assembler = PhotoAssembler()
    private var photoContinuation: CheckedContinuation<Data, Error>?
    private var photoStartedAt = Date()
    private let audioFormat = AVAudioFormat(standardFormatWithSampleRate: NeckbandProtocol.audioSampleRate, channels: 1)!

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    var isConnected: Bool { state == .connected && controlChar != nil }

    func connect() {
        wantConnection = true
        guard central.state == .poweredOn else { return }
        if let p = peripheral, p.state == .connected { return }
        // Reconnect to a known neckband if iOS already has it connected.
        if let known = central.retrieveConnectedPeripherals(withServices: [NeckbandProtocol.service]).first {
            attach(known)
            return
        }
        state = .scanning
        central.scanForPeripherals(withServices: [NeckbandProtocol.service], options: nil)
    }

    func disconnect() {
        wantConnection = false
        central.stopScan()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        state = .idle
    }

    func startAudio() {
        lastAudioSeq = nil
        send(.audioStart)
    }

    func stopAudio() { send(.audioStop) }

    func ping() { send(.ping) }

    /// Ask the neckband for a photo and wait for the whole JPEG to arrive.
    func capturePhoto(sizeCode: Int) async throws -> Data {
        guard isConnected else { throw Self.error("Neckband isn't connected") }
        if let pending = photoContinuation {
            photoContinuation = nil
            pending.resume(throwing: Self.error("Superseded by a newer photo request"))
        }
        assembler.reset()
        photoStartedAt = Date()
        return try await withCheckedThrowingContinuation { cont in
            photoContinuation = cont
            send(.capturePhoto, payload: [UInt8(clamping: sizeCode)])
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                if let c = self.photoContinuation {
                    self.photoContinuation = nil
                    c.resume(throwing: Self.error("Timed out waiting for the photo"))
                }
            }
        }
    }

    private func send(_ command: NeckbandProtocol.Command, payload: [UInt8] = []) {
        guard let p = peripheral, let c = controlChar else { return }
        p.writeValue(Data([command.rawValue] + payload), for: c, type: .withResponse)
    }

    private func attach(_ p: CBPeripheral) {
        central.stopScan()
        peripheral = p
        p.delegate = self
        deviceName = p.name
        state = .connecting
        central.connect(p, options: nil)
    }

    private static func error(_ message: String) -> NSError {
        NSError(domain: "Neckband", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - Incoming data

    private func handleAudio(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count > 2 else { return }
        let seq = Int(bytes[0]) | Int(bytes[1]) << 8
        if let last = lastAudioSeq {
            let gap = (seq - last - 1 + 65_536) % 65_536
            if gap > 0 && gap < 1000 { droppedAudioPackets += gap }
        }
        lastAudioSeq = seq
        audioPackets += 1

        let count = bytes.count - 2
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: AVAudioFrameCount(count)),
              let out = buffer.floatChannelData?[0] else { return }
        for i in 0..<count {
            out[i] = Float(MuLaw.table[Int(bytes[i + 2])]) / 32768
        }
        buffer.frameLength = AVAudioFrameCount(count)
        onAudio?(buffer)
    }

    private func handlePhoto(_ data: Data) {
        switch assembler.ingest(data) {
        case .incomplete:
            break
        case .complete(let jpeg):
            let secs = Date().timeIntervalSince(photoStartedAt)
            lastPhotoInfo = String(format: "%.0f KB in %.1f s (%.0f KB/s)",
                                   Double(jpeg.count) / 1024, secs, Double(jpeg.count) / 1024 / max(secs, 0.01))
            photoContinuation?.resume(returning: jpeg)
            photoContinuation = nil
        case .failed(let reason):
            lastPhotoInfo = reason
            photoContinuation?.resume(throwing: Self.error(reason))
            photoContinuation = nil
        }
    }

    private func handleStatus(_ data: Data) {
        let b = [UInt8](data)
        guard b.count >= 4 else { return }
        cameraOK = b[1] & 0x02 != 0
        micOK = b[1] & 0x04 != 0
        battery = b[2] == 0xFF ? nil : Int(b[2])
        if let event = NeckbandProtocol.Event(rawValue: b[3]), event != .none {
            onEvent?(event)
        }
    }
}

// MARK: - CoreBluetooth delegates (delivered on the main queue)

extension NeckbandBLE: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn {
                state = .idle
                if wantConnection { connect() }
            } else {
                state = .bluetoothOff
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated { attach(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.discoverServices([NeckbandProtocol.service])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            state = .idle
            if wantConnection { connect() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            controlChar = nil
            state = .idle
            if let c = photoContinuation {
                photoContinuation = nil
                c.resume(throwing: Self.error("Neckband disconnected"))
            }
            // Auto-reconnect when it comes back in range.
            if wantConnection { central.connect(peripheral, options: nil); state = .connecting }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let service = peripheral.services?.first(where: { $0.uuid == NeckbandProtocol.service }) else { return }
            peripheral.discoverCharacteristics(
                [NeckbandProtocol.control, NeckbandProtocol.photo, NeckbandProtocol.audio, NeckbandProtocol.status],
                for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for c in service.characteristics ?? [] {
                switch c.uuid {
                case NeckbandProtocol.control:
                    controlChar = c
                case NeckbandProtocol.photo, NeckbandProtocol.audio:
                    peripheral.setNotifyValue(true, for: c)
                case NeckbandProtocol.status:
                    peripheral.setNotifyValue(true, for: c)
                    peripheral.readValue(for: c)
                default:
                    break
                }
            }
            mtu = peripheral.maximumWriteValueLength(for: .withoutResponse) + 3
            state = .connected
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let data = characteristic.value else { return }
            switch characteristic.uuid {
            case NeckbandProtocol.audio: handleAudio(data)
            case NeckbandProtocol.photo: handlePhoto(data)
            case NeckbandProtocol.status: handleStatus(data)
            default: break
            }
        }
    }
}
