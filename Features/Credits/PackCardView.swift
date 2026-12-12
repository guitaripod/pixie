import UIKit

final class PackCardView: UIControl {
    let packId: String
    var onTap: (() -> Void)?

    var isSelectedPack: Bool = false {
        didSet {
            guard oldValue != isSelectedPack else { return }
            Motion.animate(0.2, options: [.beginFromCurrentState, .allowUserInteraction]) { self.updateSelection() }
        }
    }

    private static let ringWidth: CGFloat = 2

    private let ring = GradientView()
    private let inner = UIView()
    private let tintFill = UIView()
    private let radioView = UIImageView()
    private let priceCapsule = PriceCapsule()
    private let priceLabel = UILabel()
    private let rowSpacer = UIView()
    private let rowStack = UIStackView()

    init(pack: StorePackDisplay, badge: String?) {
        self.packId = pack.id
        super.init(frame: .zero)
        build(pack: pack, badge: badge)
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
        PointerInteractionHelper.attach(to: self, effect: .lift) { view in
            UIBezierPath(roundedRect: view.bounds, cornerRadius: Theme.Radius.lg)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func build(pack: StorePackDisplay, badge: String?) {
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = Theme.Radius.lg
        layer.cornerCurve = .continuous
        backgroundColor = Theme.Color.surface

        ring.cornerRadius = Theme.Radius.lg
        ring.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ring)
        ring.pinEdges(to: self)

        inner.backgroundColor = Theme.Color.surface
        inner.layer.cornerRadius = Theme.Radius.lg - Self.ringWidth
        inner.layer.cornerCurve = .continuous
        inner.clipsToBounds = true
        inner.isUserInteractionEnabled = false
        inner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(inner)
        inner.pinEdges(to: self, insets: UIEdgeInsets(top: Self.ringWidth, left: Self.ringWidth, bottom: Self.ringWidth, right: Self.ringWidth))

        tintFill.backgroundColor = Theme.Color.accentSoft
        tintFill.translatesAutoresizingMaskIntoConstraints = false
        inner.addSubview(tintFill)
        tintFill.pinEdges(to: inner)

        let titleLabel = UILabel()
        titleLabel.apply(.numeral(22))
        titleLabel.numberOfLines = 1
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.6
        titleLabel.text = pack.title

        let detailLabel = UILabel()
        detailLabel.apply(.subhead)
        detailLabel.numberOfLines = 0
        detailLabel.text = pack.detail

        let textStack = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        textStack.axis = .vertical
        textStack.spacing = 2

        radioView.contentMode = .scaleAspectFit
        radioView.setContentHuggingPriority(.required, for: .horizontal)
        radioView.setContentCompressionResistancePriority(.required, for: .horizontal)

        priceLabel.apply(.numeral(17))
        priceLabel.numberOfLines = 1
        priceLabel.text = pack.price
        priceLabel.translatesAutoresizingMaskIntoConstraints = false
        priceCapsule.addSubview(priceLabel)
        priceLabel.pinEdges(to: priceCapsule, insets: UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14))
        priceCapsule.setContentHuggingPriority(.required, for: .horizontal)
        priceCapsule.setContentCompressionResistancePriority(.required, for: .horizontal)

        rowStack.addArrangedSubview(radioView)
        rowStack.addArrangedSubview(textStack)
        rowStack.addArrangedSubview(rowSpacer)
        rowStack.addArrangedSubview(priceCapsule)
        rowStack.axis = .horizontal
        rowStack.spacing = Theme.Space.md
        rowStack.alignment = .center

        let content = UIStackView()
        content.axis = .vertical
        content.alignment = .fill
        content.spacing = Theme.Space.sm
        content.isUserInteractionEnabled = false
        content.translatesAutoresizingMaskIntoConstraints = false
        if let badge {
            let capsule = BadgeCapsule(text: badge, colors: packId == StorePackDisplay.plusID ? Theme.Color.gradient : Self.bestValueColors)
            let holder = UIStackView(arrangedSubviews: [capsule, UIView()])
            holder.axis = .horizontal
            content.addArrangedSubview(holder)
        }
        content.addArrangedSubview(rowStack)
        inner.addSubview(content)
        content.pinEdges(to: inner, insets: UIEdgeInsets(top: Theme.Space.md, left: Theme.Space.lg, bottom: Theme.Space.md, right: Theme.Space.lg))

        NSLayoutConstraint.activate([
            radioView.widthAnchor.constraint(equalToConstant: 26),
            radioView.heightAnchor.constraint(equalToConstant: 26),
        ])

        describeForAccessibility(pack: pack, badge: badge)
        updateSelection()
    }

    private static let bestValueColors = [UIColor(hex: 0x0B7A52), UIColor(hex: 0x12A06B)]

    /// Makes the whole card one VoiceOver button: what it is and its price, with the badge and the detail as its value.
    private func describeForAccessibility(pack: StorePackDisplay, badge: String?) {
        describe("\(pack.title), \(pack.price)", value: [badge, pack.detail].compactMap { $0 }.joined(separator: ", "), traits: .button)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: Theme.Radius.lg).cgPath
        applyContentSizeLayout()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateSelection()
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted, !Motion.isReduced else { return }
            Motion.animate(0.15, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.98, y: 0.98) : .identity
            }
        }
    }

    /// Stacks the card's columns at accessibility text sizes so the price never squeezes the pack name.
    private func applyContentSizeLayout() {
        let isAccessibilitySize = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let axis: NSLayoutConstraint.Axis = isAccessibilitySize ? .vertical : .horizontal
        guard rowStack.axis != axis else { return }
        rowStack.axis = axis
        rowStack.alignment = isAccessibilitySize ? .leading : .center
        rowSpacer.isHidden = isAccessibilitySize
    }

    private func updateSelection() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let radioConfig = UIImage.SymbolConfiguration(pointSize: 24, weight: .semibold)
        accessibilityTraits = isSelectedPack ? [.button, .selected] : .button
        ring.alpha = isSelectedPack ? 1 : 0
        tintFill.alpha = isSelectedPack ? 1 : 0
        layer.borderWidth = isSelectedPack ? 0 : 1
        layer.borderColor = Theme.Color.line.resolvedColor(with: traitCollection).cgColor
        layer.shadowColor = (isSelectedPack ? UIColor(hex: 0x6C47FF) : UIColor(hex: 0x1B0F4A)).cgColor
        layer.shadowOpacity = isDark ? (isSelectedPack ? 0.28 : 0) : (isSelectedPack ? 0.22 : 0.07)
        layer.shadowRadius = isSelectedPack ? 20 : 16
        layer.shadowOffset = CGSize(width: 0, height: isSelectedPack ? 8 : 6)
        priceCapsule.backgroundColor = isSelectedPack ? Theme.Color.accent : Theme.Color.fill
        priceLabel.textColor = isSelectedPack ? .white : Theme.Color.ink
        if isSelectedPack {
            radioView.image = UIImage(systemName: "checkmark.circle.fill", withConfiguration: radioConfig)
            radioView.tintColor = Theme.Color.accentText
        } else {
            radioView.image = UIImage(systemName: "circle", withConfiguration: radioConfig)
            radioView.tintColor = Theme.Color.inkTertiary
        }
    }
}

private final class PriceCapsule: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerCurve = .continuous
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}

private final class BadgeCapsule: UIView {
    private let gradient: GradientView
    private let label = UILabel()

    init(text: String, colors: [UIColor]) {
        gradient = GradientView(colors: colors, start: CGPoint(x: 0, y: 0.5), end: CGPoint(x: 1, y: 0.5))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerCurve = .continuous
        clipsToBounds = true
        gradient.translatesAutoresizingMaskIntoConstraints = false
        addSubview(gradient)
        gradient.pinEdges(to: self)
        label.setStyledText(text, .caption, color: .white)
        label.numberOfLines = 1
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        label.pinEdges(to: self, insets: UIEdgeInsets(top: 3, left: 10, bottom: 3, right: 10))
        hideFromAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}

