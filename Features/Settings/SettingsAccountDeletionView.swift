import UIKit

extension AppTheme {
    var displayName: String {
        switch self {
        case .system: return String(localized: "System")
        case .light: return String(localized: "Light")
        case .dark: return String(localized: "Dark")
        }
    }
}

final class AccountDeletionProgressView: UIView {
    private static let maximumCardWidth: CGFloat = 320

    private let card = SurfaceView(style: .raised, cornerRadius: Theme.Radius.xl)
    private let spinner = UIActivityIndicatorView(style: .large)
    private let messageLabel = UILabel()
    private var cardWidth: NSLayoutConstraint?
    private var cardOffsetX: NSLayoutConstraint?
    private var cardOffsetY: NSLayoutConstraint?
    private var placedRegion: CGRect = .null

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureViews()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeCard()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        placeCard()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func install(in host: UIView) {
        translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: host.topAnchor),
            leadingAnchor.constraint(equalTo: host.leadingAnchor),
            trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bottomAnchor.constraint(equalTo: host.bottomAnchor)
        ])
        alpha = 0
        spinner.startAnimating()
        Motion.animate(0.2) { self.alpha = 1 }
        Announce.screenChanged(messageLabel)
    }

    func remove() {
        spinner.stopAnimating()
        Motion.animate(0.2, animations: { self.alpha = 0 }, completion: { _ in
            self.removeFromSuperview()
        })
    }

    private func configureViews() {
        backgroundColor = UIColor.black.withAlphaComponent(0.4)
        accessibilityViewIsModal = true

        spinner.color = Theme.Color.accentText
        spinner.hideFromAccessibility()

        messageLabel.apply(.headline)
        messageLabel.text = String(localized: "Deleting your account…")
        messageLabel.textAlignment = .center
        messageLabel.isAccessibilityElement = true
        messageLabel.accessibilityTraits = [.staticText, .updatesFrequently]

        let stack = UIStackView(arrangedSubviews: [spinner, messageLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Space.lg
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(stack)
        addSubview(card)

        let width = card.widthAnchor.constraint(equalToConstant: Self.maximumCardWidth)
        let offsetX = card.centerXAnchor.constraint(equalTo: centerXAnchor)
        let offsetY = card.centerYAnchor.constraint(equalTo: centerYAnchor)
        let topGuard = card.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Theme.Space.xxl)
        let bottomGuard = card.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Theme.Space.xxl)
        topGuard.priority = .defaultHigh
        bottomGuard.priority = .defaultHigh
        cardWidth = width
        cardOffsetX = offsetX
        cardOffsetY = offsetY

        NSLayoutConstraint.activate([
            offsetX,
            offsetY,
            width,
            topGuard,
            bottomGuard,

            stack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: Theme.Space.xxl),
            stack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: Theme.Space.xxl),
            stack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -Theme.Space.xxl),
            stack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -Theme.Space.xxl)
        ])
    }

    /// Keeps the card within the safe area and on one page of an open fold, so the bar column
    /// never draws over the message and the hinge never cuts through it.
    private func placeCard() {
        let region = FoldLayout.clearRegion(in: self)
        guard region.width > 0, region.height > 0, region != placedRegion else { return }
        placedRegion = region
        cardWidth?.constant = min(Self.maximumCardWidth, max(0, region.width - 2 * Theme.Space.xxl))
        cardOffsetX?.constant = region.midX - bounds.midX
        cardOffsetY?.constant = region.midY - bounds.midY
    }
}
