import UIKit

enum CloudAIConsent {
    private static let key = "cloudAIConsentGranted"

    static var isGranted: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func grant() {
        UserDefaults.standard.set(true, forKey: key)
    }

    static var disclosure: String {
        String(localized: "Pixie sends your prompts and any photos you attach to Google Gemini and OpenAI to create your images. Automated moderation checks every request. Your results are saved to your private gallery on Pixie's servers until you delete them or your account. You can withdraw consent anytime in Settings.")
    }

    /// Withdraws the consent to cloud AI as a whole, the agreement to photo ideas with it.
    static func withdraw() {
        UserDefaults.standard.set(false, forKey: key)
        PhotoIdeasConsent.withdraw()
    }
}

final class AIConsentViewController: UIViewController {
    var onContinue: (() -> Void)?
    var onDeclined: (() -> Void)?

    private static let sheetMaximumWidth: CGFloat = 620
    private static let contentMaximumWidth: CGFloat = 520
    private static let sheetPadding: CGFloat = 24

    private var drawsSheetPanel = false
    private var sheetWidth: NSLayoutConstraint?
    private var sheetCentre: NSLayoutConstraint?
    private var sheetTopLimit: NSLayoutConstraint?
    private var sheetBottomPadding: NSLayoutConstraint?
    private var contentLeading: NSLayoutConstraint?
    private var contentTrailing: NSLayoutConstraint?
    private var placedRegion: CGRect = .null

    /// On a window where the system's own sheet would be sized from the display and hang off its
    /// side, the consent is drawn as a sheet over the chat instead of as a full page: the chat
    /// stays visible behind a dimmer, and the panel is sized from the window it is in.
    static func presentIfNeeded(from presenter: UIViewController, onContinue: @escaping () -> Void, onDeclined: (() -> Void)? = nil) -> Bool {
        guard !CloudAIConsent.isGranted else { return false }
        let consent = AIConsentViewController()
        consent.onContinue = onContinue
        consent.onDeclined = onDeclined
        let style = ModalPresentation.style(for: presenter)
        if style == .fullScreen {
            consent.drawsSheetPanel = true
            consent.modalPresentationStyle = .overFullScreen
        } else {
            consent.modalPresentationStyle = style
            if let sheet = consent.sheetPresentationController {
                sheet.detents = [.large()]
                sheet.prefersGrabberVisible = true
                sheet.preferredCornerRadius = Theme.Radius.sheet
            }
        }
        presenter.present(consent, animated: true)
        return true
    }

    private lazy var iconBadge = IconBadge(symbol: "cloud.fill", size: 64, symbolScale: 0.46)

    private lazy var titleLabel: UILabel = {
        let label = UILabel()
        label.setStyledText(String(localized: "Made with cloud AI"), .title, alignment: .center)
        label.accessibilityTraits = .header
        return label
    }()

    private lazy var bodyLabel: UILabel = {
        let label = UILabel()
        label.setStyledText(CloudAIConsent.disclosure, .body, color: Theme.Color.inkSecondary, alignment: .center)
        label.lineBreakMode = .byWordWrapping
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        return label
    }()

    private lazy var continueButton = PixieButton(style: .primary, size: .large, title: String(localized: "Continue")) { [weak self] in
        CloudAIConsent.grant()
        HapticsManager.shared.notification(.success)
        self?.dismiss(animated: true) {
            self?.onContinue?()
        }
    }

    private lazy var cancelButton = PixieButton(style: .plain, size: .medium, title: String(localized: "Not now")) { [weak self] in
        self?.dismiss(animated: true)
    }

    /// The icon, title and disclosure read as one card, so VoiceOver speaks the whole
    /// disclosure in one go instead of stopping at each piece.
    private lazy var disclosureCard: UIStackView = {
        let heading = UIStackView(arrangedSubviews: [iconBadge, titleLabel])
        heading.axis = .vertical
        heading.alignment = .center
        heading.spacing = Theme.Space.md
        heading.setCustomSpacing(Theme.Space.lg, after: iconBadge)
        let card = UIStackView(arrangedSubviews: [heading, bodyLabel])
        card.axis = .vertical
        card.alignment = .fill
        card.spacing = Theme.Space.md
        let title = titleLabel.text ?? ""
        card.describe("\(title). \(CloudAIConsent.disclosure)")
        return card
    }()

    private lazy var cancelFootnote: UILabel = {
        let label = UILabel()
        label.setStyledText(String(localized: "Pixie asks again before your first image."), .footnote, color: Theme.Color.inkTertiary, alignment: .center)
        return label
    }()

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed, !CloudAIConsent.isGranted {
            onDeclined?()
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let stack = makeContent()
        if drawsSheetPanel {
            buildSheetPanel(containing: stack)
        } else {
            view.backgroundColor = Theme.Color.surfaceRaised
            CenteredScrollContent.make(containing: stack, in: view, horizontalInset: Theme.Space.xxl)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        placeSheet()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        sheetBottomPadding?.constant = -(Self.sheetPadding + view.safeAreaInsets.bottom)
        placeSheet()
    }

    private func makeContent() -> UIStackView {
        let stack = UIStackView(arrangedSubviews: [disclosureCard, continueButton, cancelButton, cancelFootnote])
        stack.axis = .vertical
        stack.spacing = Theme.Space.sm
        stack.alignment = .center
        stack.setCustomSpacing(Theme.Space.xxl, after: disclosureCard)
        stack.setCustomSpacing(0, after: cancelButton)
        stack.translatesAutoresizingMaskIntoConstraints = false
        continueButton.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        disclosureCard.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        cancelFootnote.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    /// Draws the panel over the visible chat: a dimmer, and a sheet that hugs its content, rides
    /// the bottom edge, and scrolls inside once the window is too short for the words.
    private func buildSheetPanel(containing stack: UIStackView) {
        view.backgroundColor = .clear

        let dimming = UIView()
        dimming.backgroundColor = Theme.Color.backdrop.withAlphaComponent(0.36)
        dimming.isAccessibilityElement = false
        dimming.translatesAutoresizingMaskIntoConstraints = false
        dimming.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(declineFromBackdrop)))
        view.addSubview(dimming)
        dimming.pinEdges(to: view)

        let panel = UIView()
        panel.backgroundColor = Theme.Color.surfaceRaised
        panel.layer.cornerRadius = Theme.Radius.sheet
        panel.layer.cornerCurve = .continuous
        panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        panel.clipsToBounds = true
        panel.accessibilityViewIsModal = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = false
        scroll.showsVerticalScrollIndicator = true
        scroll.contentInsetAdjustmentBehavior = .never // duo-audit:ignore the panel writes its own bottom padding from the safe area
        panel.addSubview(scroll)
        scroll.addSubview(stack)

        let width = panel.widthAnchor.constraint(equalToConstant: Self.sheetMaximumWidth)
        let centre = panel.centerXAnchor.constraint(equalTo: view.centerXAnchor)
        let topLimit = panel.topAnchor.constraint(greaterThanOrEqualTo: view.topAnchor, constant: Theme.Space.lg)
        let contentWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Self.sheetPadding)
        contentWidth.priority = .defaultHigh
        let bottomPadding = stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Self.sheetPadding)
        bottomPadding.constant = -(Self.sheetPadding + view.safeAreaInsets.bottom)
        let leading = scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor)
        let trailing = scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: panel.topAnchor),
            leading,
            trailing,
            scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor),

            panel.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            width,
            centre,
            topLimit,

            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: Self.sheetPadding),
            bottomPadding,
            stack.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: Self.contentMaximumWidth),
            contentWidth,
        ])

        let hug = panel.heightAnchor.constraint(equalTo: scroll.contentLayoutGuide.heightAnchor)
        hug.priority = UILayoutPriority(999)
        hug.isActive = true

        sheetWidth = width
        sheetCentre = centre
        sheetTopLimit = topLimit
        sheetBottomPadding = bottomPadding
        contentLeading = leading
        contentTrailing = trailing
    }

    /// Places the panel from the window's own bounds and safe area every pass: on the cover the
    /// panel spans the window with its words inside the safe area, a window wider than the sheet
    /// keeps a centred column, and an open fold keeps the panel on one page.
    private func placeSheet() {
        guard drawsSheetPanel, let sheetWidth, let sheetCentre, let sheetTopLimit,
              let contentLeading, let contentTrailing else { return }
        let region = FoldLayout.clearRegion(in: view)
        guard region.width > 0, region.height > 0, region != placedRegion else { return }
        placedRegion = region
        let isFolded = FoldGeometry.activeFold(in: view) != nil
        let windowWidth = view.bounds.width
        let width = isFolded ? min(Self.sheetMaximumWidth, region.width) : min(Self.sheetMaximumWidth, windowWidth)
        let centreX = isFolded ? region.midX : windowWidth / 2
        sheetWidth.constant = width
        sheetCentre.constant = centreX - windowWidth / 2
        sheetTopLimit.constant = region.minY + Theme.Space.lg
        let panelMinX = centreX - width / 2
        contentLeading.constant = max(0, region.minX - panelMinX)
        contentTrailing.constant = -max(0, panelMinX + width - region.maxX)
    }

    @objc private func declineFromBackdrop() {
        dismiss(animated: true)
    }

    /// The drawn panel has no sheet for VoiceOver's two-finger scrub to close, so the scrub
    /// declines the way the backdrop does.
    override func accessibilityPerformEscape() -> Bool {
        guard drawsSheetPanel else { return super.accessibilityPerformEscape() }
        dismiss(animated: true)
        return true
    }
}
