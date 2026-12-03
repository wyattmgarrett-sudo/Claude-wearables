import AVFoundation
import UIKit

/// iPhone microphone, used in "iPhone" mode and as a fallback.
final class PhoneMic {
    private let engine = AVAudioEngine()
    private(set) var isRunning = false

    static func requestPermission() async -> Bool {
        await withCheckedContinuation { cont in
            AVAudioApplication.requestRecordPermission { cont.resume(returning: $0) }
        }
    }

    /// `onBuffer` is called on a real-time audio thread, not the main thread.
    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        guard !isRunning else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            onBuffer(buffer)
        }
        engine.prepare()
        try engine.start()
        isRunning = true
    }

    func stop() {
        guard isRunning else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRunning = false
    }
}

/// iPhone rear camera, used in "iPhone" mode so the whole pipeline can be
/// tested before the neckband exists.
final class PhoneCamera: NSObject {
    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "phone-camera")
    private var configured = false
    private var delegates: [PhotoDelegate] = []

    static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .video)
    }

    func capture() async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            queue.async {
                do {
                    try self.configureIfNeeded()
                    if !self.session.isRunning {
                        self.session.startRunning()
                        Thread.sleep(forTimeInterval: 0.6)  // let exposure settle
                    }
                    let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                    let delegate = PhotoDelegate { [weak self] result in
                        cont.resume(with: result)
                        self?.queue.async {
                            self?.delegates.removeAll { $0.done }
                            self?.session.stopRunning()  // save battery between photos
                        }
                    }
                    self.delegates.append(delegate)
                    self.output.capturePhoto(with: settings, delegate: delegate)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    private func configureIfNeeded() throws {
        guard !configured else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw NSError(domain: "PhoneCamera", code: 1, userInfo: [NSLocalizedDescriptionKey: "No camera"])
        }
        let input = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddInput(input) { session.addInput(input) }
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        configured = true
    }

    private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
        let completion: (Result<Data, Error>) -> Void
        var done = false
        init(completion: @escaping (Result<Data, Error>) -> Void) { self.completion = completion }

        func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
            done = true
            if let error { completion(.failure(error)); return }
            guard let data = photo.fileDataRepresentation() else {
                completion(.failure(NSError(domain: "PhoneCamera", code: 2,
                                            userInfo: [NSLocalizedDescriptionKey: "Empty photo"])))
                return
            }
            completion(.success(data))
        }
    }
}

enum ImageUtil {
    /// Shrink and re-encode a photo before sending it to Claude: smaller
    /// images upload faster and cost fewer tokens, and 1280 px is plenty to
    /// read labels and recognize objects.
    static func prepareForClaude(_ data: Data, maxSide: CGFloat = 1280) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}
