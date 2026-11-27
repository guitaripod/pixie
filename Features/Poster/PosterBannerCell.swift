import UIKit

/// The home screen's way into Heist Poster: a sunset card with an example poster tilted on its trailing side.
final class PosterBannerCell: UICollectionViewCell {
    static let reuseIdentifier = "PosterBannerCell"
    private let gradient = CAGradientLayer()
    private let art = UIImageView(image: PosterBannerCell.preparedArt)
    private static var preparedArt: UIImage?
    private let artHolder = UIView()
    private let badge = UILabel()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let cta = UILabel()

    /// Tall enough for the text at the person's size, and for the tilted poster.
    static func height(forWidth width: CGFloat, traits: UITraitCollection) -> CGFloat {
        let base = min(208, max(164, width * 0.46))
        let enlarged = traits.preferredContentSizeCategory > .large
        return enlarged ? UIFontMetrics(forTextStyle: .body).scaledValue(for: base, compatibleWith: traits).rounded() : base
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = Theme.Radius.lg
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        gradient.colors = [UIColor(hex: 0x24103A), UIColor(hex: 0x7C2563), UIColor(hex: 0xF26B4F)].map(\.cgColor)
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        contentView.layer.addSublayer(gradient)

        loadArtIfNeeded()
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = 6
        art.translatesAutoresizingMaskIntoConstraints = false
        artHolder.translatesAutoresizingMaskIntoConstraints = false
        artHolder.layer.shadowColor = UIColor.black.cgColor
        artHolder.layer.shadowOpacity = 0.45
        artHolder.layer.shadowRadius = 14
        artHolder.layer.shadowOffset = CGSize(width: 0, height: 8)
        artHolder.transform = CGAffineTransform(rotationAngle: 0.07)
        artHolder.addSubview(art)
        art.pinEdges(to: artHolder)
        contentView.addSubview(artHolder)

        badge.text = String(localized: "New").uppercased()
        badge.font = .systemFont(ofSize: 11, weight: .heavy)
        badge.textColor = UIColor(hex: 0x24103A)
        badge.backgroundColor = UIColor(hex: 0xFFD166)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 9
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.setStyledText(String(localized: "Heist Poster"), .title, color: .white)
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        subtitleLabel.setStyledText(String(localized: "Star in a hand-painted crime caper, alone or with your partner in crime."), .subhead, color: UIColor(white: 1, alpha: 0.88))
        subtitleLabel.numberOfLines = 3
        cta.setStyledText(String(localized: "Make yours") + "  →", .headline, color: UIColor(hex: 0xFFD166))
        let badgeRow = UIStackView(arrangedSubviews: [badge, UIView()])
        badgeRow.axis = .horizontal
        let text = UIStackView(arrangedSubviews: [badgeRow, titleLabel, subtitleLabel, cta])
        text.axis = .vertical
        text.spacing = Theme.Space.xs
        text.setCustomSpacing(Theme.Space.sm, after: badgeRow)
        text.setCustomSpacing(Theme.Space.sm, after: subtitleLabel)
        text.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(text)

        NSLayoutConstraint.activate([
            badge.heightAnchor.constraint(equalToConstant: 18),
            badge.widthAnchor.constraint(greaterThanOrEqualToConstant: 42),
            text.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Space.xl),
            text.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: Theme.Space.md),
            text.trailingAnchor.constraint(equalTo: artHolder.leadingAnchor, constant: -Theme.Space.lg),
            artHolder.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Space.xl),
            artHolder.centerYAnchor.constraint(equalTo: contentView.centerYAnchor, constant: 6),
            artHolder.heightAnchor.constraint(equalTo: contentView.heightAnchor, multiplier: 0.78),
            artHolder.widthAnchor.constraint(equalTo: artHolder.heightAnchor, multiplier: 0.8)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = String(localized: "Heist Poster, new")
        accessibilityHint = String(localized: "Star in a hand-painted crime caper, alone or with your partner in crime.")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Decodes the example poster off the main thread once, so the home screen never waits on it.
    private func loadArtIfNeeded() {
        guard Self.preparedArt == nil else { return }
        Task.detached(priority: .userInitiated) {
            let prepared = UIImage(named: "poster_example")?.preparingForDisplay()
            await MainActor.run { [weak self] in
                Self.preparedArt = prepared
                self?.art.image = prepared
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = contentView.bounds
        artHolder.layer.shadowPath = UIBezierPath(roundedRect: artHolder.bounds, cornerRadius: 6).cgPath
    }

    override var isHighlighted: Bool {
        didSet {
            guard !Motion.isReduced else { return }
            UIView.animate(withDuration: 0.15) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            }
        }
    }
}
