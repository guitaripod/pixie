import UIKit

struct StarterPrompt: Hashable {
    let icon: String
    let text: String
}

enum StarterPrompts {
    static let all: [StarterPrompt] = [
        StarterPrompt(icon: "bolt.fill", text: String(localized: "Cyberpunk anime portrait, neon rain")),
        StarterPrompt(icon: "snowflake", text: String(localized: "Cozy cabin in the snow, watercolor")),
        StarterPrompt(icon: "cup.and.saucer.fill", text: String(localized: "Minimal logo for a coffee brand")),
        StarterPrompt(icon: "shoe.fill", text: String(localized: "Product photo of sneakers on white")),
        StarterPrompt(icon: "sun.horizon.fill", text: String(localized: "Retro 80s synthwave sunset")),
        StarterPrompt(icon: "cat.fill", text: String(localized: "Cute cat astronaut sticker, transparent background"))
    ]
}

final class StarterChipView: UIVisualEffectView {
    private static let horizontalPadding: CGFloat = 16
    private static let verticalPadding: CGFloat = 11
    private static let iconSpacing: CGFloat = 9

    private let label = UILabel()
    private let icon: UIImageView
    private let text: String

    init(prompt: StarterPrompt, accent: UIColor, action: @escaping () -> Void) {
        self.text = prompt.text
        self.icon = UIImageView(image: UIImage(systemName: prompt.icon) ?? UIImage(systemName: "sparkles"))
        super.init(effect: nil)
        translatesAutoresizingMaskIntoConstraints = false
        layer.cornerRadius = 21
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        clipsToBounds = true
        contentView.backgroundColor = Theme.Color.surface
        applyBorder()

        icon.tintColor = accent
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)

        label.apply(.subhead, color: Theme.Color.ink)
        label.text = prompt.text

        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Self.iconSpacing
        stack.isUserInteractionEnabled = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        let button = UIButton(type: .custom, primaryAction: UIAction { _ in action() })
        button.translatesAutoresizingMaskIntoConstraints = false
        button.accessibilityLabel = prompt.text
        button.layer.cornerRadius = 21
        button.layer.cornerCurve = .continuous
        PointerInteractionHelper.attach(to: button)
        contentView.addSubview(button)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.verticalPadding),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.verticalPadding),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.horizontalPadding),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.horizontalPadding),
            button.topAnchor.constraint(equalTo: contentView.topAnchor),
            button.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            button.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        let setHighlighted: (Bool) -> Void = { [weak self] highlighted in
            Motion.animate(highlighted ? 0.1 : 0.2) {
                self?.alpha = highlighted ? 0.55 : 1
                self?.transform = highlighted && !Motion.isReduced ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
        button.addAction(UIAction { _ in setHighlighted(true) }, for: .touchDown)
        button.addAction(UIAction { _ in setHighlighted(false) }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyBorder()
    }

    private func applyBorder() {
        layer.borderColor = Theme.Color.line.resolvedColor(with: traitCollection).cgColor
    }

    /// The size the pill asks for at `maxWidth`, wrapping its words when they do not fit on one
    /// line; `fillsWidth` gives every pill of a grid the same cell width instead of its own.
    func measure(maxWidth: CGFloat, fillsWidth: Bool = false) -> CGSize {
        let font = label.font ?? .preferredFont(forTextStyle: .subheadline)
        let iconSize = icon.intrinsicContentSize
        let chrome = Self.horizontalPadding * 2 + iconSize.width + Self.iconSpacing
        let available = max(1, maxWidth - chrome)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let singleLine = (text as NSString).size(withAttributes: attributes)
        if !fillsWidth, ceil(singleLine.width) <= available {
            setPreferredMaxLayoutWidth(ceil(singleLine.width))
            return CGSize(
                width: ceil(chrome + singleLine.width),
                height: ceil(max(singleLine.height, iconSize.height)) + Self.verticalPadding * 2
            )
        }
        let bounding = (text as NSString).boundingRect(
            with: CGSize(width: available, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes,
            context: nil
        )
        setPreferredMaxLayoutWidth(available)
        return CGSize(
            width: maxWidth,
            height: ceil(max(bounding.height, iconSize.height)) + Self.verticalPadding * 2
        )
    }

    private func setPreferredMaxLayoutWidth(_ width: CGFloat) {
        guard abs(label.preferredMaxLayoutWidth - width) > 0.5 else { return }
        label.preferredMaxLayoutWidth = width
    }
}

final class WrappingChipsView: UIView {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8
    /// How many equal columns the chips stand in. One column wraps them by their own widths, the
    /// way a phone does; more columns give a wide pane a grid that fills it.
    var columns = 1 {
        didSet {
            guard columns != oldValue else { return }
            setNeedsLayout()
        }
    }

    private var chips: [StarterChipView] = []
    private lazy var heightConstraint: NSLayoutConstraint = {
        let constraint = heightAnchor.constraint(equalToConstant: 0)
        constraint.priority = UILayoutPriority(999)
        constraint.isActive = true
        return constraint
    }()

    func setChips(_ views: [StarterChipView]) {
        chips.forEach { $0.removeFromSuperview() }
        chips = views
        views.forEach { addSubview($0) }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = layout(for: bounds.width, applying: true)
        if abs(heightConstraint.constant - height) > 0.5 {
            heightConstraint.constant = height
        }
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        CGSize(width: size.width, height: layout(for: size.width, applying: false))
    }

    private func chipSize(_ chip: StarterChipView, maxWidth: CGFloat, fillsWidth: Bool) -> CGSize {
        chip.measure(maxWidth: maxWidth, fillsWidth: fillsWidth)
    }

    private func layout(for width: CGFloat, applying: Bool) -> CGFloat {
        guard width > 0, !chips.isEmpty else { return 0 }
        guard columns > 1 else { return layoutFlow(for: width, applying: applying) }
        return layoutColumns(for: width, applying: applying)
    }

    /// Equal cells across the row, each pill taking its cell's width so the grid lines up; the row
    /// is as tall as its tallest pill and every cell is as tall as the pill in it.
    private func layoutColumns(for width: CGFloat, applying: Bool) -> CGFloat {
        let count = min(columns, chips.count)
        let cellWidth = ((width - horizontalSpacing * CGFloat(count - 1)) / CGFloat(count)).rounded(.down)
        guard cellWidth > 0 else { return 0 }
        let rowCount = (chips.count + count - 1) / count
        var sizes: [CGSize] = []
        sizes.reserveCapacity(chips.count)
        var rowHeights = [CGFloat](repeating: 0, count: rowCount)
        for (index, chip) in chips.enumerated() {
            let size = chipSize(chip, maxWidth: cellWidth, fillsWidth: true)
            sizes.append(size)
            rowHeights[index / count] = max(rowHeights[index / count], size.height)
        }
        var offsets = [CGFloat](repeating: 0, count: rowCount)
        var y: CGFloat = 0
        for row in 0..<rowCount {
            offsets[row] = y
            y += rowHeights[row] + (row == rowCount - 1 ? 0 : verticalSpacing)
        }
        if applying {
            let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
            for (index, chip) in chips.enumerated() {
                let x = CGFloat(index % count) * (cellWidth + horizontalSpacing)
                chip.frame = CGRect(
                    x: isRTL ? width - x - cellWidth : x,
                    y: offsets[index / count],
                    width: cellWidth,
                    height: sizes[index].height
                )
            }
        }
        return y
    }

    private func layoutFlow(for width: CGFloat, applying: Bool) -> CGFloat {
        var rows: [[StarterChipView]] = [[]]
        var rowWidths: [CGFloat] = [0]
        for chip in chips {
            let chipWidth = chipSize(chip, maxWidth: width, fillsWidth: false).width
            let isFirstInRow = rows[rows.count - 1].isEmpty
            let needed = isFirstInRow ? chipWidth : rowWidths[rowWidths.count - 1] + horizontalSpacing + chipWidth
            if needed > width && !isFirstInRow {
                rows.append([chip])
                rowWidths.append(chipWidth)
            } else {
                rows[rows.count - 1].append(chip)
                rowWidths[rowWidths.count - 1] = needed
            }
        }
        var y: CGFloat = 0
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        for (index, row) in rows.enumerated() {
            var rowHeight: CGFloat = 0
            var x = ((width - rowWidths[index]) / 2).rounded()
            for chip in row {
                let size = chipSize(chip, maxWidth: width, fillsWidth: false)
                if applying {
                    chip.frame = CGRect(
                        x: isRTL ? width - x - size.width : x,
                        y: y,
                        width: size.width,
                        height: size.height
                    )
                }
                x += size.width + horizontalSpacing
                rowHeight = max(rowHeight, size.height)
            }
            y += rowHeight + (index == rows.count - 1 ? 0 : verticalSpacing)
        }
        return y
    }
}

final class ChatEmptyStateView: UIView {
    var onPromptSelected: ((String) -> Void)?

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private let glyphContainer = UIView()
    private let chipsContainer = WrappingChipsView()
    private let bottomFade = EdgeFadeView(edge: .bottom)
    private let haptics = HapticManager.shared
    private static let horizontalInset: CGFloat = 24
    private static let minimumChipWidth: CGFloat = 230
    private static let shortHeight: CGFloat = 380
    private static let maximumColumns = 3

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// A wide pane gets several chip columns and a short one gives up the decorative badge, so the
    /// six starter prompts spread over a Duo window instead of stacking in one narrow phone column.
    override func layoutSubviews() {
        super.layoutSubviews()
        updateResponsiveLayout()
    }

    private func updateResponsiveLayout() {
        let height = scrollView.frame.height
        let width = min(scrollView.frame.width - Self.horizontalInset * 2, Theme.Width.form)
        guard width > 0 else { return }
        let columns = max(1, min(Self.maximumColumns, Int(((width + chipsContainer.horizontalSpacing) / Self.minimumChipWidth).rounded(.down))))
        if chipsContainer.columns != columns {
            chipsContainer.columns = columns
        }
        let hidesGlyph = height < Self.shortHeight
        if glyphContainer.isHidden != hidesGlyph {
            glyphContainer.isHidden = hidesGlyph
        }
        let overflows = contentStack.frame.height + Self.horizontalInset * 2 > height
        if bottomFade.isHidden != !overflows {
            bottomFade.isHidden = !overflows
        }
    }

    private func setupUI() {
        backgroundColor = .clear

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.keyboardDismissMode = .interactive
        addSubview(scrollView)
        bottomFade.alpha = 1
        bottomFade.isHidden = true
        addSubview(bottomFade)

        glyphContainer.translatesAutoresizingMaskIntoConstraints = false
        let glyph = IconBadge(symbol: "sparkles", size: 64)
        glyph.hideFromAccessibility()
        glyphContainer.hideFromAccessibility()
        glyphContainer.addSubview(glyph)
        NSLayoutConstraint.activate([
            glyph.topAnchor.constraint(equalTo: glyphContainer.topAnchor),
            glyph.bottomAnchor.constraint(equalTo: glyphContainer.bottomAnchor),
            glyph.centerXAnchor.constraint(equalTo: glyphContainer.centerXAnchor)
        ])

        let titleLabel = UILabel()
        titleLabel.setStyledText(String(localized: "What will you make today?"), .title, alignment: .center)

        let subtitleLabel = UILabel()
        subtitleLabel.setStyledText(String(localized: "Describe an image below, or start from one of these."), .callout, alignment: .center)
        subtitleLabel.accessibilityHint = String(localized: "Swipe to see more ideas")
        scrollView.accessibilityHint = String(localized: "Swipe to see more ideas")

        chipsContainer.translatesAutoresizingMaskIntoConstraints = false
        chipsContainer.setChips(StarterPrompts.all.map(makeChip))

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 12
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(glyphContainer)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(subtitleLabel)
        contentStack.addArrangedSubview(chipsContainer)
        contentStack.setCustomSpacing(18, after: glyphContainer)
        contentStack.setCustomSpacing(6, after: titleLabel)
        contentStack.setCustomSpacing(28, after: subtitleLabel)
        scrollView.addSubview(contentStack)

        let centering = contentStack.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor)
        centering.priority = .defaultHigh

        let columnWidth = contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Self.horizontalInset * 2)
        columnWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomFade.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomFade.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomFade.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomFade.heightAnchor.constraint(equalToConstant: Theme.Space.xl),
            contentStack.topAnchor.constraint(greaterThanOrEqualTo: scrollView.contentLayoutGuide.topAnchor, constant: 24),
            contentStack.bottomAnchor.constraint(lessThanOrEqualTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: scrollView.contentLayoutGuide.leadingAnchor, constant: Self.horizontalInset),
            contentStack.trailingAnchor.constraint(lessThanOrEqualTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -Self.horizontalInset),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: Theme.Width.form),
            columnWidth,
            centering,
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            scrollView.contentLayoutGuide.heightAnchor.constraint(greaterThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor)
        ])
    }

    private func makeChip(_ prompt: StarterPrompt) -> StarterChipView {
        StarterChipView(prompt: prompt, accent: Theme.Color.accentText) { [weak self] in
            self?.haptics.impact(.click)
            self?.onPromptSelected?(prompt.text)
        }
    }

}

