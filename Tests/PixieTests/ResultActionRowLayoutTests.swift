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
}
