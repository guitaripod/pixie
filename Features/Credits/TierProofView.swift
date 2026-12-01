import UIKit

/// Proof that a pack buys a different picture: one prompt rendered on the free chain, on Standard and on Max.
/// Switching the segment switches the picture and the price together, so the choice is made by looking at the thing
/// being sold rather than by reading a table of credits. It lives on its own sheet so the store itself stays a store.
final class TierProofView: UIView {

    /// The starter pack as StoreKit prices it, once the store knows it.
    struct Pack {
        let edits: Int
        let price: String
    }

    private struct Tier {
        let name: String
        let image: String
        let accessibilityName: String
    }

    private static let prompt = String(localized: "“a Tokyo street in the rain, flying cars, anime”")

    private let tiers = [
        Tier(name: String(localized: "Free"), image: "tier_free_cyber", accessibilityName: String(localized: "Free tier picture")),
        Tier(name: String(localized: "Standard"), image: "tier_standard_cyber", accessibilityName: String(localized: "Standard tier picture")),
        Tier(name: String(localized: "Max"), image: "tier_max_cyber", accessibilityName: String(localized: "Max tier picture")),
    ]

    var pack: Pack? {
        didSet { showCaption() }
    }

    private let titleLabel = UILabel()
    private let promptLabel = UILabel()
    private let imageView = UIImageView()
    private let captionLabel = UILabel()
    private lazy var picker: UISegmentedControl = {
        let control = UISegmentedControl(items: tiers.map(\.name))
        control.selectedSegmentIndex = 0
        control.selectedSegmentTintColor = Theme.Color.accent
        control.setTitleTextAttributes([.foregroundColor: Theme.Color.ink], for: .normal)
        control.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .selected)
        control.addTarget(self, action: #selector(changed), for: .valueChanged)
        control.accessibilityHint = String(localized: "Shows the same prompt on each tier")
        return control
    }()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        titleLabel.apply(.title2, color: Theme.Color.ink)
        titleLabel.text = String(localized: "Same prompt. Every tier.")
        titleLabel.accessibilityTraits = .header
        titleLabel.numberOfLines = 0

        promptLabel.apply(.footnote, color: Theme.Color.inkTertiary)
        promptLabel.text = Self.prompt
        promptLabel.numberOfLines = 0

        imageView.image = UIImage(named: tiers[0].image)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = Theme.Radius.md
        imageView.layer.cornerCurve = .continuous
        imageView.isAccessibilityElement = true

        captionLabel.apply(.callout, color: Theme.Color.ink)
        captionLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [titleLabel, promptLabel, picker, imageView, captionLabel])
        stack.axis = .vertical
        stack.spacing = Theme.Space.md
        stack.setCustomSpacing(Theme.Space.lg, after: promptLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stack)
        stack.pinEdges(to: self)

        imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: 1).isActive = true

        showCaption()
        #if DEBUG
        if let raw = ProcessInfo.processInfo.environment["PX_TIER_SEGMENT"], let segment = Int(raw), (0..<tiers.count).contains(segment) {
            picker.selectedSegmentIndex = segment
            changed()
        }
        #endif
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func changed() {
        let tier = tiers[max(0, min(tiers.count - 1, picker.selectedSegmentIndex))]
        imageView.image = UIImage(named: tier.image)
        showCaption()
    }

    /// The line under the picture: what one picture costs on the tier in view.
    private func showCaption() {
        let index = max(0, min(tiers.count - 1, picker.selectedSegmentIndex))
        let caption: String
        switch index {
        case 1 where pack != nil:
            caption = String(localized: "Standard · one edit a picture · \(pack?.edits ?? 0) edits for \(pack?.price ?? "")")
        case 1:
            caption = String(localized: "Standard · one edit a picture, from a pack")
        case 2:
            caption = String(localized: "Max · five edits a picture, the finest detail")
        default:
            caption = String(localized: "Free · one picture a day for your first week")
        }
        captionLabel.text = caption
        imageView.accessibilityLabel = tiers[index].accessibilityName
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
            String(localized: "Make it \($0.edits) pictures · \($0.price)")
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
        foot.text = String(localized: "Nine pictures made the entire free week's bill. The paid tiers are the ones you keep.")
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
        titleLabel.text = String(localized: "Same prompt. Every tier.")
        titleLabel.numberOfLines = 0

        subtitleLabel.apply(.caption, color: Theme.Color.inkSecondary)
        subtitleLabel.text = String(localized: "See free, Standard and Max side by side")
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
        accessibilityLabel = String(localized: "Same prompt, every tier")
        accessibilityHint = String(localized: "Shows free, Standard and Max side by side")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.72 : 1 }
    }
}
