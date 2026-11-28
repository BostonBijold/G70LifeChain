@preconcurrency import AVFoundation
import SwiftUI
import UIKit

enum CameraError: Error, LocalizedError, Equatable {
    case denied
    case unavailable(String)
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .denied: "Camera access is off. Turn it on in Settings → Privacy & Security → Camera → LifeChain."
        case .unavailable(let m): m
        case .captureFailed(let m): "Couldn't take the photo: \(m)"
        }
    }
}

enum CameraHardware {
    /// No camera at all (the simulator): screens use the simulated camera instead.
    static var isSimulated: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) == nil
    }

    /// Front and back at the same time (A12 or newer).
    static var supportsDualCapture: Bool {
        AVCaptureMultiCamSession.isMultiCamSupported
    }

    static func requestAccess() async throws {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { return }
            throw CameraError.denied
        default:
            throw CameraError.denied
        }
    }

    static func device(_ position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

}

/// Keeps one camera's preview upright and gives the angle for an upright photo, using the system's
/// `RotationCoordinator`. Needed because cameras are not all mounted alike: a fixed 90° is right for the rear
/// camera but leaves some front cameras (e.g. the square Center Stage sensor on iPhone 17) sideways.
@MainActor
final class CameraRotation {
    private let coordinator: AVCaptureDevice.RotationCoordinator
    private var observation: NSKeyValueObservation?

    init(device: AVCaptureDevice, previewLayer: AVCaptureVideoPreviewLayer) {
        coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        let apply: @MainActor (CGFloat) -> Void = { [weak previewLayer] angle in
            guard let connection = previewLayer?.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
        apply(coordinator.videoRotationAngleForHorizonLevelPreview)
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { _, change in
            guard let angle = change.newValue else { return }
            Task { @MainActor in apply(angle) }
        }
    }

    /// Angle that makes the photo level with the horizon for how the phone is held right now.
    var captureAngle: CGFloat { coordinator.videoRotationAngleForHorizonLevelCapture }
}

/// One photo capture as async/await. Keeps itself alive until the capture finishes
/// (AVCapturePhotoOutput does not retain its delegate).
final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<Data, Error>?
    private var keepAlive: PhotoCaptureProcessor?

    /// `rotation`: from `CameraRotation.captureAngle`, so the photo is stored upright.
    static func capture(_ output: AVCapturePhotoOutput, on queue: DispatchQueue, rotation: CGFloat) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(rotation) {
                    connection.videoRotationAngle = rotation
                }
                let processor = PhotoCaptureProcessor(continuation)
                let settings = AVCapturePhotoSettings()
                settings.maxPhotoDimensions = output.maxPhotoDimensions
                if output.supportedFlashModes.contains(.off) { settings.flashMode = .off }
                output.capturePhoto(with: settings, delegate: processor)
            }
        }
    }

    private init(_ continuation: CheckedContinuation<Data, Error>) {
        self.continuation = continuation
        super.init()
        keepAlive = self
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            finish(.failure(CameraError.captureFailed(error.localizedDescription)))
        } else if let data = photo.fileDataRepresentation() {
            finish(.success(data))
        } else {
            finish(.failure(CameraError.captureFailed("no image data")))
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let error { finish(.failure(CameraError.captureFailed(error.localizedDescription))) }
        keepAlive = nil
    }

    private func finish(_ result: Result<Data, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }
}

/// Hosts a camera preview layer (or any CALayer) in SwiftUI, sized to the view.
struct CameraLayerView: UIViewRepresentable {
    let hostedLayer: CALayer

    func makeUIView(context: Context) -> LayerHostView {
        let view = LayerHostView()
        view.hosted = hostedLayer
        return view
    }

    func updateUIView(_ view: LayerHostView, context: Context) {
        if view.hosted !== hostedLayer { view.hosted = hostedLayer }
    }

    final class LayerHostView: UIView {
        var hosted: CALayer? {
            didSet {
                oldValue?.removeFromSuperlayer()
                if let hosted { layer.addSublayer(hosted) }
                setNeedsLayout()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hosted?.frame = bounds
            CATransaction.commit()
        }
    }
}
