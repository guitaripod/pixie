import Combine
import MidgarCore
import PixiepocketCore
import UIKit

/// The poster being painted and then finished: panels land one by one, any panel can be reshot or given another
/// scene, the layout and lettering change for free, and the result saves, shares or becomes a video. Scenes the
/// person's edits do not reach are drawn sealed, and Finish My Poster opens the store and paints them once it pays.
final class PosterBoardViewController: UIViewController {
    private var project: PosterProject
    private let cast: [UIImage]
    private var pendingSlots: [Int]
    private var imagesByFile: [String: UIImage] = [:]
    private var facesByFile: [String: [CGRect]] = [:]
    private var activeSlot: Int?
    private var declinedSlots: Set<Int> = []
    private var shootTotal = 0
    private var shootDone = 0
    private var renderTicket = 0
    private let shoot = PosterShoot()
    private var shootingSlots: Set<Int> = []
    private var sealedSlots: Set<Int> = []
    private var teaser: UIImage?
    private var teaserFile: String?
    private var awaitsUnlock = false
    private var portal: PortalView?
    private var portalSlot: Int?
    private var isOpeningStore = false
    private var balanceObserver: AnyCancellable?
    #if DEBUG
    private var demoSealedSlots: Set<Int>?
    #endif

    private let scrollView = UIScrollView()
    private let outer = UIStackView()
    private var widthLimit: NSLayoutConstraint?
    private var tallInColumn: NSLayoutConstraint?
    private var tallBeside: NSLayoutConstraint?
    private var sideBySide = false
    private var controlsWidth: NSLayoutConstraint?
    private lazy var sideBar = SideBarHost(self) { [weak self] in self?.barItems() ?? [] }
    private let posterView = UIImageView()
    private var posterAspect: NSLayoutConstraint?
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let statusLabel = UILabel()
    private lazy var retryButton = PixieButton(style: .secondary, size: .small, title: String(localized: "Try Again"), symbol: "arrow.clockwise") { [weak self] in
        self?.resume()
    }
    private let layoutRow = PosterChoiceRow(titles: PosterLayout.allCases.map(\.displayName))
    private let styleRow = PosterChoiceRow(titles: PosterTitleStyle.allCases.map(\.name))
    private lazy var saveButton = PixieButton(style: .secondary, size: .medium, title: String(localized: "Save"), symbol: "square.and.arrow.down") { [weak self] in
        self?.savePoster()
    }
    private lazy var shareButton = PixieButton(style: .secondary, size: .medium, title: String(localized: "Share"), symbol: "square.and.arrow.up") { [weak self] in
        self?.sharePoster()
    }
    private lazy var videoButton = PixieButton(style: .primary, size: .large, title: String(localized: "Make a Video"), symbol: "film.stack") { [weak self] in
        self?.makeVideo()
    }
    private lazy var finishButton = PixieButton(style: .primary, size: .large, title: String(localized: "Finish My Poster"), symbol: "lock.open.fill") { [weak self] in
        self?.unlockTapped()
    }
    private lazy var titleButton = PixieButton(style: .plain, size: .small, title: String(localized: "Edit Title"), symbol: "character.cursor.ibeam") { [weak self] in
        self?.editTitle()
    }

    init(project: PosterProject, cast: [UIImage], shootSlots: [Int]) {
        self.project = project
        self.cast = cast
        pendingSlots = shootSlots
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = project.title.isEmpty ? String(localized: "Your Poster") : project.title
        view.backgroundColor = Theme.Color.canvas
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.doneTapped() })
        buildLayout()
        layoutRow.select(PosterLayout.allCases.firstIndex(of: project.layout) ?? 0)
        styleRow.select(PosterTitleStyle.allCases.firstIndex(of: PosterTitleStyle(storedValue: project.titleStyle)) ?? 0)
        layoutRow.onChoose = { [weak self] index in self?.relayout(to: PosterLayout.allCases[index]) }
        styleRow.onChoose = { [weak self] index in self?.restyle(PosterTitleStyle.allCases[index]) }
        shoot.onEvent = { [weak self] event in self?.handle(event) }
        balanceObserver = CreditBalanceStore.shared.$balance.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.balanceChanged()
        }
        Task { await self.loadSavedPanels() }
        sealedSlots = currentSeal()
        if pendingSlots.isEmpty {
            describeIdle()
        }
        refreshControls()
        rerender(animated: false)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("poster_board")
        guard !pendingSlots.isEmpty, !shoot.isRunning else { return }
        let slots = pendingSlots
        pendingSlots = []
        start(slots)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sideBar.refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sideBar.release()
    }

    /// The foot of the bar: what a finished poster is for, with the video last because it is the
    /// one press this screen is for.
    private func barItems() -> [UIBarButtonItem] {
        let save = PixieBarItems.action(String(localized: "Save"), "square.and.arrow.down") { [weak self] in
            self?.savePoster()
        }
        let share = PixieBarItems.action(String(localized: "Share"), "square.and.arrow.up") { [weak self] in
            self?.sharePoster()
        }
        let video = PixieBarItems.action(String(localized: "Make a Video"), "film.stack") { [weak self] in
            self?.makeVideo()
        }
        save.isEnabled = saveButton.isEnabled
        share.isEnabled = shareButton.isEnabled
        video.isEnabled = videoButton.isEnabled && !videoButton.isHidden
        VerticalBar.rank(video, .keep)
        return [save, share, video]
    }

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        posterView.contentMode = .scaleAspectFit
        posterView.backgroundColor = UIColor(hex: 0x07050C)
        posterView.layer.cornerRadius = Theme.Radius.sm
        posterView.layer.cornerCurve = .continuous
        posterView.clipsToBounds = true
        posterView.isUserInteractionEnabled = true
        posterView.translatesAutoresizingMaskIntoConstraints = false
        posterView.isAccessibilityElement = true
        posterView.accessibilityTraits = .image
        posterView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(posterTapped(_:))))

        statusLabel.apply(.subhead, color: Theme.Color.ink)
        statusLabel.textAlignment = .center
        spinner.hidesWhenStopped = true
        let statusRow = UIStackView(arrangedSubviews: [spinner, statusLabel])
        statusRow.axis = .horizontal
        statusRow.spacing = Theme.Space.sm
        statusRow.alignment = .center
        let statusColumn = UIStackView(arrangedSubviews: [statusRow, retryButton])
        statusColumn.axis = .vertical
        statusColumn.alignment = .center
        statusColumn.spacing = Theme.Space.sm
        retryButton.isHidden = true

        let shareRow = UIStackView(arrangedSubviews: [saveButton, shareButton])
        shareRow.axis = .horizontal
        shareRow.distribution = .fillEqually
        shareRow.spacing = Theme.Space.md
        let layoutLabel = caption(String(localized: "Layout · free to switch"))
        let styleLabel = caption(String(localized: "Lettering"))
        let styleHeader = UIStackView(arrangedSubviews: [styleLabel, UIView(), titleButton])
        styleHeader.axis = .horizontal
        styleHeader.alignment = .center

        let posterHolder = UIView()
        posterHolder.addSubview(posterView)
        let fill = posterView.widthAnchor.constraint(equalTo: posterHolder.widthAnchor)
        fill.priority = .defaultHigh
        NSLayoutConstraint.activate([
            posterView.topAnchor.constraint(equalTo: posterHolder.topAnchor),
            posterView.bottomAnchor.constraint(equalTo: posterHolder.bottomAnchor),
            posterView.centerXAnchor.constraint(equalTo: posterHolder.centerXAnchor),
            posterView.widthAnchor.constraint(lessThanOrEqualTo: posterHolder.widthAnchor),
            fill
        ])
        let controls = UIStackView(arrangedSubviews: [statusColumn, finishButton, videoButton, shareRow, layoutLabel, layoutRow, styleHeader, styleRow])
        controls.axis = .vertical
        controls.spacing = Theme.Space.md
        controls.setCustomSpacing(Theme.Space.lg, after: statusColumn)
        controls.setCustomSpacing(Theme.Space.xxl, after: shareRow)
        controls.setCustomSpacing(Theme.Space.xl, after: layoutRow)
        controlsWidth = controls.widthAnchor.constraint(equalToConstant: Theme.Width.button)
        let column = outer
        column.addArrangedSubview(posterHolder)
        column.addArrangedSubview(controls)
        column.axis = .vertical
        column.spacing = Theme.Space.lg
        column.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(column)

        let readable = column.widthAnchor.constraint(equalTo: scrollView.safeAreaLayoutGuide.widthAnchor, constant: -Theme.Space.xl * 2)
        readable.priority = .required - 1
        let inside = column.widthAnchor.constraint(lessThanOrEqualTo: scrollView.safeAreaLayoutGuide.widthAnchor, constant: -Theme.Space.xl * 2)
        let tall = posterView.heightAnchor.constraint(lessThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor, multiplier: 0.66)
        tallInColumn = tall
        tallBeside = posterView.heightAnchor.constraint(lessThanOrEqualTo: scrollView.safeAreaLayoutGuide.heightAnchor, constant: -Theme.Space.xxl * 2)
        let limit = column.widthAnchor.constraint(lessThanOrEqualToConstant: Theme.Width.form)
        widthLimit = limit
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: Theme.Space.md),
            column.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -Theme.Space.xxl),
            column.centerXAnchor.constraint(equalTo: scrollView.safeAreaLayoutGuide.centerXAnchor),
            limit,
            readable,
            inside,
            tall
        ])
        applyPosterAspect()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        applyArrangement()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let portalSlot, let frame = frame(ofSlot: portalSlot), portal?.frame != frame {
            portal?.frame = frame
        }
    }

    /// A window wider than it is tall puts the poster beside its controls, filling the height, instead of
    /// shrinking it above them; the controls column takes the narrowest share that keeps its buttons whole,
    /// so the poster stays as large as the remaining width allows. A phone, a narrow window or an
    /// accessibility text size keeps one column.
    private func applyArrangement() {
        let size = view.bounds.size
        let safeWidth = view.safeAreaLayoutGuide.layoutFrame.width
        let wide = size.width > size.height && safeWidth >= 560 && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        if wide {
            let columnWidth = max(0, safeWidth - Theme.Space.xl * 2)
            controlsWidth?.constant = min(Theme.Width.button, max(280, columnWidth * 0.4))
        }
        guard wide != sideBySide || outer.axis == (wide ? .vertical : .horizontal) else { return }
        sideBySide = wide
        outer.axis = wide ? .horizontal : .vertical
        outer.alignment = wide ? .top : .fill
        outer.spacing = wide ? Theme.Space.xxxl : Theme.Space.lg
        widthLimit?.constant = wide ? Theme.Width.grid : Theme.Width.form
        tallInColumn?.isActive = !wide
        tallBeside?.isActive = wide
        controlsWidth?.isActive = wide
    }

    private func caption(_ text: String) -> UILabel {
        let label = UILabel()
        label.setStyledText(text, .caption)
        return label
    }

    private func applyPosterAspect() {
        posterAspect?.isActive = false
        let canvas = project.layout.canvasSize
        posterAspect = posterView.widthAnchor.constraint(equalTo: posterView.heightAnchor, multiplier: canvas.width / canvas.height)
        posterAspect?.isActive = true
    }

    /// Every slot of the layout has a panel and its image is in memory, so saving, sharing and the video show it.
    private var isComplete: Bool {
        project.missingSlots.isEmpty && (0..<project.layout.panelCount).allSatisfy { slot in
            project.panel(forSlot: slot).map { imagesByFile[$0.file] != nil } ?? false
        }
    }

    private func refreshControls() {
        let running = shoot.isRunning
        navigationItem.hidesBackButton = running
        isModalInPresentation = running
        layoutRow.setEnabled(!running)
        for button in [saveButton, shareButton, videoButton] {
            button.isEnabled = !running && isComplete
            button.alpha = button.isEnabled ? 1 : 0.45
        }
        let offersFinish = !sealedSlots.isEmpty && !running && pendingSlots.isEmpty
        finishButton.isHidden = !offersFinish
        videoButton.isHidden = offersFinish
        if offersFinish {
            retryButton.isHidden = true
        }
        if running {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        posterView.accessibilityLabel = statusLabel.text
        sideBar.refresh()
    }

    private func setStatus(_ text: String, retry: Bool = false) {
        statusLabel.text = text
        retryButton.isHidden = !retry
        UIAccessibility.post(notification: .announcement, argument: text)
        refreshControls()
    }

    /// What the status line says while nothing is being painted: the poster is ready, its sealed scenes wait for
    /// Plus or a pack, or the layout has panels still to paint.
    private func describeIdle() {
        let missing = project.missingSlots.count
        retryButton.title = String(localized: "Try Again")
        retryButton.isHidden = true
        if missing == 0 {
            statusLabel.text = String(localized: "Your poster is ready. Tap a panel to reshoot it.")
        } else if !sealedSlots.isEmpty {
            statusLabel.text = String(localized: "The rest of your poster is locked. Finish it with Plus or a pack of edits.")
        } else {
            statusLabel.text = String(localized: "This layout has \(missing) more panels to paint · \(EditPrice.label(edits: missing))")
            retryButton.title = String(localized: "Paint \(missing) More")
            retryButton.isHidden = false
        }
        refreshControls()
    }

    /// How `slots` would be paid with the balance as it stands, or nil while the balance has not been read.
    private func cost(of slots: [Int]) -> PosterCost? {
        guard let balance = CreditBalanceStore.shared.balance else { return nil }
        return PosterCost(slots: slots, summary: balance.edits, balanceEdits: EditPrice.edits(of: balance))
    }

    /// The empty slots that are not being painted and that the person's edits do not reach.
    private func currentSeal() -> Set<Int> {
        #if DEBUG
        if let demoSealedSlots { return demoSealedSlots }
        #endif
        let waiting = project.missingSlots.filter { !shootingSlots.contains($0) }
        return Set(cost(of: waiting)?.sealed ?? [])
    }

    /// Redraws the poster and its controls when the sealed slots changed, which a purchase, a finished panel or a new
    /// layout can do.
    private func refreshSeal() {
        let seal = currentSeal()
        guard seal != sealedSlots else { return }
        sealedSlots = seal
        if !shoot.isRunning, pendingSlots.isEmpty {
            describeIdle()
        }
        refreshControls()
        rerender(animated: true)
    }

    /// A purchase made from Finish My Poster lifts the seal, and the scenes that waited are painted right away.
    private func balanceChanged() {
        refreshSeal()
        guard awaitsUnlock, !shoot.isRunning, sealedSlots.isEmpty, !project.missingSlots.isEmpty, CreditBalanceStore.shared.balance != nil else { return }
        awaitsUnlock = false
        MidgarLog.info("Poster unlocked: painting \(project.missingSlots.count) sealed scenes", category: .poster)
        start(project.missingSlots)
    }

    private func unlockTapped() {
        HapticManager.shared.impact(.click)
        let sealed = sealedSlots.sorted()
        presentStore(shortfall: cost(of: sealed)?.missing ?? sealed.count)
    }

    /// Opens the store led by this poster with its sealed scenes locked, and remembers to paint them if it pays. The
    /// poster is drawn for the store off the main thread, so a slow phone opens the store without a held frame.
    private func presentStore(shortfall: Int) {
        guard !isOpeningStore else { return }
        awaitsUnlock = true
        guard !sealedSlots.isEmpty else {
            CreditStoreViewController.present(from: self, shortfall: max(1, shortfall), poster: PosterOffer(preview: nil))
            return
        }
        isOpeningStore = true
        let artwork = artwork(activeSlot: nil)
        let source = teaserSource
        let staleTeaser = source?.file != teaserFile
        Task.detached(priority: .userInitiated) {
            let preview = Self.draw(artwork, teaserFrom: staleTeaser ? source?.image : nil, replacingTeaser: staleTeaser, width: 720).poster
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isOpeningStore = false
                guard self.presentedViewController == nil, self.view.window != nil else { return }
                CreditStoreViewController.present(from: self, shortfall: max(1, shortfall), poster: PosterOffer(preview: preview))
            }
        }
    }

    /// Draws `artwork` at `width`, first making the teaser its sealed slots sit on when the one it carries is stale.
    private nonisolated static func draw(_ artwork: PosterArtwork, teaserFrom source: UIImage?, replacingTeaser: Bool, width: CGFloat) -> (poster: UIImage, teaser: UIImage?) {
        var drawn = artwork
        if replacingTeaser {
            drawn.teaser = source.flatMap(PosterRenderer.teaser)
        }
        return (PosterRenderer.render(drawn, width: width), drawn.teaser)
    }

    private func start(_ slots: [Int]) {
        guard !slots.isEmpty else { return }
        guard cast.count == project.cast.photoCount else {
            setStatus(String(localized: "This poster's photos are gone. Start a new poster to paint more scenes."))
            return
        }
        guard let cost = cost(of: slots) else {
            startOnceBalanceIsKnown(slots)
            return
        }
        guard !cost.paintable.isEmpty else {
            if sealedSlots.isEmpty {
                setStatus(String(localized: "You need \(cost.missing) more edits for this."), retry: true)
            }
            presentStore(shortfall: cost.missing)
            return
        }
        shootTotal = cost.paintable.count
        shootDone = 0
        shootingSlots = Set(cost.paintable)
        declinedSlots.subtract(cost.paintable)
        shoot.start(project: project, cast: cast, slots: cost.paintable)
        refreshSeal()
        refreshControls()
    }

    /// Reads the balance before painting when it is not known yet: painting without it would let the server paint
    /// scenes the board would have sealed.
    private func startOnceBalanceIsKnown(_ slots: [Int]) {
        setStatus(String(localized: "Checking your edits…"))
        spinner.startAnimating()
        Task {
            await CreditBalanceStore.shared.refresh()
            spinner.stopAnimating()
            if CreditBalanceStore.shared.balance == nil {
                setStatus(String(localized: "Couldn't check your edits. Check your connection and try again."), retry: true)
            } else {
                start(slots)
            }
        }
    }

    private func resume() {
        HapticManager.shared.impact(.click)
        start(project.missingSlots)
    }

    private func handle(_ event: PosterShoot.Event) {
        switch event {
        case .started(let slot):
            activeSlot = slot
            let scene = sceneTitle(slot)
            setStatus(String(localized: "Painting \(scene) · \(shootDone + 1) of \(shootTotal)"))
            rerender(animated: false)
            openPortal(over: slot)
        case .finished(let slot, let panel, let image, let faces):
            shootDone += 1
            project.panels.removeAll { $0.slot == slot }
            project.panels.append(panel)
            imagesByFile[panel.file] = image
            facesByFile[panel.file] = faces
            PosterLibrary.shared.save(project)
            PosterLibrary.shared.pruneUnusedPanels(of: project)
            rerender(animated: true)
            bloom(image, faces: faces, into: slot)
        case .declined(let slot):
            shootDone += 1
            declinedSlots.insert(slot)
            closePortal()
        case .failed(let error):
            activeSlot = nil
            closePortal()
            shootingSlots = []
            sealedSlots = currentSeal()
            rerender(animated: false)
            if case .insufficientCredits = error {
                setStatus(String(localized: "Out of edits. Get more to finish your poster."), retry: true)
                presentStore(shortfall: project.missingSlots.count)
            } else {
                setStatus(error.localizedDescription, retry: true)
            }
            HapticManager.shared.impact(.error)
        case .completed(let declined):
            activeSlot = nil
            closePortal()
            shootingSlots = []
            sealedSlots = currentSeal()
            rerender(animated: false)
            if declined.isEmpty, isComplete {
                setStatus(String(localized: "Your poster is ready. Tap a panel to reshoot it."))
                HapticManager.shared.impact(.success)
                ReviewPrompt.notePosterFinished(from: self)
            } else if declined.isEmpty, !sealedSlots.isEmpty {
                setStatus(String(localized: "Your opening scene is in! Finish the poster with Plus or a pack of edits."))
                HapticManager.shared.impact(.success)
                MidgarSignals.noteFeature("poster_taste")
                #if DEBUG
                if ProcessInfo.processInfo.environment["PX_POSTER_UNLOCK"] != nil {
                    unlockTapped()
                }
                #endif
            } else if !declined.isEmpty {
                setStatus(String(localized: "The model turned down \(declined.count) scenes. Tap an empty panel to pick another scene; you weren't charged."))
                HapticManager.shared.impact(.warning)
            } else {
                setStatus(String(localized: "Tap Try Again to paint the rest."), retry: true)
            }
        }
    }

    /// Where a slot of the layout sits in the poster view.
    private func frame(ofSlot slot: Int) -> CGRect? {
        guard project.layout.slots.indices.contains(slot), posterView.bounds.width > 0 else { return nil }
        let scale = posterView.bounds.width / project.layout.canvasSize.width
        let slotFrame = project.layout.slots[slot]
        return CGRect(x: slotFrame.minX * scale, y: slotFrame.minY * scale, width: slotFrame.width * scale, height: slotFrame.height * scale)
    }

    /// The scene being painted shows the portal the rest of the app makes pictures in, opening with a rise in the
    /// hand, in place of its placeholder.
    private func openPortal(over slot: Int) {
        closePortal()
        guard let frame = frame(ofSlot: slot) else { return }
        let portal = PortalView(frame: frame)
        posterView.addSubview(portal)
        portal.layoutIfNeeded()
        portal.start()
        portal.open()
        PortalHaptics.shared.open()
        self.portal = portal
        portalSlot = slot
    }

    private func closePortal() {
        portal?.removeFromSuperview()
        portal = nil
        portalSlot = nil
    }

    /// A painted scene blooms out of its portal: a copy of the panel, cut as the poster cuts it, grows from the
    /// portal's opening over its slot and is removed once the poster underneath shows the same panel.
    private func bloom(_ image: UIImage, faces: [CGRect], into slot: Int) {
        closePortal()
        guard !Motion.isReduced, let frame = frame(ofSlot: slot) else {
            HapticManager.shared.impact(.click)
            return
        }
        let scale = traitCollection.displayScale
        let size = CGSize(width: frame.width * scale, height: frame.height * scale)
        Task {
            let panel = await Task.detached(priority: .userInitiated) { PosterRenderer.renderPanel(image, faces: faces, size: size) }.value
            guard let current = self.frame(ofSlot: slot) else { return }
            let host = UIView(frame: current)
            host.isUserInteractionEnabled = false
            let picture = UIImageView(image: panel)
            picture.frame = host.bounds
            host.addSubview(picture)
            posterView.addSubview(host)
            PortalHaptics.shared.bloom()
            PortalBloom.play(revealing: picture, cornerRadius: 0) { host.removeFromSuperview() }
        }
    }

    private func sceneTitle(_ slot: Int) -> String {
        guard project.sceneIDs.indices.contains(slot), let scene = PosterScene.scene(id: project.sceneIDs[slot]) else { return "" }
        return scene.title
    }

    private func artwork(activeSlot: Int?) -> PosterArtwork {
        var panels: [Int: UIImage] = [:]
        var faces: [Int: [CGRect]] = [:]
        for panel in project.panels where panel.slot < project.layout.panelCount {
            panels[panel.slot] = imagesByFile[panel.file]
            faces[panel.slot] = facesByFile[panel.file]
        }
        return PosterArtwork(layout: project.layout, panels: panels, faces: faces, sceneIDs: project.sceneIDs, title: project.title,
                             names: project.names, style: PosterTitleStyle(storedValue: project.titleStyle), activeSlot: activeSlot,
                             sealedSlots: sealedSlots, teaser: teaser)
    }

    /// The painted panel sealed slots are drawn over, blurred: the opening scene, or the first one there is.
    private var teaserSource: (file: String, image: UIImage)? {
        guard !sealedSlots.isEmpty else { return nil }
        let painted = project.panels.sorted { $0.slot < $1.slot }
        return painted.lazy.compactMap { panel in self.imagesByFile[panel.file].map { (panel.file, $0) } }.first
    }

    private func rerender(animated: Bool) {
        renderTicket += 1
        let ticket = renderTicket
        let artwork = artwork(activeSlot: activeSlot)
        let source = teaserSource
        let staleTeaser = source?.file != teaserFile
        let width = min(1600, max(600, posterView.bounds.width * traitCollection.displayScale))
        Task.detached(priority: .userInitiated) {
            let (image, teaser) = Self.draw(artwork, teaserFrom: staleTeaser ? source?.image : nil, replacingTeaser: staleTeaser, width: width)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if staleTeaser {
                    self.teaser = teaser
                    self.teaserFile = source?.file
                }
                guard ticket == self.renderTicket else { return }
                if animated, !Motion.isReduced {
                    UIView.transition(with: self.posterView, duration: 0.35, options: .transitionCrossDissolve) { self.posterView.image = image }
                } else {
                    self.posterView.image = image
                }
            }
        }
    }

    /// Reads the panels made in an earlier session off the main thread and finds their faces again, since only the
    /// images are kept.
    private func loadSavedPanels() async {
        let project = project
        let missing = project.panels.filter { imagesByFile[$0.file] == nil }
        let loaded = await Task.detached(priority: .userInitiated) {
            missing.compactMap { panel in PosterLibrary.shared.image(of: panel, in: project)?.preparingForDisplay().map { (panel.file, $0) } }
        }.value
        for (file, image) in loaded where imagesByFile[file] == nil {
            imagesByFile[file] = image
        }
        refreshControls()
        for (file, image) in imagesByFile where facesByFile[file] == nil {
            facesByFile[file] = await PosterFaces.faces(in: image)
        }
        rerender(animated: false)
    }

    private func relayout(to layout: PosterLayout) {
        guard layout != project.layout else { return }
        project.relayout(to: layout, fillingScenesFrom: PosterScene.opening + PosterScene.catalog.map(\.id))
        PosterLibrary.shared.save(project)
        applyPosterAspect()
        UIView.animate(withDuration: Motion.isReduced ? 0 : 0.3) { self.view.layoutIfNeeded() }
        sealedSlots = currentSeal()
        rerender(animated: true)
        describeIdle()
        UIAccessibility.post(notification: .announcement, argument: statusLabel.text)
    }

    private func restyle(_ style: PosterTitleStyle) {
        project.titleStyle = style.rawValue
        PosterLibrary.shared.save(project)
        rerender(animated: true)
    }

    private func editTitle() {
        let alert = UIAlertController(title: String(localized: "Edit Title"), message: nil, preferredStyle: .alert)
        alert.addTextField { [project] field in
            field.text = project.title
            field.placeholder = String(localized: "Poster title")
            field.autocapitalizationType = .words
        }
        alert.addTextField { [project] field in
            field.text = project.names
            field.placeholder = String(localized: "Names (optional), like ANA & LEO")
            field.autocapitalizationType = .allCharacters
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Done"), style: .default) { [weak self, weak alert] _ in
            guard let self, let fields = alert?.textFields, fields.count == 2 else { return }
            self.project.title = PosterTitle.clean(fields[0].text ?? "")
            self.project.names = PosterTitle.clean(fields[1].text ?? "", limit: PosterTitle.maxNamesLength)
            self.title = self.project.title.isEmpty ? String(localized: "Your Poster") : self.project.title
            PosterLibrary.shared.save(self.project)
            self.rerender(animated: true)
        })
        present(alert, animated: true)
    }

    @objc private func posterTapped(_ gesture: UITapGestureRecognizer) {
        guard !shoot.isRunning, posterView.bounds.width > 0 else { return }
        let point = gesture.location(in: posterView)
        let canvas = project.layout.canvasSize
        let scale = canvas.width / posterView.bounds.width
        let canvasPoint = CGPoint(x: point.x * scale, y: point.y * scale)
        guard let slot = project.layout.slots.firstIndex(where: { $0.contains(canvasPoint) }) else {
            editTitle()
            return
        }
        guard !sealedSlots.contains(slot) else {
            unlockTapped()
            return
        }
        HapticManager.shared.impact(.click)
        let frame = project.layout.slots[slot]
        let source = CGRect(x: frame.minX / scale, y: frame.minY / scale, width: frame.width / scale, height: frame.height / scale)
        presentPanelMenu(slot: slot, source: source)
    }

    private func presentPanelMenu(slot: Int, source: CGRect) {
        let panel = project.panel(forSlot: slot)
        let sheet = UIAlertController(title: sceneTitle(slot), message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: panel == nil ? String(localized: "Paint This Scene · 1 edit") : String(localized: "Reshoot · 1 edit"), style: .default) { [weak self] _ in
            self?.start([slot])
        })
        sheet.addAction(UIAlertAction(title: String(localized: "Change Scene…"), style: .default) { [weak self] _ in
            self?.presentScenePicker(slot: slot, source: source)
        })
        if let panel, let image = imagesByFile[panel.file] {
            sheet.addAction(UIAlertAction(title: String(localized: "Save This Panel"), style: .default) { [weak self] _ in
                self?.save([image])
            })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = posterView
        sheet.popoverPresentationController?.sourceRect = source
        present(sheet, animated: true)
    }

    private func presentScenePicker(slot: Int, source: CGRect) {
        let sheet = UIAlertController(title: String(localized: "Pick a scene · 1 edit"), message: nil, preferredStyle: .actionSheet)
        for scene in PosterScene.catalog where !project.sceneIDs.contains(scene.id) || project.sceneIDs[slot] == scene.id {
            sheet.addAction(UIAlertAction(title: scene.title, style: .default) { [weak self] _ in
                guard let self else { return }
                while self.project.sceneIDs.count <= slot {
                    self.project.sceneIDs.append(scene.id)
                }
                self.project.sceneIDs[slot] = scene.id
                PosterLibrary.shared.save(self.project)
                self.start([slot])
            })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = posterView
        sheet.popoverPresentationController?.sourceRect = source
        present(sheet, animated: true)
    }

    private func exportPoster() -> UIImage {
        PosterRenderer.render(artwork(activeSlot: nil), width: PosterRenderer.exportWidth)
    }

    private func savePoster() {
        HapticManager.shared.impact(.click)
        save([exportPoster()])
    }

    private func save(_ images: [UIImage]) {
        Task {
            switch await PhotoSavingService.shared.saveToLibrary(images) {
            case .success:
                HapticManager.shared.impact(.success)
                setStatus(String(localized: "Saved to Photos."))
                ReviewPrompt.noteSaved(from: self)
            case .failure(let error):
                HapticManager.shared.impact(.error)
                setStatus(error.localizedDescription)
            }
        }
    }

    private func sharePoster() {
        HapticManager.shared.impact(.click)
        share([exportPoster()], from: shareButton)
    }

    private func share(_ items: [Any], from source: UIView) {
        let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = source
        activity.popoverPresentationController?.sourceRect = source.bounds
        activity.completionWithItemsHandler = { [weak self] type, completed, _, _ in
            guard completed, let self else { return }
            ReviewPrompt.noteShared(through: type, from: self)
        }
        present(activity, animated: true)
    }

    private func makeVideo() {
        HapticManager.shared.impact(.click)
        let ordered = (0..<project.layout.panelCount).compactMap { project.panel(forSlot: $0) }
        let panels = ordered.compactMap { imagesByFile[$0.file] }
        guard panels.count == ordered.count, !panels.isEmpty else { return }
        let faces = ordered.map { facesByFile[$0.file] ?? [] }
        let poster = PosterRenderer.render(artwork(activeSlot: nil), width: PosterReel.size.width)
        videoButton.isLoading = true
        isModalInPresentation = true
        setStatus(String(localized: "Making your video…"))
        spinner.startAnimating()
        Task {
            do {
                let url = try await PosterReel.export(poster: poster, panels: panels, faces: faces) { _ in }
                videoButton.isLoading = false
                isModalInPresentation = false
                setStatus(String(localized: "Your video is ready. Post it anywhere."))
                MidgarLog.info("Poster video made: \(panels.count) panels", category: .poster)
                MidgarSignals.noteFeature("poster_video")
                share([url], from: videoButton)
            } catch {
                videoButton.isLoading = false
                isModalInPresentation = false
                MidgarLog.error("Poster video failed: \(error.localizedDescription)", category: .poster)
                setStatus(error.localizedDescription)
            }
        }
    }

    private func doneTapped() {
        guard shoot.isRunning else {
            dismiss(animated: true)
            return
        }
        let alert = UIAlertController(title: String(localized: "Stop painting?"), message: String(localized: "Panels already painted stay on your poster. You can finish it later from Your posters."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Keep Painting"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Stop"), style: .destructive) { [weak self] _ in
            self?.shoot.cancel()
            self?.dismiss(animated: true)
        })
        present(alert, animated: true)
    }

    #if DEBUG
    /// A board for store captures: the demo panels already painted, with `activeSlot` shown as painting or `sealed`
    /// slots locked behind Finish My Poster.
    static func demo(project: PosterProject, images: [String: UIImage], activeSlot: Int?, sealed: Set<Int> = []) -> PosterBoardViewController {
        let board = PosterBoardViewController(project: project, cast: [], shootSlots: [])
        board.imagesByFile = images
        board.activeSlot = activeSlot
        board.demoSealedSlots = sealed
        guard sealed.isEmpty else {
            board.loadViewIfNeeded()
            board.statusLabel.text = String(localized: "Your opening scene is in! Finish the poster with Plus or a pack of edits.")
            return board
        }
        if let activeSlot {
            board.loadViewIfNeeded()
            board.statusLabel.text = String(localized: "Painting \(board.sceneTitle(activeSlot)) · \(activeSlot + 1) of \(project.layout.panelCount)")
            board.spinner.startAnimating()
            board.playDemoPanel(activeSlot)
        } else {
            board.loadViewIfNeeded()
            board.statusLabel.text = String(localized: "Your poster is ready. Tap a panel to reshoot it.")
        }
        return board
    }

    func unlockForTesting() {
        unlockTapped()
    }

    /// In a capture of a poster being painted, the scene in hand shows its portal once the board is on screen and
    /// lands after `PX_REVEAL_DELAY` seconds (4), keeping nothing on the device.
    private func playDemoPanel(_ slot: Int) {
        let delay = ProcessInfo.processInfo.environment["PX_REVEAL_DELAY"].flatMap(Double.init) ?? 4
        Task {
            try? await Task.sleep(for: .seconds(1))
            view.layoutIfNeeded()
            openPortal(over: slot)
            try? await Task.sleep(for: .seconds(delay))
            guard let image = imagesByFile["demo-\(slot)"] else { return }
            let faces = await PosterFaces.faces(in: image)
            project.panels.append(PosterPanel(slot: slot, sceneID: project.sceneIDs[slot], file: "demo-\(slot)", shape: project.layout.shapes[slot]))
            facesByFile["demo-\(slot)"] = faces
            activeSlot = nil
            spinner.stopAnimating()
            rerender(animated: true)
            bloom(image, faces: faces, into: slot)
        }
    }
    #endif
}
