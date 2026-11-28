import SwiftUI

/// What a scan screen shows after a request finishes.
struct ScanOutcome: Equatable {
    var success: Bool
    var title: String
    var detail: String
    var retryable = false

    static func failure(_ error: Error) -> ScanOutcome {
        if let api = error as? APIError {
            return ScanOutcome(success: false, title: api.title, detail: api.errorDescription ?? "", retryable: api.isRetryable)
        }
        return ScanOutcome(success: false, title: "Scan failed", detail: error.localizedDescription)
    }
}

/// Idle / working / result state shared by the scan screens.
enum ScanPhase: Equatable {
    case idle
    case working(String)
    case done(ScanOutcome)

    var isWorking: Bool {
        if case .working = self { return true }
        return false
    }
}

struct ScanResultCard: View {
    let outcome: ScanOutcome

    var body: some View {
        let tint = outcome.success ? Theme.Palette.success : Theme.Palette.danger
        HStack(alignment: .top, spacing: Theme.Space.m) {
            Image(systemName: outcome.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.largeTitle)
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(outcome.title).font(.title3.bold())
                if !outcome.detail.isEmpty {
                    Text(outcome.detail).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .brandCard(tint: tint)
        .accessibilityElement(children: .combine)
        // Inside a Form/List the card is the row: no second rounded box around it. A small inset keeps
        // the card's corners inside the section's larger rounded clip so they are not cut off.
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: Theme.Space.xs, leading: Theme.Space.xs, bottom: Theme.Space.xs, trailing: Theme.Space.xs))
    }
}

struct ScanButton: View {
    let title: String
    let phase: ScanPhase
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                if case .working(let message) = phase {
                    ProgressView().tint(Theme.Palette.onBrand)
                    Text(message)
                } else {
                    Image(systemName: "wave.3.right")
                    Text(title)
                }
            }
        }
        .buttonStyle(.brandPrimary)
        .disabled(disabled || phase.isWorking)
    }
}
