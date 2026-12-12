import UIKit

/// Proof that a pack buys a different picture: one prompt, the free chain on the left and Max on the right. There is no
/// middle: the choice the store sells is "keep what the week gives you" or "buy the picture you pictured", and a third
/// column only blurs it. It lives on its own sheet so the store itself stays a store.
final class TierProofView: UIView {

    /// The starter pack as StoreKit prices it, once the store knows it.
    struct Pack {
        let edits: Int
        let price: String
    }

    var pack: Pack? {
        didSet { captionLabel.text = Self.caption(pack: pack) }
    }

    private let titleLabel = UILabel()
    private let promptLabel = UILabel()
    private let captionLabel = UILabel()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.apply(.title2, color: Theme.Color.ink)
        titleLabel.text = String(localized: "Same prompt. Free and Max.")
        titleLabel.accessibilityTraits = .header
        titleLabel.numberOfLines = 0

        promptLabel.apply(.footnote, color: Theme.Color.inkTertiary)
        promptLabel.text = String(localized: "“Cyberpunk cityscape with neon lights, flying cars, rain. Anime, cel shading.”")
        promptLabel.numberOfLines = 0

        let free = TierProofView.tile(
            image: "tier_free_cyber",
            pill: String(localized: "Free"),
            caption: String(localized: "One a day for your first week")
        )
        let max = TierProofView.tile(
            image: "tier_max_cyber",
            pill: String(localized: "Max"),
            caption: String(localized: "Five edits a picture, the finest detail")
        )
        let row = UIStackView(arrangedSubviews: [free, max])
        row.axis = .horizontal
        row.spacing = Theme.Space.md
        row.distribution = .fillEqually
        row.alignment = .top

        captionLabel.apply(.callout, color: Theme.Color.ink)
        captionLabel.numberOfLines = 0
        captionLabel.text = Self.caption(pack: nil)

        let stack = UIStackView(arrangedSubviews: [titleLabel, promptLabel, row, captionLabel])
        stack.axis = .vertical
        stack.spacing = Theme.Space.md
        stack.setCustomSpacing(Theme.Space.lg, after: promptLabel)
        stack.setCustomSpacing(Theme.Space.lg, after: row)
        stack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stack)
        stack.pinEdges(to: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// One side of the comparison: the picture, its tier over it, and what that tier costs.
    private static func tile(image: String, pill: String, caption: String) -> UIView {
        let picture = UIImageView(image: UIImage(named: image))
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        picture.layer.cornerRadius = Theme.Radius.md
        picture.layer.cornerCurve = .continuous
        picture.translatesAutoresizingMaskIntoConstraints = false
        picture.heightAnchor.constraint(equalTo: picture.widthAnchor).isActive = true

        let badge = TierProofView.pill(pill)
        badge.translatesAutoresizingMaskIntoConstraints = false
        picture.addSubview(badge)
        NSLayoutConstraint.activate([
            badge.topAnchor.constraint(equalTo: picture.topAnchor, constant: Theme.Space.sm),
            badge.leadingAnchor.constraint(equalTo: picture.leadingAnchor, constant: Theme.Space.sm),
        ])

        let label = UILabel()
        label.apply(.footnote, color: Theme.Color.inkSecondary)
        label.text = caption
        label.numberOfLines = 0

        let column = UIStackView(arrangedSubviews: [picture, label])
        column.axis = .vertical
        column.spacing = Theme.Space.sm
        column.isAccessibilityElement = true
        column.accessibilityTraits = .staticText
        column.accessibilityLabel = "\(pill). \(caption)"
        return column
    }

    /// The tier's name over its picture, in the app's own pill shape.
    private static func pill(_ text: String) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor(white: 0, alpha: 0.55)
        container.layer.cornerRadius = 11
        container.layer.cornerCurve = .continuous

        let label = UILabel()
        label.apply(.caption, color: .white)
        label.text = text
        label.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(label)
        label.pinEdges(to: container, insets: UIEdgeInsets(top: 4, left: 9, bottom: 4, right: 9))
        container.isAccessibilityElement = false
        return container
    }

    /// What the pair means in one line, priced by whatever the store knows.
    private static func caption(pack: Pack?) -> String {
        guard let pack else {
            return String(localized: "Faces, hands and lettering are where the free picture gives up.")
        }
        return String(localized: "Faces, hands and lettering are where the free picture gives up. \(pack.edits) edits for \(pack.price), five a picture.")
    }
}

/// The proof on its own sheet, reachable from the store without taking the store's first screen away from the packs.
final class TierProofViewController: UIViewController {
    private let proof = TierProofView()
    private let onChoose: (() -> Void)?

    init(pack: TierProofView.Pack?, onChoose: (() -> Void)? = nil) {
        self.onChoose = onChoose
        super.init(nibName: nil, bundle: nil)
        proof.pack = pack
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.canvas
        title = String(localized: "What a pack buys")
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: String(localized: "Done"),
            style: .done,
            target: self,
            action: #selector(close)
        )

        let chooseTitle = proof.pack.map {
            String(localized: "Get \($0.edits) edits · \($0.price)")
        } ?? String(localized: "See the packs")
        let choose = PixieButton(style: .primary, size: .large, title: chooseTitle) { [weak self] in
            self?.choose()
        }
        choose.accessibilityIdentifier = "tierProof.choose"

        let bar = UIView()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.backgroundColor = Theme.Color.canvas
        bar.addSubview(choose)
        choose.pinEdges(to: bar, insets: UIEdgeInsets(top: Theme.Space.md, left: Theme.screenMargin(for: traitCollection), bottom: Theme.Space.md, right: Theme.screenMargin(for: traitCollection)))

        let scroll = ColumnScrollView(spacing: Theme.Space.md, topInset: Theme.Space.xl, bottomInset: Theme.Space.lg)
        view.addSubview(scroll)
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        let column = scroll.column
        column.addArrangedSubview(proof)

        let foot = UILabel()
        foot.apply(.footnote, color: Theme.Color.inkTertiary)
        foot.textAlignment = .center
        foot.numberOfLines = 0
        foot.text = String(localized: "Both pictures are real output from this app: one prompt, run on the free tier and on Max.")
        column.addArrangedSubview(foot)
        column.setCustomSpacing(Theme.Space.xl, after: proof)
    }

    @objc private func close() {
        dismiss(animated: true)
    }

    private func choose() {
        dismiss(animated: true) { [onChoose] in
            onChoose?()
        }
    }
}

/// The store's way in: a row that says what the sheet holds, with the Max picture as its thumbnail.
final class TierProofTeaser: UIControl {
    private let card = SurfaceView(style: .card)
    private let thumb = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        card.isUserInteractionEnabled = false
        card.layer.shadowOpacity = 0
        addSubview(card)
        card.pinEdges(to: self)

        thumb.image = UIImage(named: "tier_max_cyber")
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.layer.cornerRadius = Theme.Radius.sm
        thumb.layer.cornerCurve = .continuous
        thumb.hideFromAccessibility()

        titleLabel.apply(.headline, color: Theme.Color.ink)
        titleLabel.text = String(localized: "Same prompt. Free and Max.")
        titleLabel.numberOfLines = 0

        subtitleLabel.apply(.caption, color: Theme.Color.inkSecondary)
        subtitleLabel.text = String(localized: "See what the pack buys, next to the free week")
        subtitleLabel.numberOfLines = 0

        let text = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        text.axis = .vertical
        text.spacing = 2

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = Theme.Color.inkTertiary
        chevron.contentMode = .center
        chevron.hideFromAccessibility()

        let row = UIStackView(arrangedSubviews: [thumb, text, chevron])
        row.axis = .horizontal
        row.spacing = Theme.Space.md
        row.alignment = .center
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false

        card.contentView.addSubview(row)
        row.pinEdges(to: card.contentView, insets: UIEdgeInsets(top: Theme.Space.md, left: Theme.Space.md, bottom: Theme.Space.md, right: Theme.Space.md))

        thumb.widthAnchor.constraint(equalToConstant: 44).isActive = true
        thumb.heightAnchor.constraint(equalToConstant: 44).isActive = true
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = String(localized: "Same prompt, free and Max")
        accessibilityHint = String(localized: "Shows the free week next to what a pack buys")
        PointerInteractionHelper.attach(to: self) { view in
            UIBezierPath(roundedRect: view.bounds, cornerRadius: Theme.Radius.lg)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.72 : 1 }
    }
}
