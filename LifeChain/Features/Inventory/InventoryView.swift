import SwiftUI

/// Inventory tab: what has been delivered to the clinic and can be used, by product — "HIV/AIDS treatment · 3,200 doses".
/// Only received shipments count; boxes still ordered or in transit are on the Shipments tab.
struct InventoryView: View {
    @Environment(AppModel.self) private var model
    @State private var products: [StockProduct] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.Palette.warning) }
                }
                if loaded && products.isEmpty && error == nil {
                    Section {
                        Text("Nothing delivered yet. Receive a shipment to add its doses here.").foregroundStyle(.secondary)
                    }
                }
                ForEach(products) { product in
                    Section {
                        HStack(alignment: .firstTextBaseline) {
                            Text(product.name).font(.headline)
                            Spacer()
                            Text(Self.doses(product.onHand)).font(.headline).monospacedDigit()
                        }
                        ForEach(product.lots) { lot in
                            LabeledContent("Lot \(lot.lotNumber) · expires \(lot.expiresOn)", value: Self.doses(lot.onHand))
                                .font(.subheadline)
                        }
                    } footer: {
                        Text(Self.footer(product))
                    }
                }
            }
            .navigationTitle("Inventory")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SettingsButton() } }
            .refreshable { await load() }
            .onAppear { Task { await load() } }
        }
    }

    private func load() async {
        do {
            products = try await model.authed { try await $0.stock(token: $1) }.products
            error = nil
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
        loaded = true
    }

    static func doses(_ n: Int) -> String {
        "\(n.formatted()) dose\(n == 1 ? "" : "s")"
    }

    static func footer(_ p: StockProduct) -> String {
        var parts = ["\(p.administered.formatted()) used"]
        if p.expired > 0 { parts.append("\(p.expired.formatted()) expired") }
        return parts.joined(separator: " · ")
    }
}
