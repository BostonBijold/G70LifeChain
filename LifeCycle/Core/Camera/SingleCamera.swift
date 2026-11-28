@preconcurrency import AVFoundation

/// One camera at a time, switchable between rear and front. Used for reference photos and as the fallback on
/// iPhones that can't run both cameras together (patient photo, then nurse photo). All session work runs on `queue`.
final class SingleCamera: @unchecked Sendable {
    let preview: AVCaptureVideoPreviewLayer

    private let session = AVCaptureSession()
    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "lifecycle.singlecamera")
    private var input: AVCaptureDeviceInput?
    @MainActor private var rotation: CameraRotation?

    @MainActor
    init() {
        preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
    }

    func start(_ position: AVCaptureDevice.Position) async throws {
        try await CameraHardware.requestAccess()
        try await onQueue {
            try self.use(position)
            if !self.session.isRunning { self.session.startRunning() }
        }
        await attachRotation(position)
    }

    /// Switches cameras while running.
    func switchTo(_ position: AVCaptureDevice.Position) async throws {
        try await onQueue { try self.use(position) }
        await attachRotation(position)
    }

    /// A new coordinator per camera: front and back can need different angles.
    @MainActor private func attachRotation(_ position: AVCaptureDevice.Position) {
        guard let device = CameraHardware.device(position) else { return }
        rotation = CameraRotation(device: device, previewLayer: preview)
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    @MainActor
    func capture() async throws -> Data {
        try await PhotoCaptureProcessor.capture(output, on: queue, rotation: rotation?.captureAngle ?? 90)
    }

    // MARK: On queue

    private func use(_ position: AVCaptureDevice.Position) throws {
        if input?.device.position == position { return }
        guard let device = CameraHardware.device(position) else {
            throw CameraError.unavailable("No \(position == .back ? "rear" : "front") camera.")
        }
        let newInput = try AVCaptureDeviceInput(device: device)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        if let input { session.removeInput(input) }
        guard session.canAddInput(newInput) else {
            if let input { session.addInput(input) }
            throw CameraError.unavailable("Can't use the \(position == .back ? "rear" : "front") camera.")
        }
        session.addInput(newInput)
        input = newInput
        if !session.outputs.contains(output) {
            guard session.canAddOutput(output) else { throw CameraError.unavailable("Can't add a photo output.") }
            session.addOutput(output)
        }
        if let largest = device.activeFormat.supportedMaxPhotoDimensions.last {
            output.maxPhotoDimensions = largest
        }
    }

    private func onQueue(_ work: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try work()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
