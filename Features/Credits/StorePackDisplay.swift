import Foundation
import MidgarCommerce
import UIKit

/// One choice on the store screen: PixiePocket Plus or a pack of edits.
struct StorePackDisplay {
    static let plusID = "plus"

    let id: String
    let title: String
    let detail: String
    let price: String
    let edits: Int

    var isPlus: Bool { id == Self.plusID }

    /// A pack: its edits, what one edit costs in the customer's currency and that it never expires.
    static func pack(id: String, edits: Int, price: String, perEdit: String?) -> StorePackDisplay {
        let never = String(localized: "Never expires")
        let detail = perEdit.map { String(localized: "\($0) per edit · \(never)") } ?? never
        return StorePackDisplay(id: id, title: EditPrice.label(edits: edits), detail: detail, price: price, edits: edits)
    }

    /// Plus: weekly, its edits and its price; the button below says the price per week again.
    static func plus(price: String) -> StorePackDisplay {
        StorePackDisplay(
            id: plusID,
            title: String(localized: "Plus"),
            detail: String(localized: "Weekly · \(PixiePacks.plusWeeklyEdits) edits · Standard or Max"),
            price: price,
            edits: PixiePacks.plusWeeklyEdits
        )
    }

    /// What one edit of a pack costs, formatted like the store's own price, or nil without a numeric price.
    static func perEditPrice(of product: StoreProduct, edits: Int) -> String? {
        guard edits > 0, product.price > 0 else { return nil }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = product.priceLocale ?? .current
        if let code = product.currencyCode { formatter.currencyCode = code }
        formatter.maximumFractionDigits = 2
        return formatter.string(from: (product.price / Decimal(edits)) as NSDecimalNumber)
    }
}
