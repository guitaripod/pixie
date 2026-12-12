import Combine
import PixiepocketCore
import UIKit

/// The home screen's way into Movie Poster: a velvet-and-marquee card with an example poster tilted on its trailing side. While
/// the person's newest poster still has scenes to paint, the card shows that poster and offers to finish it.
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
    private var libraryObserver: AnyCancellable?
    private var waitingTicket = 0
    private var badgeWidth: NSLayoutConstraint?

    /// Tall enough for the text at the person's size, and for the tilted poster.
    static func height(forWidth width: CGFloat, traits: UITraitCollection) -> CGFloat {
        let base = min(208, max(190, width * 0.46))
        let enlarged = traits.preferredContentSizeCategory > .large
        return enlarged ? UIFontMetrics(forTextStyle: .body).scaledValue(for: base, compatibleWith: traits).rounded() : base
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerRadius = Theme.Radius.lg
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        gradient.colors = [UIColor(hex: 0x0C0A14), UIColor(hex: 0x4A1426), UIColor(hex: 0xB7782A)].map(\.cgColor)
        gradient.startPoint = CGPoint(x: 0, y: 0)
        gradient.endPoint = CGPoint(x: 1, y: 1)
        contentView.layer.addSublayer(gradient)
        PointerInteractionHelper.attach(to: self, surface: contentView) { view in
            UIBezierPath(roundedRect: view.bounds, cornerRadius: Theme.Radius.lg)
        }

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

        badge.font = .systemFont(ofSize: 11, weight: .heavy)
        badge.textColor = UIColor(hex: 0x24103A)
        badge.backgroundColor = UIColor(hex: 0xFFD166)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 9
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        subtitleLabel.numberOfLines = 3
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
            text.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Space.xl),
            text.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: contentView.topAnchor, constant: Theme.Space.md),
            text.trailingAnchor.constraint(equalTo: artHolder.leadingAnchor, constant: -Theme.Space.lg),
            artHolder.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Space.xl),
            artHolder.centerYAnchor.constraint(equalTo: contentView.centerYAnchor, constant: 6),
            artHolder.heightAnchor.constraint(equalTo: contentView.heightAnchor, multiplier: 0.78),
            artHolder.widthAnchor.constraint(equalTo: artHolder.heightAnchor, multiplier: 0.8)
        ])
        badgeWidth = badge.widthAnchor.constraint(equalToConstant: 42)
        badgeWidth?.isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        show(waiting: nil)
        libraryObserver = NotificationCenter.default.publisher(for: PosterLibrary.didChange).receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.refreshWaiting()
        }
        refreshWaiting()
    }

    /// Looks for an unfinished poster off the main thread and draws it with its missing scenes locked; only the
    /// newest look lands.
    private func refreshWaiting() {
        #if DEBUG
        if DemoMode.isActive { return }
        #endif
        waitingTicket += 1
        let ticket = waitingTicket
        Task.detached(priority: .utility) {
            let art = PosterLibrary.shared.unfinished().map(Self.drawWaiting)
            await MainActor.run { [weak self] in
                guard let self, ticket == self.waitingTicket else { return }
                self.show(waiting: art)
            }
        }
    }

    private nonisolated static func drawWaiting(_ project: PosterProject) -> UIImage {
        let panels = PosterLibrary.shared.images(of: project)
        let opening = panels.sorted { $0.key < $1.key }.first?.value
        let artwork = PosterArtwork(layout: project.layout, panels: panels, faces: [:], sceneIDs: project.sceneIDs, title: project.title, names: project.names,
                                    style: PosterTitleStyle(storedValue: project.titleStyle), activeSlot: nil,
                                    sealedSlots: Set(project.missingSlots), teaser: opening.flatMap(PosterRenderer.teaser))
        return PosterRenderer.render(artwork, width: 420)
    }

    /// The card's words and art: the person's waiting poster, or the invitation with the example poster.
    private func show(waiting poster: UIImage?) {
        let isWaiting = poster != nil
        let subtitle = isWaiting
            ? String(localized: "Your opening scene is in. The rest of your poster is waiting.")
            : String(localized: "Star in your own movie poster, alone or with someone special.")
        badge.text = (isWaiting ? String(localized: "Unfinished") : String(localized: "New")).uppercased()
        titleLabel.setStyledText(isWaiting ? String(localized: "Finish Your Poster") : String(localized: "Movie Poster"), .title, color: .white)
        subtitleLabel.setStyledText(subtitle, .subhead, color: UIColor(white: 1, alpha: 0.88))
        cta.setStyledText((isWaiting ? String(localized: "Finish it") : String(localized: "Make yours")) + "  →", .headline, color: UIColor(hex: 0xFFD166))
        titleLabel.numberOfLines = 1
        subtitleLabel.numberOfLines = 3
        subtitleLabel.lineBreakMode = .byTruncatingTail
        badgeWidth?.constant = ceil(badge.intrinsicContentSize.width) + 16
        art.image = poster ?? Self.preparedArt
        accessibilityLabel = isWaiting ? String(localized: "Finish Your Poster") : String(localized: "Movie Poster, new")
        accessibilityHint = subtitle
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
                guard let self, self.art.image == nil else { return }
                self.art.image = prepared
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
