import SwiftUI

/// Shown in the toolbar while the app runs against the in-app mock server.
struct MockBadge: View {
    var body: some View {
        Text("MOCK")
            .font(.caption2.bold())
            .fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Theme.Palette.warning.opacity(0.2), in: Capsule())
            .foregroundStyle(Theme.Palette.warning)
    }
}
