import SwiftUI

/// Shipments tab: boxes grouped by status (ordered, in transit, received), each with where it is now,
/// and the Ship box and Receive box scans.
struct ShipmentsView: View {
    @Environment(AppModel.self) private var model
    @Environment(ShipmentsStore.self) private var shipments

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach([BoxScanAction.ship, .receive], id: \.title) { action in
                        NavigationLink {
                            BoxScanView(action: action)
                        } label: {
                            Label(action.title, systemImage: action.systemImage)
                                .font(.headline)
                                .padding(.vertical, 6)
                        }
                    }
                }

                if let error = shipments.error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Theme.Palette.warning)
                    }
                }

                statusSection(.ordered, boxes: shipments.ordered, empty: "No open orders")
                statusSection(.inTransit, boxes: shipments.inTransit, empty: "No boxes in transit")
                statusSection(.received, boxes: shipments.received, empty: "No boxes received yet")
            }
            .navigationTitle("Shipments")
            .toolbar {
                if model.isMock {
                    ToolbarItem(placement: .topBarLeading) { MockBadge() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if shipments.isRefreshing { ProgressView() }
                    SettingsButton()
                }
            }
            .refreshable { await shipments.refresh() }
            .task { await shipments.refresh() }
        }
    }

    private func statusSection(_ status: BoxStatus, boxes: [Box], empty: String) -> some View {
        Section {
            if boxes.isEmpty {
                Text(empty).foregroundStyle(.secondary)
            }
            ForEach(boxes) { BoxRow(box: $0) }
        } header: {
            HStack {
                StatusPill(title: status.title, systemImage: StatusDot.icon(status), color: StatusDot.color(status))
                    .textCase(nil)
                Spacer()
                Text("\(boxes.count)")
            }
        }
    }
}

struct BoxRow: View {
    let box: Box

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(box.label).font(.headline)
                Spacer()
                Text(vialSummary).font(.subheadline)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(StatusDot.color(box.status))
                VStack(alignment: .leading, spacing: 1) {
                    Text(locationLine).font(.subheadline)
                    if let at = box.lastLocationAt {
                        Text(at, format: .relative(presentation: .named))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if let route {
                Text(route).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    /// Where the box is now, phrased for its status.
    private var locationLine: String {
        let place = box.lastLocation?.displayName ?? "Location unknown"
        switch box.status {
        case .ordered: return "At supplier: \(place)"
        case .inTransit: return "Last seen: \(place)"
        case .received: return "Received in \(place)"
        }
    }

    private var route: String? {
        guard let from = box.origin?.displayName else { return nil }
        let to = box.destination?.displayName ?? "?"
        return "\(from) → \(to)"
    }

    private var vialSummary: String {
        let c = box.vialCounts
        switch box.status {
        case .ordered: return "\(c.ordered) vials"
        case .inTransit: return "\(c.inTransit) vials"
        case .received: return "\(c.received) left · \(c.administered) used"
        }
    }
}

struct StatusDot: View {
    let status: BoxStatus

    var body: some View {
        Circle().fill(Self.color(status)).frame(width: 8, height: 8)
    }

    static func color(_ status: BoxStatus) -> Color {
        switch status {
        case .ordered: Theme.Palette.neutral
        case .inTransit: Theme.Palette.warning
        case .received: Theme.Palette.success
        }
    }

    static func icon(_ status: BoxStatus) -> String {
        switch status {
        case .ordered: "doc.text"
        case .inTransit: "shippingbox"
        case .received: "checkmark.circle.fill"
        }
    }
}
