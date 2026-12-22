import Testing
import UIKit

@testable import Pixie

/// A result's Save, Share and Compare row decides between titles and icons while it is laid out.
/// 1.12.1 and 1.12.2 were ended by the watchdog with the main thread inside that layout, so every
/// width a transcript can take, at every text size, has to settle in a bounded number of passes.
@MainActor
struct ResultActionRowLayoutTests {

    private static let sizes: [UIContentSizeCategory] = [.extraSmall, .large, .extraExtraExtraLarge]

    private func picture(width: CGFloat, height: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: width, height: height)).image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func result(images: Int, compare: Bool) -> ChatMessage {
        let pictures = (0..<images).map { _ in picture(width: 32, height: 48) }
        return ChatMessage(role: .assistant, content: "Done", images: pictures, sourceImage: compare ? picture(width: 32, height: 48) : nil)
    }

    private func host(_ cell: AssistantMessageCell, size: UIContentSizeCategory) -> (UIWindow, NSLayoutConstraint) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1400, height: 1400))
        let root = UIViewController()
        root.traitOverrides.preferredContentSizeCategory = size
        window.rootViewController = root
        cell.translatesAutoresizingMaskIntoConstraints = false
        root.view.addSubview(cell)
        let width = cell.widthAnchor.constraint(equalToConstant: 320)
        NSLayoutConstraint.activate([
            width,
            cell.leadingAnchor.constraint(equalTo: root.view.leadingAnchor),
            cell.topAnchor.constraint(equalTo: root.view.topAnchor),
        ])
        window.makeKeyAndVisible()
        return (window, width)
    }

    /// Lays the cell out at `width` the way the table measures and then places a row, and returns how
    /// long that took; a pass that never settles never returns.
    private func layOut(_ cell: AssistantMessageCell, at width: CGFloat, constraint: NSLayoutConstraint) -> TimeInterval {
        let start = Date()
        constraint.constant = width
        _ = cell.contentView.systemLayoutSizeFitting(
            CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        cell.superview?.layoutIfNeeded()
        cell.layoutIfNeeded()
        return Date().timeIntervalSince(start)
    }

    @Test(arguments: [false, true])
    func everyWidthSettles(actionsBeside: Bool) {
        for size in Self.sizes {
            for message in [result(images: 1, compare: true), result(images: 1, compare: false), result(images: 4, compare: true)] {
                let cell = AssistantMessageCell(style: .default, reuseIdentifier: nil)
                let (window, constraint) = host(cell, size: size)
                withExtendedLifetime(window) {
                    cell.configure(with: message, maxImageHeight: 360, actionsBeside: actionsBeside)
                    var slowest: TimeInterval = 0
                    for width in stride(from: CGFloat(180), through: 1100, by: 0.5) {
                        slowest = max(slowest, layOut(cell, at: width, constraint: constraint))
                    }
                    for width in stride(from: CGFloat(1100), through: 180, by: -0.5) {
                        slowest = max(slowest, layOut(cell, at: width, constraint: constraint))
                    }
                    #expect(slowest < 0.25, "a layout pass took \(slowest) s at \(size.rawValue)")
                }
            }
        }
    }

    @Test func titlesShareTheRowEquallyWhileEachFitsItsShare() {
        let fit = ResultActionRow.fit(titledWidths: [70, 80, 100], in: 300 + ResultActionRow.spacing * 2)
        #expect(fit == ResultActionRow.Fit(widths: [100, 100, 100], showsTitles: true))
    }

    @Test func aLongTitleTakesTheRoomTheOthersLeave() {
        let fit = ResultActionRow.fit(titledWidths: [60, 60, 130], in: 300 + ResultActionRow.spacing * 2)
        #expect(fit.showsTitles)
        #expect(zip(fit.widths, [60, 60, 130]).allSatisfy { $0 >= $1 })
        #expect(abs(fit.widths.reduce(0, +) - 300) < 0.01)
    }

    @Test func iconsStandAloneWhenTheTitlesDoNotFitTogether() {
        let fit = ResultActionRow.fit(titledWidths: [110, 100, 130], in: 300 + ResultActionRow.spacing * 2)
        #expect(fit == ResultActionRow.Fit(widths: [100, 100, 100], showsTitles: false))
    }

    /// Placing the capsules may change their titles, but never asks for another pass over the row itself, which is
    /// what kept 1.12.3 laying out German's row for good.
    @Test func aPassOverTheRowNeverAsksForAnother() {
        let row = ResultActionRow()
        for title in ["Sichern", "Teilen", "Vergleichen"] {
            row.add(ResultActionButton(title: title, symbol: "square.and.arrow.up", accessibilityLabel: title))
        }
        for width in stride(from: CGFloat(120), through: 700, by: 1) {
            row.frame = CGRect(x: 0, y: 0, width: width, height: row.intrinsicContentSize.height)
            row.layoutIfNeeded()
            #expect(!row.layer.needsLayout())
            #expect((row.buttons.last?.frame.maxX ?? 0) <= width + 0.01)
            #expect(row.buttons.allSatisfy { $0.bounds.height >= 44 })
        }
    }
}
