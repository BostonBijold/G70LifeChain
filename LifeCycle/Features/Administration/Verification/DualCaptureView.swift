import SwiftUI
import UIKit

/// Full-screen verification capture: the patient on the rear camera (large) and the nurse on the front camera
/// (small, top right), both from one tap. Falls back to two photos in sequence on iPhones without dual capture,
/// and to a simulated camera where there is no camera (simulator, UI tests). Photos are reviewed, with a check
/// that each has a face, before they can be used.
struct DualCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    let patientName: String
    /// Called with (patient JPEG, nurse JPEG, simulated) when the nurse taps "Use photos".
    let onUse: (Data, Data, Bool) -> Void

    private enum Mode { case dual(DualCamera), sequential(SingleCamera), simulated }
    private enum Stage: Equatable {
        case starting, live, capturing
        case review(patient: Data, nurse: Data, patientFaces: Int?, nurseFaces: Int?)
        case failed(String)
    }

    @State private var mode: Mode?
    @State private var stage: Stage = .starting
    /// Sequential mode: the patient photo, while the front camera takes the nurse photo.
    @State private var sequentialPatient: Data?

    private var isSimulated: Bool { if case .simulated = mode { true } else { false } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch stage {
            case .review(let patient, let nurse, let pf, let nf):
                review(patient: patient, nurse: nurse, patientFaces: pf, nurseFaces: nf)
            case .failed(let message):
                failure(message)
            default:
                live
            }
        }
        .statusBarHidden()
        .task { await start() }
        .onDisappear { stopCamera() }
    }

    // MARK: Live

    private var live: some View {
        ZStack {
            mainPreview.ignoresSafeArea()
            VStack {
                HStack(alignment: .top) {
                    Button("Cancel") { dismiss() }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                    Spacer()
                    insetPreview
                }
                .padding()
                Spacer()
                Text(instruction)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                shutter.padding(.vertical, 24)
            }
            .foregroundStyle(.white)
        }
    }

    @ViewBuilder private var mainPreview: some View {
        switch mode {
        case .dual(let camera): CameraLayerView(hostedLayer: camera.backPreview)
        case .sequential(let camera): CameraLayerView(hostedLayer: camera.preview)
        case .simulated: SimulatedPreview(title: "Patient", systemImage: "person.fill", color: .systemTeal)
        case nil: Color.black
        }
    }

    @ViewBuilder private var insetPreview: some View {
        let inset: AnyView? = switch mode {
        case .dual(let camera): AnyView(CameraLayerView(hostedLayer: camera.frontPreview))
        case .simulated: AnyView(SimulatedPreview(title: "", systemImage: "person.crop.circle", color: .systemIndigo))
        case .sequential where sequentialPatient != nil:
            AnyView(Image(uiImage: UIImage(data: sequentialPatient!) ?? UIImage()).resizable().scaledToFill())
        default: nil
        }
        if let inset {
            inset
                .frame(width: 110, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 2))
                .overlay(alignment: .bottom) {
                    Text(sequentialPatient != nil ? "Patient" : "You").font(.caption2.bold()).padding(4)
                }
                .shadow(radius: 6)
        }
    }

    private var instruction: String {
        switch mode {
        case .sequential: sequentialPatient == nil ? "Step 1 of 2: photo of \(patientName)" : "Step 2 of 2: your photo"
        case .simulated: "Simulated camera: no camera on this device"
        default: "\(patientName) in the frame, your face in the corner"
        }
    }

    private var shutter: some View {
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
        .accessibilityLabel(sequentialPatient == nil ? "Take photos" : "Take your photo")
    }

    // MARK: Review

    private func review(patient: Data, nurse: Data, patientFaces: Int?, nurseFaces: Int?) -> some View {
        let ok = isSimulated || ((patientFaces ?? 0) >= 1 && (nurseFaces ?? 0) >= 1)
        return VStack(spacing: 16) {
            ZStack(alignment: .topTrailing) {
                Image(uiImage: UIImage(data: patient) ?? UIImage())
                    .resizable().scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                Image(uiImage: UIImage(data: nurse) ?? UIImage())
                    .resizable().scaledToFill()
                    .frame(width: 110, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white, lineWidth: 2))
                    .padding(12)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Patient and nurse photos")

            VStack(alignment: .leading, spacing: 6) {
                if isSimulated {
                    Label("Simulated photos: no face check", systemImage: "info.circle")
                } else {
                    faceRow("Patient", count: patientFaces)
                    faceRow("You", count: nurseFaces)
                }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 12) {
                Button {
                    Task { await retake() }
                } label: {
                    Text("Retake").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Button {
                    onUse(patient, nurse, isSimulated)
                    dismiss()
                } label: {
                    Text("Use photos").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!ok)
            }
        }
        .padding()
        .foregroundStyle(.white)
        .tint(.white)
    }

    private func faceRow(_ who: String, count: Int?) -> some View {
        let found = (count ?? 0) >= 1
        return Label(found ? "\(who): face found" : "\(who): no face found. Retake with the face clearly in frame.",
                     systemImage: found ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(found ? Theme.Palette.success : Theme.Palette.warning)
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.fill").font(.largeTitle)
            Text(message).multilineTextAlignment(.center)
            Button("Close") { dismiss() }.buttonStyle(.borderedProminent)
        }
        .padding()
        .foregroundStyle(.white)
    }

    // MARK: Actions

    private func start() async {
        guard mode == nil else { return }
        if CameraHardware.isSimulated {
            mode = .simulated
            stage = .live
            return
        }
        if CameraHardware.supportsDualCapture {
            let camera = DualCamera()
            do {
                try await camera.start()
                mode = .dual(camera)
                stage = .live
                return
            } catch CameraError.denied {
                stage = .failed(CameraError.denied.errorDescription ?? "")
                return
            } catch {
                print("[DualCaptureView] dual capture unavailable, using sequential: \(error)")
                camera.stop()
            }
        }
        let camera = SingleCamera()
        do {
            try await camera.start(.back)
            mode = .sequential(camera)
            stage = .live
        } catch {
            stage = .failed((error as? CameraError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func capture() async {
        stage = .capturing
        do {
            switch mode {
            case .dual(let camera):
                let (patient, nurse) = try await camera.capture()
                await showReview(patientRaw: patient, nurseRaw: nurse)
            case .sequential(let camera):
                if sequentialPatient == nil {
                    sequentialPatient = PhotoProcessing.prepare(try await camera.capture())
                    try await camera.switchTo(.front)
                    stage = .live
                } else {
                    let nurse = try await camera.capture()
                    await showReview(patientRaw: sequentialPatient ?? Data(), nurseRaw: nurse)
                }
            case .simulated:
                let patient = PhotoProcessing.placeholder(title: patientName, systemImage: "person.fill", color: .systemTeal)
                let nurse = PhotoProcessing.placeholder(title: "Nurse", systemImage: "person.crop.circle", color: .systemIndigo)
                stage = .review(patient: patient, nurse: nurse, patientFaces: nil, nurseFaces: nil)
            case nil:
                stage = .live
            }
        } catch {
            stage = .failed((error as? CameraError)?.errorDescription ?? error.localizedDescription)
        }
    }

    private func showReview(patientRaw: Data, nurseRaw: Data) async {
        guard let patient = PhotoProcessing.prepare(patientRaw), let nurse = PhotoProcessing.prepare(nurseRaw) else {
            stage = .failed("Couldn't read the photos. Try again.")
            return
        }
        async let pf = PhotoProcessing.faceCount(in: patient)
        async let nf = PhotoProcessing.faceCount(in: nurse)
        stage = .review(patient: patient, nurse: nurse, patientFaces: await pf, nurseFaces: await nf)
    }

    private func retake() async {
        if case .sequential(let camera) = mode {
            sequentialPatient = nil
            try? await camera.switchTo(.back)
        }
        stage = .live
    }

    private func stopCamera() {
        switch mode {
        case .dual(let camera): camera.stop()
        case .sequential(let camera): camera.stop()
        default: break
        }
    }
}

/// Stand-in preview for the simulated camera.
struct SimulatedPreview: View {
    let title: String
    let systemImage: String
    let color: UIColor

    var body: some View {
        ZStack {
            Color(color)
            VStack(spacing: 8) {
                Image(systemName: systemImage).font(.system(size: 64))
                Text(title).font(.headline)
            }
            .foregroundStyle(.white.opacity(0.9))
        }
    }
}
