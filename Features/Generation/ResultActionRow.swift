import UIKit

/// One capsule of a result's action row. Its configuration is built only when what it shows changes, never from
/// inside a layout pass.
final class ResultActionButton: UIButton {
    private let symbol: String
    private let caption: String
    private var isSuccess = false {
        didSet {
            guard oldValue != isSuccess else { return }
            refresh()
        }
    }
    private var revertWork: DispatchWorkItem?
    var showsTitle = true {
        didSet {
            guard oldValue != showsTitle else { return }
            refresh()
        }
    }

    /// The width the icon, the gap and the full title need, which the row compares with the
    /// share it can give this capsule.
    var titledWidth: CGFloat {
        Self.titledWidth(caption: caption, symbol: symbol)
    }

    static func titledWidth(caption: String, symbol: String) -> CGFloat {
        let font = Theme.TextStyle.subhead.font
        let title = (caption as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        let icon = (UIImage(systemName: symbol, withConfiguration: symbolConfiguration)?.size.width ?? 0).rounded(.up)
        return title + icon + imagePadding + horizontalInset * 2
    }

    /// The height of a capsule with one line of text, never under the 44 points a finger needs.
    static var capsuleHeight: CGFloat {
        max(minimumHeight, (Theme.TextStyle.subhead.font.lineHeight + verticalInset * 2).rounded(.up))
    }

    private static let minimumHeight: CGFloat = 44
    private static let imagePadding: CGFloat = 5
    private static let horizontalInset: CGFloat = 8
    private static let verticalInset: CGFloat = 10
    private static let symbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium).applying(UIImage.SymbolConfiguration(weight: .semibold))

    init(title: String, symbol: String, accessibilityLabel spoken: String) {
        self.symbol = symbol
        self.caption = title
        super.init(frame: .zero)
        accessibilityLabel = spoken
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted, !Motion.isReduced else { return }
            Motion.animate(0.15, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }

    func showSuccess() {
        revertWork?.cancel()
        isSuccess = true
        let work = DispatchWorkItem { [weak self] in self?.isSuccess = false }
        revertWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    func reset() {
        revertWork?.cancel()
        isSuccess = false
    }

    private func refresh() {
        var config = UIButton.Configuration.plain()
        config.cornerStyle = .capsule
        config.imagePadding = Self.imagePadding
        config.imagePlacement = .leading
        config.contentInsets = NSDirectionalEdgeInsets(top: Self.verticalInset, leading: Self.horizontalInset, bottom: Self.verticalInset, trailing: Self.horizontalInset)
        config.title = showsTitle ? caption : nil
        config.image = UIImage(systemName: isSuccess ? "checkmark" : symbol, withConfiguration: Self.symbolConfiguration)
        config.titleLineBreakMode = .byTruncatingTail
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = Theme.TextStyle.subhead.font
            return outgoing
        }
        config.baseForegroundColor = isSuccess ? Theme.Color.success : Theme.Color.ink
        config.background.backgroundColor = isSuccess ? Theme.Color.success.withAlphaComponent(0.16) : Theme.Color.surface
        config.background.strokeColor = isSuccess ? Theme.Color.success.withAlphaComponent(0.4) : Theme.Color.line
        config.background.strokeWidth = 1
        configuration = config
    }
}

/// The capsules under or beside a result. They share the row equally while every title fits its share, then by
/// each title's own width, and fall back to icons alone, still spoken in full, when even those would be cut short.
///
/// The row places its capsules itself. As a stack view that changed titles and distribution while it was laid
/// out, it had UIKit rebuild its constraints from inside the pass that was reading them, and the main thread
/// could stay there until the system ended the app. Here a layout pass only sets positions, and the row's height
/// depends on the text size and the axis alone, so nothing a pass does can ask for another one.
final class ResultActionRow: UIView {
    /// How the row is shared out: the width of each capsule and whether they carry their titles.
    struct Fit: Equatable {
        let widths: [CGFloat]
        let showsTitles: Bool
    }

    static let spacing: CGFloat = Theme.Space.sm

    private(set) var buttons: [ResultActionButton] = []

    var axis: NSLayoutConstraint.Axis = .horizontal {
        didSet {
            guard oldValue != axis else { return }
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)
        setContentCompressionResistancePriority(.required, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func add(_ button: ResultActionButton) {
        buttons.append(button)
        addSubview(button)
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override var intrinsicContentSize: CGSize {
        let lines = axis == .horizontal ? min(buttons.count, 1) : buttons.count
        let height = CGFloat(lines) * ResultActionButton.capsuleHeight + CGFloat(max(lines - 1, 0)) * Self.spacing
        return CGSize(width: UIView.noIntrinsicMetric, height: height)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory else { return }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, !buttons.isEmpty else { return }
        if axis == .horizontal {
            placeInRow()
        } else {
            placeInColumn()
        }
    }

    private func placeInRow() {
        let fit = Self.fit(titledWidths: buttons.map(\.titledWidth), in: bounds.width)
        var x: CGFloat = 0
        for (button, width) in zip(buttons, fit.widths) {
            button.showsTitle = fit.showsTitles
            place(button, in: CGRect(x: x, y: 0, width: width, height: bounds.height))
            x += width + Self.spacing
        }
    }

    private func placeInColumn() {
        let height = (bounds.height - Self.spacing * CGFloat(buttons.count - 1)) / CGFloat(buttons.count)
        for (index, button) in buttons.enumerated() {
            button.showsTitle = true
            place(button, in: CGRect(x: 0, y: CGFloat(index) * (height + Self.spacing), width: bounds.width, height: height))
        }
    }

    /// Sets bounds and centre rather than the frame, which a pressed capsule's scale would distort, and mirrors
    /// the row in a right-to-left language.
    private func place(_ button: UIView, in frame: CGRect) {
        let x = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - frame.maxX : frame.minX
        button.bounds = CGRect(origin: .zero, size: CGSize(width: max(frame.width, 0), height: max(frame.height, 0)))
        button.center = CGPoint(x: x + frame.width / 2, y: frame.midY)
    }

    static func fit(titledWidths: [CGFloat], in width: CGFloat) -> Fit {
        let available = width - spacing * CGFloat(titledWidths.count - 1)
        let share = available / CGFloat(titledWidths.count)
        let equal = titledWidths.map { _ in share }
        if titledWidths.allSatisfy({ $0 <= share }) {
            return Fit(widths: equal, showsTitles: true)
        }
        let natural = titledWidths.reduce(0, +)
        guard natural <= available else { return Fit(widths: equal, showsTitles: false) }
        return Fit(widths: titledWidths.map { $0 * available / natural }, showsTitles: true)
    }
}
