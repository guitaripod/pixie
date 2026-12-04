import UIKit

/// The card that stands where a picture is being made: a portal that opens when the request is sent, breathes while
/// the model works, and is replaced by the result, which `AssistantMessageCell` blooms out of a portal of its own
/// in the same place.
class LoadingMessageCell: ChatColumnCell {
    static let identifier = "LoadingMessageCell"
    private let container = UIView()
    private let card = SurfaceView(style: .card, cornerRadius: 24)
    private let portal = PortalView()
    private let captions = UIStackView()
    private let titleLabel = UILabel()
    private let elapsedLabel = UILabel()
    private var startedAt = Date()
    private var timer: Timer?
    private var breathTimer: Timer?
    private var hasOpened = false
    private var sizingConstraints: [NSLayoutConstraint] = []
    private static let freshRequestAge: TimeInterval = 1.5
    private static let captionsMinimumHeight: CGFloat = 170

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
    }
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    private func setupViews() {
        container.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(container)
        container.addSubview(card)
        card.contentView.addSubview(portal)
        portal.pinEdges(to: card.contentView)
        portal.layer.cornerRadius = 24

        titleLabel.apply(.headline, color: .white)
        titleLabel.textAlignment = .center
        elapsedLabel.apply(.footnote, color: UIColor(white: 1, alpha: 0.72))
        elapsedLabel.textAlignment = .center
        elapsedLabel.font = UIFont.monospacedDigitSystemFont(ofSize: elapsedLabel.font.pointSize, weight: .medium)
        elapsedLabel.adjustsFontForContentSizeCategory = true
        elapsedLabel.hideFromAccessibility()

        captions.addArrangedSubview(titleLabel)
        captions.addArrangedSubview(elapsedLabel)
        captions.translatesAutoresizingMaskIntoConstraints = false
        captions.axis = .vertical
        captions.alignment = .center
        captions.spacing = Theme.Space.xs
        card.contentView.addSubview(captions)
        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: column.topAnchor),
            container.bottomAnchor.constraint(equalTo: column.bottomAnchor),
            container.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            container.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            captions.centerXAnchor.constraint(equalTo: card.contentView.centerXAnchor),
            captions.leadingAnchor.constraint(greaterThanOrEqualTo: card.contentView.leadingAnchor, constant: Theme.Space.lg),
            captions.trailingAnchor.constraint(lessThanOrEqualTo: card.contentView.trailingAnchor, constant: -Theme.Space.lg),
            captions.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -Theme.Space.lg)
        ])
        describe(String(localized: "Generating image"), traits: .staticText)
    }

    /// A card too short to hold the words under the portal shows the portal alone; VoiceOver still says it.
    override func layoutSubviews() {
        super.layoutSubviews()
        captions.isHidden = card.bounds.height < Self.captionsMinimumHeight
    }

    /// With `actionsBeside` the card sits where the picture will, left of the room the result's
    /// column of actions takes, so the result lands in place.
    func configure(with message: ChatMessage, aspect: CGFloat, maxImageHeight: CGFloat, actionsBeside: Bool = false) {
        startedAt = message.timestamp
        titleLabel.text = String(localized: "Creating your image") + "\u{2026}"
        updateElapsed()
        NSLayoutConstraint.deactivate(sizingConstraints)
        let offset = actionsBeside ? -(AssistantMessageCell.sideActionsWidth + AssistantMessageCell.sideActionsSpacing) / 2 : 0
        sizingConstraints = sizeCard(card, in: container, aspect: aspect, maxWidth: maxImageHeight > 0 ? maxImageHeight / aspect : nil, centerOffset: offset)
    }

    /// Runs the portal only while the card is on screen: the table configures a card before it shows it, and a
    /// request that fails at once removes the card before it ever reaches the window, which left the breath in the
    /// hand going on with nothing on screen. `didMoveToWindow` starts it when the card arrives.
    func startAnimating() {
        guard window != nil else { return }
        startTimer()
        portal.start()
        openIfFresh()
    }

    /// A request sent a moment ago opens the portal from a point with a rise in the hand; a card that scrolls back
    /// into view, or a conversation opened while it waits, shows the portal already open.
    private func openIfFresh() {
        guard !hasOpened, window != nil else { return }
        hasOpened = true
        guard Date().timeIntervalSince(startedAt) < Self.freshRequestAge else { return }
        portal.open()
        PortalHaptics.shared.open()
    }

    /// Stops the clock, the portal and the breath in the hand. The table calls it when the card leaves the screen,
    /// because a removed card can stay in the table's view tree, still in the window, waiting to be reused.
    func stopAnimating() {
        stopTimer()
        portal.stop()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        stopAnimating()
        hasOpened = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stopTimer()
        } else {
            startAnimating()
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateElapsed() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        guard !Motion.isReduced else { return }
        let breath = Timer(timeInterval: PortalView.breathPeriod, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated { self.breathe() }
        }
        RunLoop.main.add(breath, forMode: .common)
        breathTimer = breath
    }

    /// One breath in the hand, or the end of the breathing once the card has left the screen.
    private func breathe() {
        guard window != nil else {
            stopTimer()
            return
        }
        PortalHaptics.shared.breath()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        breathTimer?.invalidate()
        breathTimer = nil
    }

    private func updateElapsed() {
        let seconds = max(0, Int(Date().timeIntervalSince(startedAt)))
        elapsedLabel.text = String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
