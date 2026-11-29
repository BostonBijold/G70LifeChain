import SwiftUI

@main
struct LifeChainApp: App {
    @State private var model = AppModel()

    init() {
        Self.configureAppearance()
    }

    /// Brand chrome: nav and tab bars. Data screens keep system styling.
    private static func configureAppearance() {
        let accent = UIColor(named: "AccentColor")
        let nav = UINavigationBarAppearance()
        nav.configureWithDefaultBackground()
        nav.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle)
            .scaledFont(for: .systemFont(ofSize: 34, weight: .semibold))]
        nav.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline)
            .scaledFont(for: .systemFont(ofSize: 17, weight: .semibold))]
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().tintColor = accent

        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        for item in [tab.stackedLayoutAppearance, tab.inlineLayoutAppearance, tab.compactInlineLayoutAppearance] {
            item.selected.iconColor = accent
            item.selected.titleTextAttributes = [.foregroundColor: accent ?? .tintColor]
        }
        UITabBar.appearance().standardAppearance = tab
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(model.shipments)
                .environment(model.administration)
                .environment(model.photos)
                .tint(Theme.Palette.accent)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        @Bindable var reader = model.tagReader
        Group {
            if model.user == nil {
                LoginView()
            } else {
                VStack(spacing: 0) {
                    if let clinic = model.user?.clinic { ClinicHeader(clinic: clinic) }
                    tabs
                }
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsSheet()
        }
        // While Settings is open it presents the manual-entry sheet itself (a view can show only one sheet).
        .sheet(item: model.showSettings ? .constant(nil) : $reader.manualPrompt,
               onDismiss: { model.tagReader.cancelManual() }) { prompt in
            ManualTagEntryView(prompt: prompt)
        }
    }

    private var tabs: some View {
        TabView {
            ShipmentsView()
                .tabItem { Label("Shipments", systemImage: "shippingbox") }
            AdministrationView()
                .tabItem { Label("Administer", systemImage: "syringe") }
            InventoryView()
                .tabItem { Label("Inventory", systemImage: "cross.vial") }
            ActivityView()
                .tabItem { Label("Activity", systemImage: "list.bullet.rectangle") }
        }
        .task { model.location.requestPermission() }
    }
}
