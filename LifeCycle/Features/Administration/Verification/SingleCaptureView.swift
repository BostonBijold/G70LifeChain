import AVFoundation
import SwiftUI
import UIKit

/// Full-screen capture of one reference photo (patient on the rear camera, nurse on the front camera),
/// reviewed with a face check before use. Simulated where there is no camera.
struct SingleCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let position: AVCaptureDevice.Position
    let onUse: (Data) -> Void

    private enum Stage: Equatable { case starting, live, capturing, review(Data, faces: Int?), failed(String) }

    @State private var camera: SingleCamera?
    @State private var simulated = false
    @State private var stage: Stage = .starting

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch stage {
            case .review(let photo, let faces):
                review(photo, faces: faces)
            case .failed(let message):
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill").font(.largeTitle)
                    Text(message).multilineTextAlignment(.center)
                    Button("Close") { dismiss() }.buttonStyle(.borderedProminent)
                }
                .padding()
            default:
                live
            }
        }
        .foregroundStyle(.white)
        .statusBarHidden()
        .task { await start() }
        .onDisappear { camera?.stop() }
    }

    private var live: some View {
        ZStack {
            Group {
                if let camera {
                    CameraLayerView(hostedLayer: camera.preview)
                } else if simulated {
                    SimulatedPreview(title: title, systemImage: position == .front ? "person.crop.circle" : "person.fill",
                                     color: position == .front ? .systemIndigo : .systemTeal)
                } else {
                    Color.black
                }
            }
            .ignoresSafeArea()
            VStack {
                HStack {
                    Button("Cancel") { dismiss() }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                }
                .padding()
                Spacer()
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                Button {
                    Task { await capture() }
                } label: {
                    ZStack {
                        Circle().stroke(.white, lineWidth: 4).frame(width: 76, height: 76)
                        Circle().fill(.white).frame(width: 62, height: 62)
                        if stage == .capturing { ProgressView().tint(.black) }
                    }
                }
                .disabled(stage != .live)
                .accessibilityLabel("Take photo")
                .padding(.vertical, 24)
            }
        }
    }

    private func review(_ photo: Data, faces: Int?) -> some View {
        let ok = simulated || (faces ?? 0) >= 1
        return VStack(spacing: 16) {
            Image(uiImage: UIImage(data: photo) ?? UIImage())
                .resizable().scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 18))
            Group {
                if simulated {
                    Label("Simulated photo: no face check", systemImage: "info.circle")
                } else if ok {
                    Label("Face found", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.Palette.success)
                } else {
                    Label("No face found. Retake with the face clearly in frame.", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.Palette.warning)
                }
            }
            .font(.subheadline)
            HStack(spacing: 12) {
                Button { stage = .live } label: { Text("Retake").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.bordered)
                Button {
                    onUse(photo)
                    dismiss()
                } label: { Text("Use photo").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.borderedProminent)
                    .disabled(!ok)
            }
        }
        .padding()
        .tint(.white)
    }

    private func start() async {
        guard camera == nil, !simulated else { return }
        if CameraHardware.isSimulated {
            simulated = true
            stage = .live
            return
        }
        let camera = SingleCamera()
        do {
            try await camera.start(position)
            self.camera = camera
            stage = .live
        } catch {
            stage = .failed((error as? CameraError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func capture() async {
        stage = .capturing
        if simulated {
            let data = PhotoProcessing.placeholder(title: title, systemImage: position == .front ? "person.crop.circle" : "person.fill",
                                                   color: position == .front ? .systemIndigo : .systemTeal)
            stage = .review(data, faces: nil)
            return
        }
        do {
            guard let raw = try await camera?.capture(), let photo = PhotoProcessing.prepare(raw) else {
                stage = .failed("Couldn't read the photo. Try again.")
                return
            }
            stage = .review(photo, faces: await PhotoProcessing.faceCount(in: photo))
        } catch {
            stage = .failed((error as? CameraError)?.errorDescription ?? error.localizedDescription)
        }
    }
}
