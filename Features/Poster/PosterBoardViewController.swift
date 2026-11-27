import MidgarCore
import PixiepocketCore
import UIKit

/// The poster being painted and then finished: panels land one by one, any panel can be reshot or given another
/// scene, the layout and lettering change for free, and the result saves, shares or becomes a video.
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

    private let scrollView = UIScrollView()
    private let outer = UIStackView()
    private var widthLimit: NSLayoutConstraint?
    private var tallInColumn: NSLayoutConstraint?
    private var tallBeside: NSLayoutConstraint?
    private var sideBySide = false
    private var controlsWidth: NSLayoutConstraint?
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
        Task { await self.loadSavedPanels() }
        describeSavedPoster()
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

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        scrollView.pinEdges(to: view)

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
        let controls = UIStackView(arrangedSubviews: [statusColumn, videoButton, shareRow, layoutLabel, layoutRow, styleHeader, styleRow])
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

        let readable = column.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Theme.Space.xl * 2)
        readable.priority = .required - 1
        let inside = column.widthAnchor.constraint(lessThanOrEqualTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Theme.Space.xl * 2)
        let tall = posterView.heightAnchor.constraint(lessThanOrEqualTo: scrollView.frameLayoutGuide.heightAnchor, multiplier: 0.66)
        tallInColumn = tall
        tallBeside = posterView.heightAnchor.constraint(lessThanOrEqualTo: scrollView.safeAreaLayoutGuide.heightAnchor, constant: -Theme.Space.xxl * 2)
        let limit = column.widthAnchor.constraint(lessThanOrEqualToConstant: Theme.Width.form)
        widthLimit = limit
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: Theme.Space.md),
            column.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -Theme.Space.xxl),
            column.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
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

    /// A wide window (an iPad in landscape, a large split) puts the poster beside its controls, filling the height,
    /// instead of shrinking it above them; a phone or a narrow window keeps one column.
    private func applyArrangement() {
        let size = view.bounds.size
        let wide = traitCollection.horizontalSizeClass == .regular && size.width > size.height && size.width >= 900
        guard wide != sideBySide || outer.axis == (wide ? .vertical : .horizontal) else { return }
        sideBySide = wide
        outer.axis = wide ? .horizontal : .vertical
        outer.alignment = wide ? .center : .fill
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
        if running {
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        posterView.accessibilityLabel = statusLabel.text
    }

    private func setStatus(_ text: String, retry: Bool = false) {
        statusLabel.text = text
        retryButton.isHidden = !retry
        UIAccessibility.post(notification: .announcement, argument: text)
        refreshControls()
    }

    /// A poster opened from Your posters says whether it is finished, or offers to paint what is still missing.
    private func describeSavedPoster() {
        guard pendingSlots.isEmpty, statusLabel.text?.isEmpty ?? true else { return }
        let missing = project.missingSlots.count
        if missing == 0 {
            statusLabel.text = String(localized: "Your poster is ready. Tap a panel to reshoot it.")
        } else {
            statusLabel.text = String(localized: "This layout has \(missing) more panels to paint · \(EditPrice.label(edits: missing))")
            retryButton.title = String(localized: "Paint \(missing) More")
            retryButton.isHidden = false
        }
    }

    private func start(_ slots: [Int]) {
        guard !slots.isEmpty else { return }
        guard cast.count == project.cast.photoCount else {
            setStatus(String(localized: "This poster's photos are gone. Start a new poster to paint more scenes."))
            return
        }
        let balance = CreditBalanceStore.shared.balance
        let cost = PosterCost(panels: slots.count, summary: balance?.edits, balanceEdits: balance.map(EditPrice.edits(of:)) ?? 0)
        if balance != nil, !cost.isCovered {
            setStatus(String(localized: "You need \(cost.missing) more edits for this."), retry: true)
            CreditStoreViewController.present(from: self, shortfall: cost.missing)
            return
        }
        shootTotal = slots.count
        shootDone = 0
        declinedSlots.subtract(slots)
        shoot.start(project: project, cast: cast, slots: slots)
        refreshControls()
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
        case .finished(let slot, let panel, let image, let faces):
            shootDone += 1
            project.panels.removeAll { $0.slot == slot }
            project.panels.append(panel)
            imagesByFile[panel.file] = image
            facesByFile[panel.file] = faces
            PosterLibrary.shared.save(project)
            PosterLibrary.shared.pruneUnusedPanels(of: project)
            HapticManager.shared.impact(.click)
            rerender(animated: true)
        case .declined(let slot):
            shootDone += 1
            declinedSlots.insert(slot)
        case .failed(let error):
            activeSlot = nil
            rerender(animated: false)
            if case .insufficientCredits = error {
                setStatus(String(localized: "Out of edits. Get more to finish your poster."), retry: true)
                CreditStoreViewController.present(from: self, shortfall: max(1, project.missingSlots.count))
            } else {
                setStatus(error.localizedDescription, retry: true)
            }
            HapticManager.shared.impact(.error)
        case .completed(let declined):
            activeSlot = nil
            rerender(animated: false)
            if declined.isEmpty, isComplete {
                setStatus(String(localized: "Your poster is ready. Tap a panel to reshoot it."))
                HapticManager.shared.impact(.success)
                ReviewPrompt.recordSuccess()
            } else if !declined.isEmpty {
                setStatus(String(localized: "The model turned down \(declined.count) scenes. Tap an empty panel to pick another scene; you weren't charged."))
                HapticManager.shared.impact(.warning)
            } else {
                setStatus(String(localized: "Tap Try Again to paint the rest."), retry: true)
            }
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
                             names: project.names, style: PosterTitleStyle(storedValue: project.titleStyle), activeSlot: activeSlot)
    }

    private func rerender(animated: Bool) {
        renderTicket += 1
        let ticket = renderTicket
        let artwork = artwork(activeSlot: activeSlot)
        let width = min(1600, max(600, posterView.bounds.width * traitCollection.displayScale))
        Task.detached(priority: .userInitiated) {
            let image = PosterRenderer.render(artwork, width: width)
            await MainActor.run { [weak self] in
                guard let self, ticket == self.renderTicket else { return }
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
        rerender(animated: true)
        let missing = project.missingSlots.count
        if missing > 0 {
            setStatus(String(localized: "This layout has \(missing) more panels to paint · \(EditPrice.label(edits: missing))"), retry: false)
            retryButton.title = String(localized: "Paint \(missing) More")
            retryButton.isHidden = false
        } else {
            retryButton.title = String(localized: "Try Again")
            setStatus(String(localized: "Your poster is ready. Tap a panel to reshoot it."))
        }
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
    /// A board for store captures: the demo panels already painted, with `activeSlot` shown as painting.
    static func demo(project: PosterProject, images: [String: UIImage], activeSlot: Int?) -> PosterBoardViewController {
        let board = PosterBoardViewController(project: project, cast: [], shootSlots: [])
        board.imagesByFile = images
        board.activeSlot = activeSlot
        if let activeSlot {
            board.loadViewIfNeeded()
            board.statusLabel.text = String(localized: "Painting \(board.sceneTitle(activeSlot)) · \(activeSlot + 1) of \(project.layout.panelCount)")
            board.spinner.startAnimating()
        } else {
            board.loadViewIfNeeded()
            board.statusLabel.text = String(localized: "Your poster is ready. Tap a panel to reshoot it.")
        }
        return board
    }
    #endif
}
