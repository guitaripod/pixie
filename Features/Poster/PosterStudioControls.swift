import PixiepocketCore
import UIKit

/// A square tile for one cast member's photo, with a line under it saying whether a face was found.
final class PosterCastSlot: UIControl {
    enum FaceCheck: Equatable {
        case unknown
        case one
        case several
        case none
    }

    static let side: CGFloat = 116
    private let imageView = UIImageView()
    private let placeholder = UIStackView()
    private let placeholderLabel = UILabel()
    private let statusLabel = UILabel()
    private let frameView = UIView()
    private let dashLayer = CAShapeLayer()
    let role: String

    init(role: String) {
        self.role = role
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        frameView.translatesAutoresizingMaskIntoConstraints = false
        frameView.isUserInteractionEnabled = false
        frameView.backgroundColor = Theme.Color.fill
        frameView.layer.cornerRadius = Theme.Radius.lg
        frameView.layer.cornerCurve = .continuous
        frameView.clipsToBounds = true
        dashLayer.fillColor = UIColor.clear.cgColor
        dashLayer.strokeColor = Theme.Color.accent.cgColor
        dashLayer.lineDashPattern = [6, 5]
        dashLayer.lineWidth = 2
        frameView.layer.addSublayer(dashLayer)
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.isHidden = true
        frameView.addSubview(imageView)
        imageView.pinEdges(to: frameView)

        let plus = UIImageView(image: UIImage(systemName: "person.crop.circle.badge.plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 30, weight: .medium)))
        plus.tintColor = Theme.Color.accentText
        plus.contentMode = .scaleAspectFit
        placeholderLabel.setStyledText(role, .subhead, color: Theme.Color.accentText, alignment: .center)
        placeholder.axis = .vertical
        placeholder.alignment = .center
        placeholder.spacing = Theme.Space.sm
        placeholder.isUserInteractionEnabled = false
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        placeholder.addArrangedSubview(plus)
        placeholder.addArrangedSubview(placeholderLabel)
        frameView.addSubview(placeholder)

        statusLabel.apply(.footnote)
        statusLabel.textAlignment = .center
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.isUserInteractionEnabled = false
        addSubview(frameView)
        addSubview(statusLabel)
        NSLayoutConstraint.activate([
            frameView.topAnchor.constraint(equalTo: topAnchor),
            frameView.centerXAnchor.constraint(equalTo: centerXAnchor),
            frameView.widthAnchor.constraint(equalToConstant: Self.side),
            frameView.heightAnchor.constraint(equalToConstant: Self.side),
            frameView.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
            placeholder.centerXAnchor.constraint(equalTo: frameView.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: frameView.centerYAnchor),
            placeholder.leadingAnchor.constraint(greaterThanOrEqualTo: frameView.leadingAnchor, constant: Theme.Space.sm),
            statusLabel.topAnchor.constraint(equalTo: frameView.bottomAnchor, constant: Theme.Space.sm),
            statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            statusLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: Self.side + Theme.Space.lg)
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        configure(photo: nil, check: .unknown)
        PointerInteractionHelper.attach(to: self, surface: frameView) { view in
            UIBezierPath(roundedRect: view.bounds, cornerRadius: Theme.Radius.lg)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        dashLayer.frame = frameView.bounds
        dashLayer.path = UIBezierPath(roundedRect: frameView.bounds.insetBy(dx: 1, dy: 1), cornerRadius: Theme.Radius.lg).cgPath
    }

    override var isHighlighted: Bool {
        didSet { frameView.alpha = isHighlighted ? 0.7 : 1 }
    }

    func configure(photo: UIImage?, check: FaceCheck) {
        imageView.image = photo
        imageView.isHidden = photo == nil
        placeholder.isHidden = photo != nil
        dashLayer.isHidden = photo != nil
        let status: String
        let color: UIColor
        switch (photo == nil, check) {
        case (true, _):
            status = String(localized: "Add a clear photo")
            color = Theme.Color.inkSecondary
        case (false, .one):
            status = String(localized: "Face found")
            color = Theme.Color.success
        case (false, .several):
            status = String(localized: "More than one face")
            color = Theme.Color.warning
        case (false, .none):
            status = String(localized: "No face found")
            color = Theme.Color.warning
        case (false, .unknown):
            status = String(localized: "Looking…")
            color = Theme.Color.inkSecondary
        }
        statusLabel.text = status
        statusLabel.textColor = color
        accessibilityLabel = role
        accessibilityValue = status
        accessibilityHint = photo == nil ? String(localized: "Picks a photo") : String(localized: "Picks another photo")
    }

    func shake() {
        let animation = CAKeyframeAnimation(keyPath: "transform.translation.x")
        animation.values = [0, -8, 8, -6, 6, -3, 0]
        animation.duration = 0.4
        frameView.layer.add(animation, forKey: "shake")
    }
}

/// A small drawing of a layout's panels and title band.
final class PosterLayoutDiagram: UIView {
    var layout: PosterLayout = .hero {
        didSet { setNeedsDisplay() }
    }
    var tint: UIColor = Theme.Color.accent {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let canvas = layout.canvasSize
        let scale = min(bounds.width / canvas.width, bounds.height / canvas.height)
        let origin = CGPoint(x: (bounds.width - canvas.width * scale) / 2, y: (bounds.height - canvas.height * scale) / 2)
        func place(_ frame: CGRect) -> CGRect {
            CGRect(x: origin.x + frame.minX * scale, y: origin.y + frame.minY * scale, width: frame.width * scale, height: frame.height * scale)
        }
        UIColor(hex: 0x07050C).setFill()
        UIBezierPath(roundedRect: place(CGRect(origin: .zero, size: canvas)), cornerRadius: 4).fill()
        for (index, slot) in layout.slots.enumerated() {
            tint.withAlphaComponent(index == 0 ? 0.95 : 0.7).setFill()
            UIBezierPath(rect: place(slot)).fill()
        }
        let band = place(layout.titleFrame).insetBy(dx: bounds.width * 0.12, dy: layout.titleFrame.height * scale * 0.32)
        UIColor(hex: 0xFF8A4C).setFill()
        UIBezierPath(roundedRect: band, cornerRadius: 2).fill()
    }
}

/// A layout choice: its drawing, its name and what it costs in edits.
final class PosterLayoutCard: UIControl {
    let layout: PosterLayout
    private let diagram = PosterLayoutDiagram()
    private let nameLabel = UILabel()
    private let costLabel = UILabel()
    private let background = UIView()

    private var diagramHeight: NSLayoutConstraint!

    init(layout: PosterLayout) {
        self.layout = layout
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        background.translatesAutoresizingMaskIntoConstraints = false
        background.isUserInteractionEnabled = false
        background.backgroundColor = Theme.Color.surface
        background.layer.cornerRadius = Theme.Radius.md
        background.layer.cornerCurve = .continuous
        background.layer.borderWidth = 2
        addSubview(background)
        background.pinEdges(to: self)
        diagram.layout = layout
        diagram.translatesAutoresizingMaskIntoConstraints = false
        diagram.isUserInteractionEnabled = false
        nameLabel.setStyledText(layout.displayName, .subhead, color: Theme.Color.ink, alignment: .center)
        nameLabel.numberOfLines = 1
        nameLabel.adjustsFontSizeToFitWidth = true
        nameLabel.minimumScaleFactor = 0.7
        costLabel.setStyledText(EditPrice.label(edits: layout.panelCount), .footnote, alignment: .center)
        costLabel.numberOfLines = 1
        costLabel.adjustsFontSizeToFitWidth = true
        let stack = UIStackView(arrangedSubviews: [diagram, nameLabel, costLabel])
        stack.axis = .vertical
        stack.spacing = Theme.Space.xs
        stack.setCustomSpacing(Theme.Space.sm, after: diagram)
        stack.isUserInteractionEnabled = false
        addSubview(stack)
        stack.pinEdges(to: self, insets: UIEdgeInsets(top: Theme.Space.md, left: Theme.Space.sm, bottom: Theme.Space.md, right: Theme.Space.sm))
        diagramHeight = diagram.heightAnchor.constraint(equalToConstant: 78)
        diagramHeight.isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = layout.displayName
        accessibilityValue = EditPrice.label(edits: layout.panelCount)
        setChosen(false)
        PointerInteractionHelper.attach(to: self) { view in
            UIBezierPath(roundedRect: view.bounds, cornerRadius: Theme.Radius.md)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setChosen(_ chosen: Bool) {
        background.layer.borderColor = (chosen ? Theme.Color.accent : Theme.Color.line).resolvedColor(with: traitCollection).cgColor
        background.backgroundColor = chosen ? Theme.Color.accentSoft : Theme.Color.surface
        diagram.tint = chosen ? Theme.Color.accent : Theme.Color.inkTertiary
        accessibilityTraits = chosen ? [.button, .selected] : .button
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.7 : 1 }
    }

    /// Draws the layout taller in a wider card, so two big cells on a phone or the cover show the poster
    /// rather than a stamp floating in the middle of them.
    override func layoutSubviews() {
        super.layoutSubviews()
        let wanted = min(132, max(78, (bounds.width - Theme.Space.sm * 2) * 0.62))
        guard abs(diagramHeight.constant - wanted) > 0.5 else { return }
        diagramHeight.constant = wanted
    }
}

/// The four layout choices in one row when the window gives every card its width, and two by two when it
/// does not, so a name is never squeezed into a card narrower than its words.
final class PosterLayoutGrid: UIStackView {
    private let cards: [PosterLayoutCard]
    private var columns = 0

    init(cards: [PosterLayoutCard]) {
        self.cards = cards
        super.init(frame: .zero)
        axis = .vertical
        spacing = Theme.Space.sm
        arrange(columns: cards.count)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, !cards.isEmpty else { return }
        let fitted = Int((bounds.width + Theme.Space.sm) / (Self.minimumCardWidth + Theme.Space.sm))
        let fourAcross = fitted >= cards.count && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let wanted = min(cards.count, fourAcross ? cards.count : 2)
        guard wanted != columns else { return }
        arrange(columns: wanted)
    }

    private func arrange(columns: Int) {
        let columns = max(1, columns)
        self.columns = columns
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        stride(from: 0, to: cards.count, by: columns).forEach { start in
            let row = UIStackView(arrangedSubviews: Array(cards[start..<min(start + columns, cards.count)]))
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = Theme.Space.sm
            if row.arrangedSubviews.count < columns {
                row.addArrangedSubview(UIView())
            }
            addArrangedSubview(row)
        }
    }

    private static let minimumCardWidth: CGFloat = 120
}

/// A scene choice; once chosen it shows which slot it fills.
final class PosterSceneChip: UIControl {
    let scene: PosterScene
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let badge = UILabel()
    private let background = UIView()

    init(scene: PosterScene) {
        self.scene = scene
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        background.translatesAutoresizingMaskIntoConstraints = false
        background.isUserInteractionEnabled = false
        background.layer.cornerRadius = Theme.Radius.md
        background.layer.cornerCurve = .continuous
        background.layer.borderWidth = 1.5
        addSubview(background)
        background.pinEdges(to: self)
        iconView.image = UIImage(systemName: scene.symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .body, scale: .medium))
        iconView.contentMode = .scaleAspectFit
        iconView.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.apply(.subhead, color: Theme.Color.ink)
        titleLabel.text = scene.title
        titleLabel.numberOfLines = 2
        badge.font = .systemFont(ofSize: 13, weight: .bold)
        badge.textColor = .white
        badge.textAlignment = .center
        badge.backgroundColor = Theme.Color.accent
        badge.layer.cornerRadius = 11
        badge.clipsToBounds = true
        badge.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([badge.widthAnchor.constraint(equalToConstant: 22), badge.heightAnchor.constraint(equalToConstant: 22)])
        let row = UIStackView(arrangedSubviews: [iconView, titleLabel, badge])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Space.sm
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.pinEdges(to: self, insets: UIEdgeInsets(top: Theme.Space.md, left: Theme.Space.md, bottom: Theme.Space.md, right: Theme.Space.md))
        heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
        isAccessibilityElement = true
        accessibilityLabel = scene.title
        setOrder(nil)
        PointerInteractionHelper.attach(to: self) { view in
            UIBezierPath(roundedRect: view.bounds, cornerRadius: Theme.Radius.md)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The slot this scene fills, counted from one, or nil when it is not chosen.
    func setOrder(_ order: Int?) {
        let chosen = order != nil
        badge.isHidden = !chosen
        badge.text = order.map(String.init)
        background.backgroundColor = chosen ? Theme.Color.accentSoft : Theme.Color.surface
        background.layer.borderColor = (chosen ? Theme.Color.accent : Theme.Color.line).resolvedColor(with: traitCollection).cgColor
        iconView.tintColor = chosen ? Theme.Color.accentText : Theme.Color.inkSecondary
        accessibilityTraits = chosen ? [.button, .selected] : .button
        accessibilityValue = order.map { String(localized: "Scene \($0)") }
    }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.7 : 1 }
    }
}

/// Equal capsule choices, used for the cast, the title lettering and the layout on the poster screen. They sit in one
/// row when every title fits, wrap into rows of two when a translation is too long for that, and take a row each when
/// even two would clip at the person's text size.
final class PosterChoiceRow: UIStackView {
    var onChoose: ((Int) -> Void)?
    private var buttons: [UIButton] = []
    private var columns = 0

    init(titles: [String], symbols: [String?] = []) {
        super.init(frame: .zero)
        axis = .vertical
        spacing = Theme.Space.sm
        for (index, title) in titles.enumerated() {
            var configuration = UIButton.Configuration.filled()
            configuration.cornerStyle = .capsule
            configuration.title = title
            if symbols.indices.contains(index), let symbol = symbols[index] {
                configuration.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(scale: .small))
                configuration.imagePadding = 6
            }
            configuration.titleLineBreakMode = .byTruncatingTail
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
            let button = UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
                HapticManager.shared.selectionChanged()
                self?.select(index)
                self?.onChoose?(index)
            })
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            buttons.append(button)
        }
        arrange(columns: buttons.count)
        select(0)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        let widest = buttons.map { $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width }.max() ?? 0
        let fitsInOne = widest * CGFloat(buttons.count) + Theme.Space.sm * CGFloat(buttons.count - 1) <= bounds.width
        let fitsInTwo = widest * 2 + Theme.Space.sm <= bounds.width
        let wanted = fitsInOne ? buttons.count : (fitsInTwo ? min(2, buttons.count) : 1)
        if wanted != columns {
            arrange(columns: wanted)
        }
    }

    private func arrange(columns: Int) {
        self.columns = columns
        arrangedSubviews.forEach { $0.removeFromSuperview() }
        stride(from: 0, to: buttons.count, by: max(1, columns)).forEach { start in
            let row = UIStackView(arrangedSubviews: Array(buttons[start..<min(start + columns, buttons.count)]))
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = Theme.Space.sm
            if row.arrangedSubviews.count < columns {
                row.addArrangedSubview(UIView())
            }
            addArrangedSubview(row)
        }
    }

    func select(_ index: Int) {
        for (position, button) in buttons.enumerated() {
            var configuration = button.configuration
            let chosen = position == index
            configuration?.baseBackgroundColor = chosen ? Theme.Color.accent : Theme.Color.fill
            configuration?.baseForegroundColor = chosen ? .white : Theme.Color.ink
            button.configuration = configuration
            button.accessibilityTraits = chosen ? [.button, .selected] : .button
        }
    }

    /// Keeps the chosen look while locked, dimming the row instead of greying every choice out.
    func setEnabled(_ enabled: Bool) {
        isUserInteractionEnabled = enabled
        alpha = enabled ? 1 : 0.55
        for button in buttons {
            if enabled {
                button.accessibilityTraits.remove(.notEnabled)
            } else {
                button.accessibilityTraits.insert(.notEnabled)
            }
        }
    }
}
