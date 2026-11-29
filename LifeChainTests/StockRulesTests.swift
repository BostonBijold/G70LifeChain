import XCTest
@testable import LifeChain

/// Inventory tab (`GET stock`). The G70 route must behave the same way.
final class StockRulesTests: MockServerTestCase {
    func stock() async throws -> [StockProduct] { try await api.stock(token: token).products }

    func testOnlyDeliveredStockByProduct() async throws {
        // Seed: Box C received (3 HIV/AIDS treatment), Box D received (3 polio); A, B in transit and E ordered are not counted.
        let products = try await stock()
        XCTAssertEqual(products.map(\.name), ["HIV/AIDS treatment", "Polio vaccine"])
        XCTAssertEqual(products[0].onHand, 3)
        XCTAssertEqual(products[0].lots, [StockLot(lotNumber: "LOT-DEMO-003", expiresOn: "2027-06-30", onHand: 3)])
        XCTAssertEqual(products[1].onHand, 3)
    }

    func testReceivingAddsAndAdministeringMovesToUsed() async throws {
        _ = try await receive(boxA)
        _ = try await administer(vialC1)
        let products = try await stock()
        let hiv = try XCTUnwrap(products.first { $0.productCode == VaccineCatalog.hivTreatment })
        XCTAssertEqual(hiv.onHand, 3 + 6 - 1)
        XCTAssertEqual(hiv.administered, 1)
        XCTAssertEqual(hiv.lots.map(\.lotNumber), ["LOT-DEMO-001", "LOT-DEMO-003"])
    }

    func testExpiredIsNotOnHand() async throws {
        _ = try await receive(boxB) // 4 vials, the last expired
        let products = try await stock()
        let hiv = try XCTUnwrap(products.first { $0.productCode == VaccineCatalog.hivTreatment })
        XCTAssertEqual(hiv.onHand, 3 + 3)
        XCTAssertEqual(hiv.expired, 1)
    }

    func testDoseWording() {
        XCTAssertEqual(InventoryView.doses(1000), "1,000 doses")
        XCTAssertEqual(InventoryView.doses(1), "1 dose")
    }
}
