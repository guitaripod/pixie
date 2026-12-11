import Combine
import MidgarCore
import PhotosUI
import PixiepocketCore
import UIKit

/// Movie Poster: a person picks who stars (one photo or two), a layout, the scenes and a title, and the app paints
/// a multi-panel film poster starring them, one standard edit per panel. On the Pixie Week alone the opening scene
/// is painted and the rest waits on the board for Plus or a pack of edits.
final class PosterStudioViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let content = UIStackView()
    private let bodyRow = UIStackView()
    private let leftColumn = UIStackView()
    private let rightColumn = UIStackView()
    private var formLimit: NSLayoutConstraint?
    private var isSplitForm = false
    private let castRow = PosterChoiceRow(titles: [String(localized: "Just me"), String(localized: "Me + partner")], symbols: ["person.fill", "person.2.fill"])
    private let castSlots = [PosterCastSlot(role: String(localized: "You")), PosterCastSlot(role: String(localized: "Partner"))]
    private let castStack = UIStackView()
    private var layoutCards: [PosterLayoutCard] = []
    private var sceneChips: [PosterSceneChip] = []
    private let scenesHeader = UILabel()
    private let titleField = UITextField()
    private let namesField = UITextField()
    private let styleRow = PosterChoiceRow(titles: PosterTitleStyle.allCases.map(\.name))
    private let titlePreview = UIImageView()
    private let recentStack = UIStackView()
    private let recentSection = UIStackView()
    private let costLabel = UILabel()
    private lazy var makeButton = PixieButton(style: .primary, size: .large, title: String(localized: "Make My Poster"), symbol: "wand.and.stars") { [weak self] in
        self?.makeTapped()
    }
    private let bottomBar = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))

    private lazy var heroSection = makeHero()
    private lazy var castSection = section(String(localized: "Who's starring"), subtitle: String(localized: "A clear, front-facing photo of one person works best."), body: makeCastBody())
    private lazy var layoutSection = section(String(localized: "Layout"), subtitle: String(localized: "Each panel is one edit. You can switch layouts later."), body: makeLayoutBody())
    private lazy var scenesSection = section(String(localized: "Scenes"), subtitle: nil, body: makeScenesBody(), header: scenesHeader, accessory: makeShuffleButton())
    private lazy var titleSection = section(String(localized: "Title"), subtitle: String(localized: "Set in real lettering, spelled exactly as you type it."), body: makeTitleBody())
    private var formSections: [UIView] {
        [heroSection, castSection, layoutSection, scenesSection, titleSection, recentSection]
    }
    private static let splitFormWidth: CGFloat = 740

    private var cast: PosterCast = .solo
    private var photos: [UIImage?] = [nil, nil]
    private var faceChecks: [PosterCastSlot.FaceCheck] = [.unknown, .unknown]
    private var layout: PosterLayout = .hero
    private var sceneIDs: [String] = PosterScene.filled([], count: PosterLayout.hero.panelCount)
    private var style: PosterTitleStyle = .sunset
    private var pickingSlot = 0
    private var previewTicket = 0
    private var balanceObserver: AnyCancellable?
    private lazy var sideBar = SideBarHost(self) { [weak self] in self?.barItems() ?? [] }

    /// Opens the studio, or with `resuming` the board of that saved poster on top of it.
    @discardableResult
    static func present(from presenter: UIViewController, animated: Bool = true, resuming project: PosterProject? = nil) -> PosterStudioViewController? {
        guard ModelFeatures.isAvailable else { return nil }
        let studio = PosterStudioViewController()
        let navigation = UINavigationController(rootViewController: studio)
        if let project {
            navigation.pushViewController(PosterBoardViewController(project: project, cast: PosterLibrary.shared.cast(of: project), shootSlots: []), animated: false)
        }
        navigation.modalPresentationStyle = ModalPresentation.style(for: presenter)
        presenter.present(navigation, animated: animated)
        MidgarSignals.noteScreen("poster", feature: true)
        return studio
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Movie Poster")
        view.backgroundColor = Theme.Color.canvas
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        titleField.text = PosterTitleIdeas.random()
        buildLayout()
        refreshCast()
        refreshLayoutCards()
        refreshScenes()
        refreshTitlePreview()
        balanceObserver = CreditBalanceStore.shared.$balance.receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.refreshCost()
        }
        Task { await CreditBalanceStore.shared.refresh() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshRecent()
        sideBar.refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sideBar.release()
    }

    /// The foot of the bar carries the one press this page is for, in reach of the thumb while
    /// the form above scrolls.
    private func barItems() -> [UIBarButtonItem] {
        let make = PixieBarItems.action(makeButton.title ?? String(localized: "Make My Poster"), "wand.and.stars") { [weak self] in
            self?.makeTapped()
        }
        make.isEnabled = makeButton.isEnabled && !makeButton.isLoading
        VerticalBar.rank(make, .keep)
        return [make]
    }

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        view.addSubview(scrollView)
        content.axis = .vertical
        content.spacing = Theme.Space.xxl
        content.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(content)

        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomBar)
        costLabel.apply(.footnote)
        costLabel.textAlignment = .center
        let barStack = UIStackView(arrangedSubviews: [costLabel, makeButton])
        barStack.axis = .vertical
        barStack.spacing = Theme.Space.sm
        barStack.translatesAutoresizingMaskIntoConstraints = false
        bottomBar.contentView.addSubview(barStack)

        let readable = content.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Theme.Space.xl * 2)
        readable.priority = .required - 1
        let inside = content.widthAnchor.constraint(lessThanOrEqualTo: scrollView.frameLayoutGuide.widthAnchor, constant: -Theme.Space.xl * 2)
        let limit = content.widthAnchor.constraint(lessThanOrEqualToConstant: Theme.Width.form)
        formLimit = limit
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: Theme.Space.lg),
            content.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -Theme.Space.xxl),
            content.centerXAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerXAnchor),
            limit,
            readable,
            inside,
            bottomBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            barStack.topAnchor.constraint(equalTo: bottomBar.contentView.topAnchor, constant: Theme.Space.md),
            barStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -Theme.Space.md),
            barStack.centerXAnchor.constraint(equalTo: bottomBar.contentView.centerXAnchor),
            barStack.widthAnchor.constraint(lessThanOrEqualToConstant: Theme.Width.button),
            barStack.widthAnchor.constraint(lessThanOrEqualTo: bottomBar.contentView.widthAnchor, constant: -Theme.Space.xl * 2),
            {
                let wide = barStack.widthAnchor.constraint(equalToConstant: Theme.Width.button)
                wide.priority = .defaultHigh
                return wide
            }()
        ])

        recentSection.axis = .vertical
        recentSection.spacing = Theme.Space.md
        configureFormColumns()
        formSections.forEach { content.addArrangedSubview($0) }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        applyFormArrangement()
    }

    private func configureFormColumns() {
        bodyRow.axis = .horizontal
        bodyRow.alignment = .top
        bodyRow.distribution = .fillEqually
        bodyRow.spacing = Theme.Space.xxxl
        for column in [leftColumn, rightColumn] {
            column.axis = .vertical
            column.spacing = Theme.Space.xxl
            bodyRow.addArrangedSubview(column)
        }
    }

    /// A window wide enough for two readable columns puts the poster pickers beside the form: the hero across
    /// the top, the cast and layout on one side of the scene grid and the title preview full width beneath.
    /// Anything narrower keeps the single column, so a phone, a Split View half or the inner display held
    /// tall never squeezes a control.
    private func applyFormArrangement() {
        let safeWidth = view.safeAreaLayoutGuide.layoutFrame.width
        let split = safeWidth >= Self.splitFormWidth
        guard split != isSplitForm else { return }
        formSections.forEach { $0.removeFromSuperview() }
        bodyRow.removeFromSuperview()
        isSplitForm = split
        formLimit?.constant = split ? Theme.Width.grid : Theme.Width.form
        guard split else {
            formSections.forEach { content.addArrangedSubview($0) }
            return
        }
        leftColumn.addArrangedSubview(castSection)
        leftColumn.addArrangedSubview(layoutSection)
        rightColumn.addArrangedSubview(scenesSection)
        content.addArrangedSubview(heroSection)
        content.addArrangedSubview(bodyRow)
        content.addArrangedSubview(titleSection)
        content.addArrangedSubview(recentSection)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyBottomInset()
    }

    /// The scroll content clears the bottom bar, or the keyboard when that is taller. The
    /// keyboard is measured through the keyboard layout guide, which follows it in every window
    /// size and on either display of a folded device, rather than through screen coordinates
    /// that keep the cover display's size.
    private func applyBottomInset() {
        let inset = max(bottomBar.bounds.height, keyboardOverlap)
        guard scrollView.contentInset.bottom != inset else { return }
        scrollView.contentInset.bottom = inset
        scrollView.verticalScrollIndicatorInsets.bottom = inset
        scrollFocusedFieldIntoView()
    }

    private var keyboardOverlap: CGFloat {
        let top = view.keyboardLayoutGuide.layoutFrame.minY
        guard top < view.bounds.maxY else { return 0 }
        return view.bounds.maxY - top
    }

    private func scrollFocusedFieldIntoView() {
        guard let field = [titleField, namesField].first(where: \.isFirstResponder) else { return }
        scrollView.scrollRectToVisible(field.convert(field.bounds, to: scrollView).insetBy(dx: 0, dy: -Theme.Space.lg), animated: true)
    }

    private func makeHero() -> UIView {
        let art = UIImageView()
        Task.detached(priority: .userInitiated) {
            let prepared = UIImage(named: "poster_example")?.preparingForDisplay()
            await MainActor.run { art.image = prepared }
        }
        art.contentMode = .scaleAspectFill
        art.clipsToBounds = true
        art.layer.cornerRadius = Theme.Radius.md
        art.layer.cornerCurve = .continuous
        art.translatesAutoresizingMaskIntoConstraints = false
        art.isAccessibilityElement = true
        art.accessibilityLabel = String(localized: "An example poster")
        NSLayoutConstraint.activate([art.widthAnchor.constraint(equalToConstant: 132), art.heightAnchor.constraint(equalToConstant: 165)])
        let heading = UILabel()
        heading.setStyledText(String(localized: "Star in your own movie"), .title)
        heading.accessibilityTraits = .header
        let body = UILabel()
        body.setStyledText(String(localized: "Turn your photo into hand-painted poster art: a getaway at sunset, a neon club, the vault. Every panel keeps your face."), .callout)
        let text = UIStackView(arrangedSubviews: [heading, body])
        text.axis = .vertical
        text.spacing = Theme.Space.sm
        let row = UIStackView(arrangedSubviews: [art, text])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Space.lg
        return row
    }

    private func section(_ title: String, subtitle: String?, body: UIView, header: UILabel = UILabel(), accessory: UIView? = nil) -> UIView {
        header.setStyledText(title, .title2)
        header.accessibilityTraits = .header
        let top = UIStackView(arrangedSubviews: [header])
        top.axis = .horizontal
        top.alignment = .firstBaseline
        if let accessory {
            top.addArrangedSubview(UIView())
            top.addArrangedSubview(accessory)
        }
        let stack = UIStackView(arrangedSubviews: [top])
        stack.axis = .vertical
        stack.spacing = Theme.Space.sm
        if let subtitle {
            let label = UILabel()
            label.setStyledText(subtitle, .footnote)
            stack.addArrangedSubview(label)
        }
        stack.setCustomSpacing(Theme.Space.md, after: stack.arrangedSubviews.last ?? top)
        stack.addArrangedSubview(body)
        return stack
    }

    private func makeCastBody() -> UIView {
        castRow.onChoose = { [weak self] index in
            self?.cast = index == 0 ? .solo : .duo
            self?.refreshCast()
            self?.refreshCost()
        }
        castStack.axis = .horizontal
        castStack.alignment = .top
        castStack.spacing = Theme.Space.xl
        for (index, slot) in castSlots.enumerated() {
            slot.addAction(UIAction { [weak self] _ in self?.pickPhoto(for: index) }, for: .touchUpInside)
            castStack.addArrangedSubview(slot)
        }
        let leading = UIStackView(arrangedSubviews: [castStack, UIView()])
        leading.axis = .horizontal
        let consent = UILabel()
        consent.setStyledText(String(localized: "Only add people who are happy to be in your poster."), .footnote)
        let stack = UIStackView(arrangedSubviews: [castRow, leading, consent])
        stack.axis = .vertical
        stack.spacing = Theme.Space.lg
        return stack
    }

    private func makeLayoutBody() -> UIView {
        layoutCards = PosterLayout.allCases.map { layout in
            let card = PosterLayoutCard(layout: layout)
            card.addAction(UIAction { [weak self] _ in
                HapticManager.shared.selectionChanged()
                self?.chooseLayout(layout)
            }, for: .touchUpInside)
            return card
        }
        return PosterLayoutGrid(cards: layoutCards)
    }

    private func makeScenesBody() -> UIView {
        sceneChips = PosterScene.catalog.map { scene in
            let chip = PosterSceneChip(scene: scene)
            chip.addAction(UIAction { [weak self] _ in self?.toggleScene(scene.id) }, for: .touchUpInside)
            return chip
        }
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = Theme.Space.sm
        stride(from: 0, to: sceneChips.count, by: 2).forEach { start in
            let row = UIStackView(arrangedSubviews: Array(sceneChips[start..<min(start + 2, sceneChips.count)]))
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = Theme.Space.sm
            grid.addArrangedSubview(row)
        }
        return grid
    }

    private func makeShuffleButton() -> UIView {
        var configuration = UIButton.Configuration.plain()
        configuration.title = String(localized: "Shuffle")
        configuration.image = UIImage(systemName: "shuffle")
        configuration.imagePadding = 6
        configuration.baseForegroundColor = Theme.Color.accentText
        return UIButton(configuration: configuration, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            HapticManager.shared.impact(.click)
            self.sceneIDs = PosterScene.shuffled(count: self.layout.panelCount)
            self.refreshScenes()
        })
    }

    private func makeTitleBody() -> UIView {
        for (field, placeholder) in [(titleField, String(localized: "Poster title")), (namesField, String(localized: "Names (optional), like ANA & LEO"))] {
            field.placeholder = placeholder
            field.font = Theme.TextStyle.body.font
            field.adjustsFontForContentSizeCategory = true
            field.borderStyle = .none
            field.backgroundColor = Theme.Color.surface
            field.layer.cornerRadius = Theme.Radius.sm
            field.layer.cornerCurve = .continuous
            field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: Theme.Space.md, height: 1))
            field.leftViewMode = .always
            field.clearButtonMode = .whileEditing
            field.returnKeyType = .done
            field.autocapitalizationType = .words
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
            field.addAction(UIAction { [weak self] _ in self?.refreshTitlePreview() }, for: .editingChanged)
            field.addAction(UIAction { [weak field] _ in field?.resignFirstResponder() }, for: .editingDidEndOnExit)
        }
        styleRow.onChoose = { [weak self] index in
            self?.style = PosterTitleStyle.allCases[index]
            self?.refreshTitlePreview()
        }
        titlePreview.contentMode = .scaleAspectFit
        titlePreview.backgroundColor = UIColor(hex: 0x07050C)
        titlePreview.layer.cornerRadius = Theme.Radius.md
        titlePreview.layer.cornerCurve = .continuous
        titlePreview.clipsToBounds = true
        titlePreview.heightAnchor.constraint(equalTo: titlePreview.widthAnchor, multiplier: 0.24).isActive = true
        titlePreview.isAccessibilityElement = true
        let stack = UIStackView(arrangedSubviews: [titleField, namesField, styleRow, titlePreview])
        stack.axis = .vertical
        stack.spacing = Theme.Space.md
        return stack
    }

    private func refreshCast() {
        castRow.select(cast == .solo ? 0 : 1)
        castSlots[1].isHidden = cast == .solo
        for (index, slot) in castSlots.enumerated() {
            slot.configure(photo: photos[index], check: faceChecks[index])
        }
    }

    private func chooseLayout(_ layout: PosterLayout) {
        self.layout = layout
        sceneIDs = PosterScene.filled(sceneIDs, count: layout.panelCount)
        refreshLayoutCards()
        refreshScenes()
        refreshCost()
    }

    private func refreshLayoutCards() {
        layoutCards.forEach { $0.setChosen($0.layout == layout) }
    }

    /// Tapping a chosen scene frees its slot; tapping another when every slot is taken replaces the last one.
    private func toggleScene(_ id: String) {
        HapticManager.shared.selectionChanged()
        if let index = sceneIDs.firstIndex(of: id) {
            guard sceneIDs.count > 1 else { return }
            sceneIDs.remove(at: index)
        } else if sceneIDs.count < layout.panelCount {
            sceneIDs.append(id)
        } else {
            sceneIDs[sceneIDs.count - 1] = id
        }
        refreshScenes()
        refreshCost()
    }

    private func refreshScenes() {
        for chip in sceneChips {
            chip.setOrder(sceneIDs.firstIndex(of: chip.scene.id).map { $0 + 1 })
        }
        scenesHeader.setStyledText(String(localized: "Scenes · \(sceneIDs.count) of \(layout.panelCount)"), .title2)
    }

    /// Sets the lettering off the main thread, since its glow and shadows cost a slow phone a frame or more per
    /// keystroke; only the newest request lands.
    private func refreshTitlePreview() {
        let title = PosterTitle.clean(titleField.text ?? "")
        let names = PosterTitle.clean(namesField.text ?? "", limit: PosterTitle.maxNamesLength)
        let style = style
        previewTicket += 1
        let ticket = previewTicket
        titlePreview.accessibilityLabel = String(localized: "Title preview: \(title)")
        Task.detached(priority: .userInitiated) {
            let image = Self.renderTitlePreview(title: title, names: names, style: style)
            await MainActor.run { [weak self] in
                guard let self, ticket == self.previewTicket else { return }
                self.titlePreview.image = image
            }
        }
    }

    private nonisolated static func renderTitlePreview(title: String, names: String, style: PosterTitleStyle) -> UIImage {
        let size = CGSize(width: 1032, height: 212)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor(hex: 0x07050C).setFill()
            renderer.cgContext.fill(CGRect(origin: .zero, size: size))
            PosterTitleLockup.draw(title: title, names: names, style: style, in: CGRect(origin: .zero, size: size).insetBy(dx: 0, dy: 8), context: renderer.cgContext)
        }
    }

    private func refreshCost() {
        let panels = layout.panelCount
        let balance = CreditBalanceStore.shared.balance
        let cost = PosterCost(panels: panels, summary: balance?.edits, balanceEdits: balance.map(EditPrice.edits(of:)) ?? 0)
        let edits = EditPrice.label(edits: cost.total)
        var action = String(localized: "Make My Poster")
        if balance == nil {
            costLabel.text = edits
        } else if cost.isTaste {
            costLabel.text = String(localized: "Your opening scene is free. Plus or a pack of edits paints the rest.")
            action = String(localized: "Paint My Opening Scene")
        } else if cost.isFree {
            costLabel.text = balance?.edits?.premium != nil
                ? String(localized: "\(edits) · included with Plus")
                : String(localized: "\(edits) · free in your Pixie Week")
        } else if cost.isCovered {
            costLabel.text = cost.free > 0
                ? String(localized: "\(edits) · \(cost.free) free, \(cost.paid) from your balance")
                : String(localized: "\(edits) from your balance")
        } else {
            costLabel.text = String(localized: "\(edits) · you need \(cost.missing) more")
        }
        makeButton.title = sceneIDs.count < panels ? String(localized: "Pick \(panels - sceneIDs.count) More Scenes") : action
        sideBar.refresh()
    }

    private func refreshRecent() {
        let projects = PosterLibrary.shared.recent()
        recentSection.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !projects.isEmpty else { return }
        let header = UILabel()
        header.setStyledText(String(localized: "Your posters"), .title2)
        header.accessibilityTraits = .header
        recentStack.axis = .horizontal
        recentStack.spacing = Theme.Space.md
        recentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for project in projects.prefix(12) {
            recentStack.addArrangedSubview(recentTile(for: project))
        }
        let scroller = UIScrollView()
        scroller.showsHorizontalScrollIndicator = false
        scroller.translatesAutoresizingMaskIntoConstraints = false
        recentStack.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(recentStack)
        recentStack.pinEdges(to: scroller)
        NSLayoutConstraint.activate([
            recentStack.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor),
            scroller.heightAnchor.constraint(equalToConstant: 150)
        ])
        recentSection.addArrangedSubview(header)
        recentSection.addArrangedSubview(scroller)
    }

    private func recentTile(for project: PosterProject) -> UIView {
        let button = UIButton(primaryAction: UIAction { [weak self] _ in
            self?.open(project, cast: PosterLibrary.shared.cast(of: project), shootSlots: [])
        })
        button.imageView?.contentMode = .scaleAspectFill
        button.clipsToBounds = true
        button.layer.cornerRadius = Theme.Radius.sm
        button.backgroundColor = UIColor(hex: 0x07050C)
        button.translatesAutoresizingMaskIntoConstraints = false
        let aspect = project.layout.canvasSize.width / project.layout.canvasSize.height
        button.widthAnchor.constraint(equalTo: button.heightAnchor, multiplier: aspect).isActive = true
        button.accessibilityLabel = project.title.isEmpty ? String(localized: "Poster") : project.title
        Task.detached(priority: .utility) {
            let artwork = PosterArtwork(layout: project.layout, panels: PosterLibrary.shared.images(of: project), faces: [:], sceneIDs: project.sceneIDs,
                                        title: project.title, names: project.names, style: PosterTitleStyle(storedValue: project.titleStyle), activeSlot: nil)
            let image = PosterRenderer.render(artwork, width: 360)
            await MainActor.run {
                var configuration = UIButton.Configuration.plain()
                configuration.background.image = image
                configuration.background.imageContentMode = .scaleAspectFill
                button.configuration = configuration
            }
        }
        return button
    }

    private func pickPhoto(for slot: Int) {
        HapticManager.shared.impact(.click)
        pickingSlot = slot
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = 1
        configuration.filter = .images
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        present(picker, animated: true)
    }

    func setPhoto(_ picked: UIImage, slot: Int) {
        let image = PickedPhoto.fitted(picked)
        photos[slot] = image
        faceChecks[slot] = .unknown
        refreshCast()
        Task { [weak self] in
            let faces = await PosterFaces.faces(in: image)
            guard let self, self.photos[slot] === image else { return }
            self.faceChecks[slot] = faces.isEmpty ? .none : (faces.count == 1 ? .one : .several)
            self.refreshCast()
        }
    }

    private func makeTapped() {
        guard sceneIDs.count == layout.panelCount else {
            HapticManager.shared.impact(.error)
            scrollView.scrollRectToVisible(scenesHeader.convert(scenesHeader.bounds, to: scrollView), animated: true)
            return
        }
        let needed = (0..<cast.photoCount).filter { photos[$0] == nil }
        if let missing = needed.first {
            HapticManager.shared.impact(.error)
            castSlots[missing].shake()
            scrollView.scrollRectToVisible(castSlots[missing].convert(castSlots[missing].bounds, to: scrollView), animated: true)
            return
        }
        if AIConsentViewController.presentIfNeeded(from: self, onContinue: { [weak self] in self?.makeTapped() }) {
            return
        }
        guard ModelFeatures.isAvailable else { return }
        guard let balance = CreditBalanceStore.shared.balance else {
            makeOnceBalanceIsKnown()
            return
        }
        let cost = PosterCost(panels: layout.panelCount, summary: balance.edits, balanceEdits: EditPrice.edits(of: balance))
        guard !cost.paintable.isEmpty else {
            CreditStoreViewController.present(from: self, shortfall: cost.missing, poster: PosterOffer(preview: nil))
            return
        }
        let cast = Array(photos.prefix(cast.photoCount).compactMap { $0 })
        let project = PosterProject(layout: layout, cast: self.cast, sceneIDs: sceneIDs, title: PosterTitle.clean(titleField.text ?? ""),
                                    names: PosterTitle.clean(namesField.text ?? "", limit: PosterTitle.maxNamesLength), titleStyle: style.rawValue)
        PosterLibrary.shared.save(project)
        PosterLibrary.shared.storeCast(cast, for: project)
        MidgarLog.info("Poster started: \(layout.rawValue), \(self.cast.rawValue)", category: .poster)
        open(project, cast: cast, shootSlots: cost.paintable)
    }

    /// Reads the balance before a poster starts when it is not known yet, since what gets painted depends on it.
    private func makeOnceBalanceIsKnown() {
        guard !makeButton.isLoading else { return }
        makeButton.isLoading = true
        Task {
            await CreditBalanceStore.shared.refresh()
            makeButton.isLoading = false
            if CreditBalanceStore.shared.balance == nil {
                HapticManager.shared.impact(.error)
                costLabel.text = String(localized: "Couldn't check your edits. Check your connection and try again.")
            } else {
                makeTapped()
            }
        }
    }

    private func open(_ project: PosterProject, cast: [UIImage], shootSlots: [Int]) {
        HapticManager.shared.impact(.click)
        navigationController?.pushViewController(PosterBoardViewController(project: project, cast: cast, shootSlots: shootSlots), animated: true)
    }

    #if DEBUG
    func makeForTesting() {
        makeTapped()
    }

    func applyDemo(cast: PosterCast, photos: [UIImage], layout: PosterLayout, sceneIDs: [String], title: String, names: String) {
        self.cast = cast
        for (index, photo) in photos.enumerated() {
            self.photos[index] = PickedPhoto.fitted(photo)
            faceChecks[index] = .one
        }
        self.layout = layout
        self.sceneIDs = sceneIDs
        titleField.text = title
        namesField.text = names
        refreshCast()
        refreshLayoutCards()
        refreshScenes()
        refreshTitlePreview()
        refreshCost()
    }
    #endif
}

extension PosterStudioViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider else { return }
        let slot = pickingSlot
        Task { [weak self] in
            do {
                let image = try await PickedPhoto.load(from: provider)
                self?.setPhoto(image, slot: slot)
            } catch {
                MidgarLog.error("Poster photo could not be loaded: \(error.localizedDescription)", category: .poster)
            }
        }
    }
}
