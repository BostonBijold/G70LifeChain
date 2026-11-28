import Foundation

/// Inventory tab: medication delivered to the clinic, by product. Same rules as the G70 route
/// (`api/_lib/lifecycle/routes/stock.js`): vials from received boxes only (`received` or `administered`).
extension MockLifeCycleAPI: StockAPI {
    func stock(token: String) async throws -> StockResponse {
        await simulateLatency()
        _ = try authenticate(token)
        let delivered = state.vials.filter { $0.status == .received || $0.status == .administered }
        let products = Dictionary(grouping: delivered, by: \.productCode).map { code, vials in
            let onHand = vials.filter { $0.status == .received && !isExpired($0) }
            let lots = Dictionary(grouping: onHand) { "\($0.lotNumber)|\($0.expiresOn)" }.values
                .map { StockLot(lotNumber: $0[0].lotNumber, expiresOn: $0[0].expiresOn, onHand: $0.count) }
                .sorted { ($0.expiresOn, $0.lotNumber) < ($1.expiresOn, $1.lotNumber) }
            return StockProduct(productCode: code, name: VaccineCatalog.name(for: code), onHand: onHand.count,
                                administered: vials.filter { $0.status == .administered }.count,
                                expired: vials.filter { $0.status == .received && isExpired($0) }.count, lots: lots)
        }
        return StockResponse(products: products.sorted { $0.name < $1.name }, generatedAt: now())
    }
}
