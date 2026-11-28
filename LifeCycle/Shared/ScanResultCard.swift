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
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: outcome.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                .font(.largeTitle)
                .foregroundStyle(outcome.success ? .green : .red)
            VStack(alignment: .leading, spacing: 4) {
                Text(outcome.title).font(.title3.bold())
                if !outcome.detail.isEmpty {
                    Text(outcome.detail).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding()
        .background((outcome.success ? Color.green : Color.red).opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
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
                    ProgressView().tint(.white)
                    Text(message)
                } else {
                    Image(systemName: "wave.3.right")
                    Text(title)
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(.borderedProminent)
        .disabled(disabled || phase.isWorking)
    }
}
