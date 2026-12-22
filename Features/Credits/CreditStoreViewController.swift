import Combine
import MidgarCommerce
import MidgarCore
import UIKit

final class CreditStoreViewController: UIViewController {

    private let viewModel = CreditsViewModel()
    private let shortfall: Int?
    private let poster: PosterOffer?
    private let placement: MidgarSignal.Placement
    private var tierProofPack: TierProofView.Pack?
    private lazy var tierProofTeaser: TierProofTeaser = {
        let teaser = TierProofTeaser()
        teaser.addTarget(self, action: #selector(showTierProof), for: .touchUpInside)
        return teaser
    }()
    private let purchaseManager = CreditPurchaseManager.shared
    private var cancellables = Set<AnyCancellable>()
    private var packs: [StorePackDisplay] = []
    private var selectedPackId = StorePackDisplay.plusID {
        didSet {
            if hasChosenPack, selectedPackId != oldValue { hero?.pulse() }
        }
    }
    private var hasChosenPack = false
    private var plus: StorePackDisplay?
    private var hasPlus = false
    private var isConfirmingPurchase = false
    private var isPurchasing = false
    private var packsState = PacksState.loading
    private var packsTimeoutTask: Task<Void, Never>?
    private var appliedBarInset: CGFloat = 0
    private var barConstraints: [NSLayoutConstraint] = []
    private var barColumn: ColumnContainer?
    private var isBarInline = false
    private var isCompactHeader = false
    private var appliedPackColumns = 0

    private enum PacksState {
        case loading
        case failed
        case loaded
    }

    private static let packsLoadTimeout: UInt64 = 10_000_000_000
    private static let dismissDelay: TimeInterval = 1.1
    private static let voiceOverDismissDelay: TimeInterval = 2.5
    private static let skeletonCardCount = 5
    private static let shortSheetHeight: CGFloat = 700
    private static let tallSheetHeight: CGFloat = 780
    private static let posterPreviewHeight: CGFloat = 196
    private static let shortPosterPreviewHeight: CGFloat = 150
    private static let pageMaxWidth: CGFloat = 760
    private static let packGridMinWidth: CGFloat = 600
    private var posterPreviewConstraint: NSLayoutConstraint?

    private var hasNotedShown = false
    private var modelRegionObserver: ModelFeatureObservation?

    init(shortfall: Int? = nil, poster: PosterOffer? = nil, placement: MidgarSignal.Placement = .entry) {
        self.shortfall = shortfall
        self.poster = poster
        self.placement = shortfall == nil ? placement : .limit
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Opens the store; `shortfall` is how many edits the request in hand is short of, `poster` the Movie Poster it
    /// would finish, and `placement` what brought the person here when nothing falls short: a button they pressed,
    /// unless the caller says otherwise.
    static func present(
        from presenter: UIViewController,
        shortfall: Int? = nil,
        poster: PosterOffer? = nil,
        placement: MidgarSignal.Placement = .entry
    ) {
        guard ModelFeatures.isAvailable else {
            presentUnavailable(from: presenter)
            return
        }
        let store = CreditStoreViewController(shortfall: shortfall, poster: poster, placement: placement)
        let navigation = UINavigationController(rootViewController: store)
        navigation.modalPresentationStyle = ModalPresentation.style(for: presenter)
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = Theme.Radius.sheet
        }
        presenter.present(navigation, animated: true)
    }

    /// Where model features do not work the packs and Plus are not offered at all; the neutral line stands in for them.
    private static func presentUnavailable(from presenter: UIViewController) {
        let alert = UIAlertController(title: nil, message: MidgarModelRegion.unavailableMessage, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        presenter.present(alert, animated: true)
    }

    private lazy var scrollView = ColumnScrollView(maxWidth: CreditStoreViewController.pageMaxWidth, spacing: Theme.Space.md, topInset: Theme.Space.sm, bottomInset: Theme.Space.xl)

    private lazy var headerBadge = IconBadge(symbol: "sparkles", size: 64, symbolScale: 0.5)

    /// The poster being finished, tilted like a print on a table, in place of the badge.
    private lazy var posterPreview: UIView = {
        let art = UIImageView(image: poster?.preview)
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = 8
        art.layer.cornerCurve = .continuous
        art.translatesAutoresizingMaskIntoConstraints = false
        let holder = UIView()
        holder.translatesAutoresizingMaskIntoConstraints = false
        holder.layer.shadowColor = UIColor(hex: 0x1B0F4A).cgColor
        holder.layer.shadowOpacity = 0.35
        holder.layer.shadowRadius = 16
        holder.layer.shadowOffset = CGSize(width: 0, height: 8)
        holder.transform = CGAffineTransform(rotationAngle: -0.035)
        holder.addSubview(art)
        art.pinEdges(to: holder)
        let size = poster?.preview?.size ?? CGSize(width: 4, height: 5)
        let height = holder.heightAnchor.constraint(equalToConstant: Self.posterPreviewHeight)
        posterPreviewConstraint = height
        NSLayoutConstraint.activate([
            height,
            holder.widthAnchor.constraint(equalTo: holder.heightAnchor, multiplier: size.width / max(size.height, 1))
        ])
        holder.hideFromAccessibility()
        return holder
    }()

    /// The person's own pictures on the stage, unless the store is led by the poster it would finish or the system
    /// has no stage, where the badge stays.
    private lazy var hero: (any CreditStoreHeroArt)? = poster?.preview == nil ? CreditStoreStage.hero() : nil

    private var headerArt: UIView {
        if let hero { return hero }
        return poster?.preview == nil ? headerBadge : posterPreview
    }

    private lazy var headerStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [headerArt, titleLabel, subtitleLabel, balancePill])
        stack.axis = .vertical
        stack.spacing = Theme.Space.sm
        stack.alignment = .center
        stack.setCustomSpacing(Theme.Space.lg, after: headerArt)
        stack.setCustomSpacing(Theme.Space.lg, after: subtitleLabel)
        return stack
    }()

    private lazy var titleLabel: UILabel = {
        let label = UILabel()
        label.setStyledText(poster == nil ? String(localized: "Edits") : String(localized: "Finish Your Poster"), .title, alignment: .center)
        label.accessibilityTraits = .header
        return label
    }()

    private lazy var subtitleLabel: UILabel = {
        let label = UILabel()
        let text = poster == nil
            ? String(localized: "Plus every week, or a pack\nthat never expires.")
            : String(localized: "Plus paints \(PosterOffer.postersPerPlusWeek) posters every week. A pack of edits finishes this one too.")
        label.setStyledText(text, .callout, alignment: .center)
        return label
    }()

    private lazy var balancePill: CreditPill = {
        let pill = CreditPill()
        pill.isUserInteractionEnabled = false
        pill.accessibilityTraits = .staticText
        pill.isHidden = true
        return pill
    }()

    private lazy var packsStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Theme.Space.md
        return stack
    }()

    private lazy var skeletonStack: UIStackView = {
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = Theme.Space.md
        for _ in 0..<Self.skeletonCardCount {
            let card = ShimmerView()
            card.layer.cornerRadius = Theme.Radius.lg
            card.translatesAutoresizingMaskIntoConstraints = false
            card.heightAnchor.constraint(equalToConstant: 92).isActive = true
            card.hideFromAccessibility()
            stack.addArrangedSubview(card)
        }
        stack.describe(String(localized: "Loading…"), traits: .staticText)
        return stack
    }()

    private lazy var failedState: StateView = {
        let state = StateView(
            symbol: "exclamationmark.icloud.fill",
            title: String(localized: "Couldn't load the store"),
            actionTitle: String(localized: "Retry"),
            colors: [UIColor(hex: 0xFF9F43), UIColor(hex: 0xFF6F61)]
        ) { [weak self] in
            self?.retryPacks()
        }
        state.isHidden = true
        return state
    }()

    private lazy var perksLabel: UILabel = {
        let label = UILabel()
        label.setStyledText(String(localized: "Packs never expire  ·  Standard and Max  ·  No account required"), .footnote, color: Theme.Color.inkTertiary, alignment: .center)
        return label
    }()

    private lazy var ctaButton: PixieButton = {
        let button = PixieButton(style: .primary, size: .large, title: String(localized: "Loading…")) { [weak self] in
            self?.purchaseSelectedPack()
        }
        button.isEnabled = false
        return button
    }()

    private lazy var ctaNoteLabel: UILabel = {
        let label = UILabel()
        label.apply(.footnote, color: Theme.Color.inkSecondary)
        label.textAlignment = .center
        return label
    }()

    private lazy var footerStack: UIStackView = {
        let privacy = PixieButton(style: .plain, size: .small, title: String(localized: "Privacy")) { [weak self] in
            self?.open(url: AboutSettings.privacyPolicyURL.absoluteString)
        }
        let terms = PixieButton(style: .plain, size: .small, title: String(localized: "Terms")) { [weak self] in
            self?.open(url: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
        }
        privacy.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        terms.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let dot = UILabel()
        dot.apply(.footnote, color: Theme.Color.inkTertiary)
        dot.text = "·"
        dot.hideFromAccessibility()
        let stack = UIStackView(arrangedSubviews: [privacy, dot, terms])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Theme.Space.xs
        return stack
    }()

    private lazy var barStack: UIStackView = {
        let stack = UIStackView(arrangedSubviews: [ctaButton, ctaNoteLabel, footerStack])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Space.xs
        stack.setCustomSpacing(Theme.Space.sm, after: ctaButton)
        stack.translatesAutoresizingMaskIntoConstraints = false
        ctaButton.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        ctaNoteLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }()

    private lazy var bottomBar: UIVisualEffectView = {
        let bar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        bar.translatesAutoresizingMaskIntoConstraints = false
        let hairline = HairlineView()
        bar.contentView.addSubview(hairline)
        let column = ColumnContainer(in: bar.contentView, maxWidth: CreditStoreViewController.pageMaxWidth, top: Theme.Space.md, bottom: 0)
        barColumn = column
        column.addSubview(barStack)
        barConstraints = [
            barStack.topAnchor.constraint(equalTo: column.topAnchor),
            barStack.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            barStack.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            barStack.bottomAnchor.constraint(equalTo: bar.contentView.safeAreaLayoutGuide.bottomAnchor, constant: -Theme.Space.xs),
        ]
        NSLayoutConstraint.activate(barConstraints + [
            hairline.topAnchor.constraint(equalTo: bar.contentView.topAnchor),
            hairline.leadingAnchor.constraint(equalTo: bar.contentView.leadingAnchor),
            hairline.trailingAnchor.constraint(equalTo: bar.contentView.trailingAnchor),
        ])
        return bar
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.canvas
        configureNavigationBar()
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "clock.arrow.circlepath"),
            primaryAction: UIAction { [weak self] _ in
                self?.navigationController?.pushViewController(CreditsMainViewController(), animated: true)
            }
        )
        navigationItem.leftBarButtonItem?.accessibilityLabel = String(localized: "Edits & Usage")
        layoutUI()
        buildHeader()
        modelRegionObserver = ModelFeatureObservation { [weak self] in
            guard !ModelFeatures.isAvailable else { return }
            self?.dismiss(animated: true)
        }
        #if DEBUG
        if DemoMode.isActive {
            applyDemoPacks()
            return
        }
        #endif
        bind()
        viewModel.refresh()
        loadPacks()
    }

    deinit {
        packsTimeoutTask?.cancel()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        noteShownOnce()
        #if DEBUG
        if ProcessInfo.processInfo.environment["PX_TIER_PROOF"] == "1", presentedViewController == nil {
            showTierProof()
        }
        #endif
    }

    /// Counts the store as shown once per presentation, with what brought the person here.
    private func noteShownOnce() {
        guard !hasNotedShown else { return }
        hasNotedShown = true
        MidgarPaywallMoments.noteShown(placement: placement)
        if poster != nil {
            MidgarSignals.noteScreen("poster_unlock", feature: true)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        placePurchaseBar()
        updateScrollInsets()
        reflowPacks()
    }

    private var isShortSheet: Bool { view.bounds.height < Self.shortSheetHeight }

    /// The width the packs and the purchase bar get after the margins, capped the way the scroll view
    /// caps its column.
    private var pageWidth: CGFloat {
        let safeWidth = view.safeAreaLayoutGuide.layoutFrame.width
        let width = safeWidth - 2 * Theme.screenMargin(for: traitCollection)
        return min(max(0, width), Self.pageMaxWidth)
    }

    private func packColumns(for width: CGFloat) -> Int {
        width >= Self.packGridMinWidth ? 2 : 1
    }

    /// Rebuilds the rows when the window changes width enough to change the grid, so a fold back to
    /// the cover never leaves half-width cards behind, and never mid-purchase, where it would replace
    /// the confirmation on the button.
    private func reflowPacks() {
        guard packsState == .loaded, !isPurchasing, !isConfirmingPurchase else { return }
        let columns = packColumns(for: pageWidth)
        guard columns != appliedPackColumns else { return }
        reloadPacks()
    }

    /// In a short sheet the badge and tagline give way so the packs get the room, and below a tall one the poster
    /// being finished is drawn smaller.
    private func applyHeaderDensity() {
        posterPreviewConstraint?.constant = view.bounds.height < Self.tallSheetHeight ? Self.shortPosterPreviewHeight : Self.posterPreviewHeight
        isCompactHeader = isShortSheet
        headerArt.isHidden = isCompactHeader && poster?.preview == nil
        subtitleLabel.isHidden = isCompactHeader
    }

    /// At accessibility text sizes and in short sheets the purchase controls would cover most of the screen, so they scroll with the packs instead of sticking.
    private func placePurchaseBar() {
        applyHeaderDensity()
        let shouldInline = traitCollection.preferredContentSizeCategory.isAccessibilityCategory || isShortSheet
        guard shouldInline != isBarInline, let barColumn else { return }
        isBarInline = shouldInline
        NSLayoutConstraint.deactivate(barConstraints)
        barStack.removeFromSuperview()
        bottomBar.isHidden = shouldInline
        if shouldInline {
            scrollView.column.addArrangedSubview(barStack)
        } else {
            barColumn.addSubview(barStack)
            NSLayoutConstraint.activate(barConstraints)
        }
    }

    /// Lets the pack list scroll under the purchase bar and stop just above it.
    private func updateScrollInsets() {
        let inset = isBarInline ? 0 : max(0, bottomBar.frame.height - view.safeAreaInsets.bottom)
        guard inset != appliedBarInset else { return }
        appliedBarInset = inset
        scrollView.contentInset.bottom = inset
        scrollView.verticalScrollIndicatorInsets.bottom = inset
    }

    private func configureNavigationBar() {
        if #available(iOS 26.0, *) { return }
        let standard = UINavigationBarAppearance()
        standard.configureWithOpaqueBackground()
        standard.backgroundColor = Theme.Color.canvas
        standard.shadowColor = .clear
        let edge = UINavigationBarAppearance()
        edge.configureWithTransparentBackground()
        navigationItem.standardAppearance = standard
        navigationItem.scrollEdgeAppearance = edge
    }

    private func layoutUI() {
        view.addSubview(scrollView)
        view.addSubview(bottomBar)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            bottomBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func buildHeader() {
        let column = scrollView.column
        column.addArrangedSubview(headerStack)
        column.setCustomSpacing(Theme.Space.xl, after: headerStack)

        if let shortfall, shortfall > 0, poster == nil {
            column.addArrangedSubview(makeShortfallBanner(shortfall))
        }

        column.addArrangedSubview(tierProofTeaser)
        column.setCustomSpacing(Theme.Space.lg, after: tierProofTeaser)

        column.addArrangedSubview(skeletonStack)
        column.addArrangedSubview(failedState)
        column.addArrangedSubview(packsStack)
        column.addArrangedSubview(perksLabel)
        column.setCustomSpacing(Theme.Space.lg, after: packsStack)
        applyPacksState()
    }

    @objc private func showTierProof() {
        let proof = TierProofViewController(pack: tierProofPack) { [weak self] in
            guard let self else { return }
            self.select(packId: PixiePacks.starter.id)
            self.scrollToPacks()
        }
        let navigation = UINavigationController(rootViewController: proof)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = Theme.Radius.sheet
        }
        present(navigation, animated: true)
    }

    /// Brings the packs back into view after the proof sheet hands the person over, with the starter pack chosen.
    private func scrollToPacks() {
        view.layoutIfNeeded()
        let rect = packsStack.convert(packsStack.bounds, to: scrollView)
        scrollView.scrollRectToVisible(rect.insetBy(dx: 0, dy: -Theme.Space.lg), animated: true)
    }

    private func makeShortfallBanner(_ shortfall: Int) -> UIView {
        let card = SurfaceView(style: .tinted(Theme.Color.warning.withAlphaComponent(0.16)), cornerRadius: Theme.Radius.lg)
        let icon = UIImageView(image: UIImage(systemName: "exclamationmark.circle.fill"))
        icon.tintColor = Theme.Color.warning
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.hideFromAccessibility()
        let label = UILabel()
        label.apply(.subhead, color: Theme.Color.ink)
        label.text = String(localized: "You need \(EditPrice.label(edits: shortfall)) more for this.")
        let stack = UIStackView(arrangedSubviews: [icon, label])
        stack.axis = .horizontal
        stack.spacing = Theme.Space.md
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(stack)
        stack.pinEdges(to: card.contentView, insets: UIEdgeInsets(top: Theme.Space.md, left: Theme.Space.lg, bottom: Theme.Space.md, right: Theme.Space.lg))
        card.describe(label.text ?? "", traits: .staticText)
        return card
    }

    private func showBalance(_ edits: Int) {
        balancePill.isHidden = false
        balancePill.configure(
            amount: edits,
            kind: "edits",
            format: EditPrice.label(edits:),
            isLow: edits < CreditsViewModel.lowEditsThreshold,
            accessibilityLabel: String(localized: "Current balance: \(EditPrice.label(edits: edits))"),
            hint: nil
        )
    }

    private func bind() {
        viewModel.$balance
            .receive(on: DispatchQueue.main)
            .sink { [weak self] balance in
                guard let self, let balance else { return }
                self.showBalance(EditPrice.edits(of: balance))
                self.applyPlusHeld(balance.edits?.premium != nil)
            }
            .store(in: &cancellables)

        purchaseManager.getCreditPacksWithPricing()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] packsWithPricing in
                guard let self, !packsWithPricing.isEmpty else { return }
                self.packsTimeoutTask?.cancel()
                let balance = CreditBalanceStore.shared.balance
                self.packs = packsWithPricing.map {
                    let edits = EditPrice.edits(inCredits: $0.creditPack.credits + $0.creditPack.bonusCredits, balance: balance)
                    return .pack(
                        id: $0.creditPack.id,
                        edits: edits,
                        price: $0.localizedPrice,
                        perEdit: StorePackDisplay.perEditPrice(of: $0.product, edits: edits)
                    )
                }
                self.tierProofPack = self.packs
                    .first(where: { $0.id == PixiePacks.starter.id })
                    .map { TierProofView.Pack(edits: $0.edits, price: $0.price) }
                self.reloadPacks()
            }
            .store(in: &cancellables)

        purchaseManager.$plusProduct
            .receive(on: DispatchQueue.main)
            .sink { [weak self] product in
                self?.plus = product.map { StorePackDisplay.plus(price: $0.displayPrice) }
                if self?.packsState == .loaded { self?.reloadPacks() }
            }
            .store(in: &cancellables)
    }

    private func loadPacks() {
        packsState = .loading
        applyPacksState()
        packsTimeoutTask?.cancel()
        packsTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.packsLoadTimeout)
            guard !Task.isCancelled else { return }
            self?.failPacksIfStillEmpty()
        }
        Task {
            await purchaseManager.fetchCreditPacks()
            if purchaseManager.creditPacks.isEmpty {
                failPacksIfStillEmpty()
            } else if purchaseManager.offers.isEmpty {
                await purchaseManager.fetchOffers()
            }
            if purchaseManager.plusProduct == nil {
                await purchaseManager.fetchPlus()
            }
        }
    }

    private func failPacksIfStillEmpty() {
        guard packs.isEmpty, packsState != .failed else { return }
        packsTimeoutTask?.cancel()
        packsState = .failed
        applyPacksState()
        HapticsManager.shared.notification(.error)
        Announce.say(String(localized: "Couldn't load the store"))
    }

    private func retryPacks() {
        HapticsManager.shared.selection()
        loadPacks()
    }

    /// Shows shimmering cards while packs load, the error state with Retry when they cannot, and the pack list and purchase button once loaded.
    private func applyPacksState() {
        let isFailed = packsState == .failed
        skeletonStack.isHidden = packsState != .loading
        failedState.isHidden = !isFailed
        packsStack.isHidden = packsState != .loaded
        perksLabel.isHidden = isFailed
        ctaButton.isHidden = isFailed
        ctaNoteLabel.isHidden = isFailed || ctaNoteLabel.text == nil
    }

    /// Rebuilds the cards when the balance says Plus started or ended after they were laid out, so a Plus card is never
    /// on screen while `choices` leaves it out, where tapping it would neither change the button nor buy anything.
    private func applyPlusHeld(_ held: Bool) {
        guard held != hasPlus else { return }
        hasPlus = held
        if packsState == .loaded && !isConfirmingPurchase { reloadPacks() }
    }

    /// Plus first while the person does not hold it, then the packs. Plus stays the selected choice until the person
    /// picks another, even when its product arrives after the packs.
    private var choices: [StorePackDisplay] {
        (hasPlus ? [] : [plus].compactMap { $0 }) + packs
    }

    private func reloadPacks() {
        packsState = .loaded
        applyPacksState()
        packsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let choices = choices
        if !hasChosenPack, !isPurchasing, !isConfirmingPurchase, choices.contains(where: \.isPlus) {
            selectedPackId = StorePackDisplay.plusID
        } else if choices.first(where: { $0.id == selectedPackId }) == nil {
            selectedPackId = choices.first?.id ?? selectedPackId
        }
        let columns = packColumns(for: pageWidth)
        appliedPackColumns = columns
        let cards = choices.map { pack -> PackCardView in
            let card = PackCardView(pack: pack, badge: badge(for: pack.id))
            card.isSelectedPack = pack.id == selectedPackId
            card.onTap = { [weak self] in self?.select(packId: pack.id) }
            return card
        }
        addPackRows(cards, columns: columns)
        updateCTA()
    }

    /// Lays the choices out in rows of `columns`: the wide inner display compares the packs two at a
    /// time, while the cover and the short cover-in-landscape keep one whole row for each pack.
    private func addPackRows(_ cards: [PackCardView], columns: Int) {
        for start in stride(from: 0, to: cards.count, by: columns) {
            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .fill
            row.distribution = .fillEqually
            row.spacing = Theme.Space.md
            for card in cards[start..<min(start + columns, cards.count)] {
                row.addArrangedSubview(card)
            }
            for _ in row.arrangedSubviews.count..<columns {
                row.addArrangedSubview(emptyPackSlot())
            }
            packsStack.addArrangedSubview(row)
        }
    }

    /// Holds the empty half of a last row so its one card stays as wide as the cards above it.
    private func emptyPackSlot() -> UIView {
        let slot = UIView()
        slot.isUserInteractionEnabled = false
        slot.hideFromAccessibility()
        return slot
    }

    private var packCards: [PackCardView] {
        packsStack.arrangedSubviews
            .compactMap { $0 as? UIStackView }
            .flatMap(\.arrangedSubviews)
            .compactMap { $0 as? PackCardView }
    }

    private func badge(for packId: String) -> String? {
        switch packId {
        case StorePackDisplay.plusID: return String(localized: "BEST VALUE")
        case "basic": return String(localized: "MOST POPULAR")
        default: return nil
        }
    }

    private func select(packId: String) {
        guard !isPurchasing else { return }
        HapticsManager.shared.selection()
        hasChosenPack = true
        selectedPackId = packId
        for card in packCards {
            card.isSelectedPack = card.packId == packId
            if card.packId == packId, UIAccessibility.isVoiceOverRunning {
                Announce.layoutChanged(card)
            }
        }
        updateCTA()
    }

    private func updateCTA() {
        guard let pack = choices.first(where: { $0.id == selectedPackId }) else { return }
        if pack.isPlus {
            ctaButton.title = String(localized: "Subscribe · \(String(localized: "\(pack.price)/week"))")
            ctaNoteLabel.text = String(localized: "\(pack.edits) edits every week and ideas for the photos you pick. Renews weekly until you cancel in Settings.")
        } else {
            ctaButton.title = String(localized: "Get \(pack.title) · \(pack.price)")
            ctaNoteLabel.text = String(localized: "One-time purchase · Never expires")
        }
        ctaNoteLabel.isHidden = false
        ctaButton.isUserInteractionEnabled = true
        ctaButton.isEnabled = true
    }

    private func purchaseSelectedPack() {
        guard let pack = choices.first(where: { $0.id == selectedPackId }), !isPurchasing else { return }
        HapticsManager.shared.impact(.medium)
        isPurchasing = true
        ctaButton.isLoading = true
        Announce.say(String(localized: "Processing purchase"))

        if pack.isPlus {
            subscribeToPlus()
            return
        }
        Task {
            do {
                let outcome = try await purchaseManager.purchaseCreditPack(id: pack.id)
                endPurchase()
                show(outcome)
            } catch {
                endPurchase()
                showPurchaseFailure(error)
            }
        }
    }

    private func subscribeToPlus() {
        guard let scene = view.window?.windowScene else {
            endPurchase()
            return
        }
        Task {
            do {
                let result = try await purchaseManager.purchasePlus(confirmIn: scene)
                endPurchase()
                showPlus(result)
            } catch {
                endPurchase()
                showPurchaseFailure(error)
            }
        }
    }

    private func showPlus(_ result: MidgarPurchaseResult) {
        switch result {
        case .purchased:
            HapticsManager.shared.notification(.success)
            let note = String(localized: "Welcome to Plus: \(PixiePacks.plusWeeklyEdits) edits every week.")
            Announce.say(note)
            ctaButton.title = String(localized: "You have Plus")
            ctaNoteLabel.text = note
            ctaButton.isUserInteractionEnabled = false
            isConfirmingPurchase = true
            dismissAfterPurchase()
        case .pending:
            updateCTA()
            let note = String(localized: "Waiting for approval. Plus starts as soon as it is approved.")
            ctaNoteLabel.text = note
            Announce.say(note)
        case .cancelled:
            updateCTA()
        }
    }

    private func endPurchase() {
        isPurchasing = false
        ctaButton.isLoading = false
    }

    /// A credited pack shows what arrived and the new balance; a paid pack mako has not credited yet says the credits
    /// arrive shortly, and the balance follows the credit on its own; a purchase waiting for approval says so; a
    /// cancelled one leaves the button as it was.
    private func show(_ outcome: CreditPurchaseOutcome) {
        switch outcome {
        case .credited(let credits, let newBalance):
            HapticsManager.shared.notification(.success)
            let added = EditPrice.label(edits: EditPrice.edits(inCredits: credits, balance: CreditBalanceStore.shared.balance))
            let total = EditPrice.label(edits: EditPrice.edits(inCredits: newBalance, balance: CreditBalanceStore.shared.balance))
            Announce.say(String(localized: "\(added) added"))
            ctaButton.title = String(localized: "Added \(added)")
            ctaNoteLabel.text = String(localized: "New balance: \(total)")
            ctaButton.isUserInteractionEnabled = false
            isConfirmingPurchase = true
            Task { await viewModel.loadBalance() }
            dismissAfterPurchase()
        case .creditPending:
            HapticsManager.shared.notification(.success)
            let note = String(localized: "Your edits arrive shortly. No need to buy again.")
            Announce.say(note)
            ctaButton.title = String(localized: "Purchase received")
            ctaNoteLabel.text = note
            ctaButton.isUserInteractionEnabled = false
            isConfirmingPurchase = true
            dismissAfterPurchase()
        case .awaitingApproval:
            updateCTA()
            let note = String(localized: "Waiting for approval. Your edits arrive as soon as it is approved.")
            ctaNoteLabel.text = note
            Announce.say(note)
        case .cancelled:
            updateCTA()
        }
    }

    private func showPurchaseFailure(_ error: Error) {
        updateCTA()
        HapticsManager.shared.notification(.error)
        let alert = UIAlertController(title: String(localized: "Purchase Failed"), message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    /// Closes the store shortly after a purchase, leaving VoiceOver time to read the confirmation first.
    private func dismissAfterPurchase() {
        let celebration = hero?.celebrate() ?? 0
        let delay = max(UIAccessibility.isVoiceOverRunning ? Self.voiceOverDismissDelay : Self.dismissDelay, celebration)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.dismiss(animated: true)
        }
    }

    private func open(url: String) {
        guard let url = URL(string: url) else { return }
        UIApplication.shared.open(url)
    }

    #if DEBUG
    private func applyDemoPacks() {
        showBalance(DemoContent.balanceEdits)
        plus = .plus(price: PixiePacks.plusListPrice)
        packs = PixiePacks.offered.map {
            .pack(id: $0.id, edits: $0.totalCredits / EditPrice.fallbackCreditsPerEdit, price: $0.listPrice, perEdit: nil)
        }
        reloadPacks()
    }
    #endif
}
