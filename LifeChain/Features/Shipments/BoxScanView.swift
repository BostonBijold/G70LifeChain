import SwiftUI

/// The two box scans. Ship: when the box is taken out of inventory at the supplier (ordered → in transit).
/// Receive: when it arrives (in transit → received).
enum BoxScanAction: Sendable {
    case ship, receive

    var title: String { self == .ship ? "Ship box" : "Receive box" }
    var systemImage: String { self == .ship ? "box.truck" : "shippingbox.and.arrow.backward" }

    var instructions: String {
        switch self {
        case .ship: "Scan the NFC sticker on the box as it leaves inventory. The box and its vials move to In transit, with this location."
        case .receive: "Scan the NFC sticker on the box when it arrives. The box and its vials move to Received, with this location."
        }
    }

    var purpose: MockLifeChainAPI.DemoTag.Purpose { self == .ship ? .shipBox : .receiveBox }
}

struct BoxScanView: View {
    @Environment(AppModel.self) private var model
    @Environment(ShipmentsStore.self) private var shipments
    let action: BoxScanAction

    @State private var phase: ScanPhase = .idle
    /// Kept so a network failure can be retried with the same clientEventId.
    @State private var pending: BoxScanRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(action.instructions)
                    .foregroundStyle(.secondary)

                ScanButton(title: "Scan box", phase: phase) {
                    Task { await scan() }
                }

                if case .done(let outcome) = phase {
                    ScanResultCard(outcome: outcome)
                    if outcome.retryable, pending != nil {
                        Button("Retry") { Task { await send() } }
                            .buttonStyle(.bordered)
                    }
                }
            }
            .padding()
        }
        .navigationTitle(action.title)
    }

    private func scan() async {
        phase = .working("Waiting for tag…")
        do {
            let uid = try await model.readTag(prompt: "Hold the phone near the box sticker.", purpose: action.purpose)
            phase = .working("Recording…")
            pending = try await shipments.makeBoxScan(boxUid: uid)
            await send()
        } catch NFCScanError.cancelled {
            phase = .idle
        } catch {
            phase = .done(.failure(error))
        }
    }

    private func send() async {
        guard let request = pending else { return }
        phase = .working("Recording…")
        do {
            let r = try await shipments.send(action, request)
            pending = nil
            let place = r.box.lastLocation?.displayName ?? "unknown"
            let c = r.box.vialCounts
            let replay = r.replayed ? " (already recorded)" : ""
            switch action {
            case .ship:
                let to = r.box.destination.map { " to \($0.displayName)" } ?? ""
                phase = .done(ScanOutcome(
                    success: true,
                    title: "\(r.box.label) shipped",
                    detail: "\(c.inTransit) vial\(c.inTransit == 1 ? "" : "s") in transit\(to). Shipped from \(place).\(replay)"
                ))
            case .receive:
                phase = .done(ScanOutcome(
                    success: true,
                    title: "\(r.box.label) received",
                    detail: "\(c.received) vial\(c.received == 1 ? "" : "s") ready to administer. Location: \(place).\(replay)"
                ))
            }
        } catch {
            let outcome = ScanOutcome.failure(error)
            if !outcome.retryable { pending = nil }
            phase = .done(outcome)
        }
    }
}
