@preconcurrency import AVFoundation
import SwiftUI
import UIKit

enum CameraError: Error, LocalizedError, Equatable {
    case denied
    case unavailable(String)
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .denied: "Camera access is off. Turn it on in Settings → Privacy & Security → Camera → LifeCycle."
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

    /// The app is portrait-only: 90° puts both preview and photo upright when the phone is held upright.
    static func setPortrait(_ connection: AVCaptureConnection?) {
        guard let connection, connection.isVideoRotationAngleSupported(90) else { return }
        connection.videoRotationAngle = 90
    }
}

/// One photo capture as async/await. Keeps itself alive until the capture finishes
/// (AVCapturePhotoOutput does not retain its delegate).
final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<Data, Error>?
    private var keepAlive: PhotoCaptureProcessor?

    static func capture(_ output: AVCapturePhotoOutput, on queue: DispatchQueue) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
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
