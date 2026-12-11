import UIKit

final class GalleryHeaderView: UICollectionReusableView {

    static let kind = "GalleryHeader"
    static let identifier = "GalleryHeaderView"

    private let titleLabel = UILabel()
    private let countLabel = UILabel()
    private let stack = UIStackView()
    private var topConstraint: NSLayoutConstraint!
    private var bottomConstraint: NSLayoutConstraint!

    private static let compactTopInset = Theme.Space.xs + 2
    private static let compactBottomInset = Theme.Space.sm

    /// The height the grid gives the header in a short window: the taller of its two lines plus
    /// the compact paddings, so the title takes the space it needs and no more.
    static var compactHeight: CGFloat {
        let line = max(Theme.TextStyle.display.font.lineHeight, Theme.TextStyle.callout.font.lineHeight)
        return ceil(line) + compactTopInset + compactBottomInset
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.setStyledText(String(localized: "Gallery"), .display)
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.5
        titleLabel.accessibilityTraits = .header
        countLabel.apply(.callout)
        countLabel.isHidden = true

        stack.axis = .vertical
        stack.spacing = Theme.Space.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(titleLabel)
        stack.addArrangedSubview(countLabel)
        addSubview(stack)

        topConstraint = stack.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Space.sm)
        bottomConstraint = stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Space.lg)
        NSLayoutConstraint.activate([
            topConstraint,
            bottomConstraint,
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The count line stays hidden until the first page has arrived, so the title never
    /// shows a misleading "0 images" while the grid is still loading. In a short window the
    /// count stands beside the title instead of under it, which gives a row back to the grid.
    func configure(count: Int?, isShort: Bool = false) {
        topConstraint.constant = isShort ? Self.compactTopInset : Theme.Space.sm
        bottomConstraint.constant = -(isShort ? Self.compactBottomInset : Theme.Space.lg)
        stack.axis = isShort ? .horizontal : .vertical
        stack.alignment = isShort ? .lastBaseline : .fill
        stack.spacing = isShort ? Theme.Space.md : Theme.Space.xs
        if let count, count > 0 {
            countLabel.text = String(localized: "\(count) images")
            countLabel.isHidden = false
        } else {
            countLabel.isHidden = true
        }
    }
}
