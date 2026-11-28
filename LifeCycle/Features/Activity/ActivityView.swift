import SwiftUI

struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Environment(ShipmentsStore.self) private var shipments

    var body: some View {
        NavigationStack {
            List {
                if model.events.isEmpty {
                    Text("No scans yet").foregroundStyle(.secondary)
                }
                ForEach(model.events) { EventRow(event: $0, boxLabel: shipments.label(forBoxId: $0.boxId)) }
            }
            .navigationTitle("Activity")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsButton() }
            }
            .refreshable { await model.refreshAll() }
            .task { await model.refreshAll() }
        }
    }
}

struct EventRow: View {
    let event: ScanEvent
    let boxLabel: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(event.type == .rejectedScan ? Theme.Palette.danger : Theme.Palette.accent)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.bold())
                Text([boxLabel, event.tagUid].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Text(event.at, format: .dateTime.month().day().hour().minute())
                    if let place = event.place {
                        Text(place.displayName)
                    } else if let gps = event.gps {
                        Text(String(format: "%.4f, %.4f", gps.lat, gps.lng))
                    } else {
                        Text("no GPS")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var title: String {
        switch event.type {
        case .boxOrdered: "Box ordered"
        case .boxShipped: "Box shipped"
        case .boxReceived: "Box received"
        case .vialAdministered: "Vial administered"
        case .rejectedScan:
            "Rejected: " + (event.reason.flatMap { RejectionCode(rawValue: $0)?.title } ?? event.reason ?? "unknown")
        }
    }

    private var icon: String {
        switch event.type {
        case .boxOrdered, .boxShipped: "shippingbox"
        case .boxReceived: "shippingbox.and.arrow.backward"
        case .vialAdministered: "syringe"
        case .rejectedScan: "xmark.octagon"
        }
    }
}
