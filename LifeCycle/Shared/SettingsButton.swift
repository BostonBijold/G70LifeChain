import SwiftUI

/// Gear button for the top-right corner of every screen. Opens Settings as a sheet.
struct SettingsButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Settings", systemImage: "gearshape") { model.showSettings = true }
    }
}

/// Settings presented as a sheet, with its own manual tag-entry sheet for the mock tools.
struct SettingsSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var reader = model.tagReader
        NavigationStack {
            SettingsView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { model.showSettings = false }
                    }
                }
        }
        .sheet(item: $reader.manualPrompt, onDismiss: { model.tagReader.cancelManual() }) { prompt in
            ManualTagEntryView(prompt: prompt)
        }
    }
}
