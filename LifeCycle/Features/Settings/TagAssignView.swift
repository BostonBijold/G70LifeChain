import SwiftUI

/// Settings → Tags: register an NFC sticker for an existing shipment, on the mock or the live server.
/// Box: the sticker replaces the box's tag. Dose: a new dose with this sticker is added to the box.
enum TagKind: Sendable {
    case box, dose

    var title: String { self == .box ? "Box tag" : "Add dose tag" }

    var instructions: String {
        switch self {
        case .box: "Choose a shipment, then scan the sticker on its box. The sticker replaces the box's current tag."
        case .dose: "Choose a shipment, then scan the sticker on a dose. A new dose is added to that shipment with the same vaccine, lot and expiry as its other doses, and the shipment's status."
        }
    }
}

struct TagAssignView: View {
    @Environment(AppModel.self) private var model
    @Environment(ShipmentsStore.self) private var shipments
    let kind: TagKind

    @State private var boxId: String?
    @State private var phase: ScanPhase = .idle

    private var selected: Box? { shipments.boxes.first { $0.id == boxId } }

    var body: some View {
        Form {
            Section {
                Text(kind.instructions).foregroundStyle(.secondary)
            }
            Section("Shipment") {
                if shipments.boxes.isEmpty {
                    Text(shipments.error ?? (shipments.isRefreshing ? "Loading…" : "No shipments."))
                        .foregroundStyle(.secondary)
                }
                ForEach(shipments.boxes) { box in
                    Button {
                        boxId = box.id
                        phase = .idle
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(box.label).foregroundStyle(.primary)
                                Text("\(box.status.title) · \(box.vialCounts.total) doses · tag \(box.tagUid)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if box.id == boxId { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                }
            }
            Section {
                ScanButton(title: kind == .box ? "Scan box sticker" : "Scan dose sticker", phase: phase, disabled: selected == nil) {
                    Task { await scan() }
                }
                .listRowInsets(EdgeInsets())
                if case .done(let outcome) = phase {
                    ScanResultCard(outcome: outcome)
                }
            }
        }
        .navigationTitle(kind.title)
        .task { await shipments.refresh() }
    }

    private func scan() async {
        guard let box = selected else { return }
        phase = .working("Waiting for tag…")
        do {
            let uid = try await model.readTag(prompt: "Hold the phone near the new sticker.", purpose: .newTag)
            phase = .working("Saving…")
            switch kind {
            case .box:
                let r = try await shipments.assignBoxTag(boxId: box.id, tagUid: uid)
                phase = .done(ScanOutcome(
                    success: true,
                    title: r.replayed ? "Already this box's tag" : "Box tag saved",
                    detail: "\(r.box.label) now uses tag \(r.box.tagUid)."))
            case .dose:
                let r = try await shipments.addVialTag(boxId: box.id, tagUid: uid)
                phase = .done(ScanOutcome(
                    success: true,
                    title: r.replayed ? "Already a dose in this box" : "Dose added",
                    detail: "\(VaccineCatalog.name(for: r.vial.productCode)), lot \(r.vial.lotNumber), tag \(r.vial.tagUid). "
                        + "\(r.box.label) now has \(r.box.vialCounts.total) doses."))
            }
        } catch NFCScanError.cancelled {
            phase = .idle
        } catch {
            phase = .done(.failure(error))
        }
    }
}
