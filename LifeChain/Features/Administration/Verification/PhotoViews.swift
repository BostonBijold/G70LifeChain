import SwiftUI
import UIKit

/// A photo from the local store, as a small square thumbnail (downsampled and cached).
struct LocalPhotoThumb: View {
    let url: URL?
    var size: CGFloat = 56

    var body: some View {
        Group {
            if let url, let image = ThumbnailCache.shared.image(at: url, maxPixel: size * 3) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.square").resizable().scaledToFit().padding(size * 0.2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .background(Color(.secondarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18))
    }
}

/// Patient photo with the nurse photo overlapping its corner, the same layout as the camera.
struct VerificationPairThumb: View {
    @Environment(LocalPhotoStore.self) private var photos
    let verification: PhotoVerification
    var size: CGFloat = 56

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            LocalPhotoThumb(url: photos.url(for: verification.patientPhoto), size: size)
                .padding(.trailing, size * 0.3).padding(.bottom, size * 0.2)
            LocalPhotoThumb(url: photos.url(for: verification.nursePhoto), size: size * 0.55)
                .overlay(RoundedRectangle(cornerRadius: size * 0.1).stroke(Color(.systemBackground), lineWidth: 2))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Verification photos")
    }
}

/// Full-size view of a verification's two photos.
struct VerificationPhotosSheet: View {
    @Environment(LocalPhotoStore.self) private var photos
    @Environment(\.dismiss) private var dismiss
    let verification: PhotoVerification
    let patientName: String

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    photo(verification.patientPhoto, caption: "Patient: \(patientName)")
                    photo(verification.nursePhoto, caption: "Nurse")
                    Text("Taken \(verification.takenAt.formatted(date: .abbreviated, time: .standard))"
                         + (verification.simulated ? " · simulated" : "") + ". Stored on this phone only.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Verification")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func photo(_ file: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let image = UIImage(contentsOfFile: photos.url(for: file).path) {
                Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text("Photo missing").foregroundStyle(.secondary)
            }
            Text(caption).font(.subheadline.weight(.medium))
        }
    }
}
