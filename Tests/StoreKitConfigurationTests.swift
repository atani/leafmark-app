import XCTest
@testable import Leafmark

/// Checks the bundled StoreKit configuration (Leafmark.storekit) as plain
/// JSON so the values are verified on every `xcodebuild test`, unlike
/// StorePurchaseTests, which is opt-in.
///
/// App Store Connect is the source of truth for the live price. When the
/// price changes there, update `displayPrice` in Leafmark.storekit and the
/// expectation below together (see docs/release-checklist.md).
@MainActor
final class StoreKitConfigurationTests: XCTestCase {
    private struct Configuration: Decodable {
        struct Product: Decodable {
            let productID: String
            let type: String
            let displayPrice: String
        }

        let products: [Product]
    }

    private func loadConfiguration() throws -> Configuration {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "Leafmark", withExtension: "storekit"),
            "Leafmark.storekit が LeafmarkTests のリソースに含まれていない"
        )
        return try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: url))
    }

    func testProProductMatchesStoreManagerAndLivePrice() throws {
        let configuration = try loadConfiguration()
        let pro = try XCTUnwrap(
            configuration.products.first { $0.productID == StoreManager.proProductID },
            "Leafmark.storekit に \(StoreManager.proProductID) が無い"
        )
        XCTAssertEqual(pro.type, "NonConsumable", "Pro は買い切りの非消費型")
        XCTAssertEqual(pro.displayPrice, "14.99", "App Store Connect の基準価格（USD）と揃える")
    }
}
