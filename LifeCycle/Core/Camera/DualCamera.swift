@preconcurrency import AVFoundation

/// Front and back cameras running at once (`AVCaptureMultiCamSession`, A12 or newer), each with its own preview
/// layer and photo output. One `capture()` fires both outputs together; the two photos land milliseconds apart.
///
/// Built like Apple's AVMultiCamPiP sample: inputs and outputs are added without automatic connections and wired
/// by hand, and each camera is switched to a multi-cam format no larger than 1920 px wide so the pair fits the
/// hardware budget. All session work runs on `queue`.
final class DualCamera: @unchecked Sendable {
    let backPreview: AVCaptureVideoPreviewLayer
    let frontPreview: AVCaptureVideoPreviewLayer

    private let session = AVCaptureMultiCamSession()
    private let backOutput = AVCapturePhotoOutput()
    private let frontOutput = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "lifecycle.dualcamera")
    private var configured = false

    @MainActor
    init() {
        backPreview = AVCaptureVideoPreviewLayer(sessionWithNoConnection: session)
        frontPreview = AVCaptureVideoPreviewLayer(sessionWithNoConnection: session)
        backPreview.videoGravity = .resizeAspectFill
        frontPreview.videoGravity = .resizeAspectFill
    }

    func start() async throws {
        try await CameraHardware.requestAccess()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    if !self.configured {
                        try self.configure()
                        self.configured = true
                    }
                    if !self.session.isRunning { self.session.startRunning() }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() {
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
    }

    /// Both photos from one tap: (patient = back camera, nurse = front camera), as camera file data (HEIC/JPEG).
    func capture() async throws -> (patient: Data, nurse: Data) {
        async let patient = PhotoCaptureProcessor.capture(backOutput, on: queue)
        async let nurse = PhotoCaptureProcessor.capture(frontOutput, on: queue)
        return try await (patient, nurse)
    }

    // MARK: Configuration (on queue)

    private func configure() throws {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            throw CameraError.unavailable("This iPhone can't use both cameras at once.")
        }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        try addCamera(.back, output: backOutput, preview: backPreview)
        try addCamera(.front, output: frontOutput, preview: frontPreview)
        guard session.hardwareCost <= 1.0 else {
            throw CameraError.unavailable("Both cameras together are too demanding for this iPhone.")
        }
    }

    private func addCamera(_ position: AVCaptureDevice.Position, output: AVCapturePhotoOutput,
                           preview: AVCaptureVideoPreviewLayer) throws {
        guard let device = CameraHardware.device(position) else {
            throw CameraError.unavailable("No \(position == .back ? "rear" : "front") camera.")
        }
        useMultiCamFormat(device)
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.unavailable("Can't add the \(position == .back ? "rear" : "front") camera.") }
        session.addInputWithNoConnections(input)

        guard let port = input.ports(for: .video, sourceDeviceType: device.deviceType, sourceDevicePosition: position).first else {
            throw CameraError.unavailable("Camera has no video port.")
        }

        guard session.canAddOutput(output) else { throw CameraError.unavailable("Can't add a photo output.") }
        session.addOutputWithNoConnections(output)
        let photoConnection = AVCaptureConnection(inputPorts: [port], output: output)
        guard session.canAddConnection(photoConnection) else { throw CameraError.unavailable("Can't connect the photo output.") }
        session.addConnection(photoConnection)
        CameraHardware.setPortrait(photoConnection)
        if let largest = device.activeFormat.supportedMaxPhotoDimensions.last {
            output.maxPhotoDimensions = largest
        }

        let previewConnection = AVCaptureConnection(inputPort: port, videoPreviewLayer: preview)
        guard session.canAddConnection(previewConnection) else { throw CameraError.unavailable("Can't connect the preview.") }
        session.addConnection(previewConnection)
        CameraHardware.setPortrait(previewConnection)
    }

    /// The largest multi-cam-capable format up to 1920 px wide, so two cameras fit the hardware budget.
    private func useMultiCamFormat(_ device: AVCaptureDevice) {
        let candidates = device.formats.filter { format in
            format.isMultiCamSupported && CMVideoFormatDescriptionGetDimensions(format.formatDescription).width <= 1920
        }
        guard let best = candidates.max(by: { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return Int(da.width) * Int(da.height) < Int(db.width) * Int(db.height)
        }) else { return }
        do {
            try device.lockForConfiguration()
            device.activeFormat = best
            device.unlockForConfiguration()
        } catch {
            print("[DualCamera] couldn't set format: \(error)")
        }
    }
}
