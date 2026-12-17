import UIKit

class MainSplitViewController: UISplitViewController {
    
    private var sidebarViewController: SidebarViewController!
    private var chatViewController: ChatGenerationViewController!
    private var detailNavigationController: UINavigationController!
    private var galleryViewController: GalleryViewController?
    private var creditsViewController: CreditsMainViewController?
    private var settingsViewController: SettingsViewController?
    private var adminViewController: AdminDashboardViewController?
    private var selectedSection: SidebarSection = .chat {
        didSet { Self.persist(selectedSection) }
    }
    private static let selectedSectionKey = "pixie.selectedSection"
    #if DEBUG
    var demoLaunch: DemoLaunch?
    private var demoLaunched = false
    #endif
    
    init() {
        super.init(style: .doubleColumn)
    }
    
    required init?(coder: NSCoder) {
        super.init(style: .doubleColumn)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        view.backgroundColor = Theme.Color.canvas
        preferredDisplayMode = .oneBesideSecondary
        preferredSplitBehavior = .tile
        presentsWithGesture = true
        preferredPrimaryColumnWidth = Self.regularPrimaryColumnWidth
        minimumPrimaryColumnWidth = 280
        maximumPrimaryColumnWidth = Self.regularMaximumPrimaryColumnWidth
        
        setupViewControllers()
        setupDelegate()
        
        displayModeButtonVisibility = .automatic
    }
    
    /// UIKit can lay a split view out before `viewDidLoad` has installed its columns, so nothing
    /// here touches a child until setup has assigned it.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard chatViewController != nil else { return }
        alignColumnsToFold()
        alignTitleToContent()
        chatViewController.setShowsSidebarReveal(isSidebarHidden)
    }

    /// Whether the sidebar is away on a window wide enough to hold it, which is when the detail
    /// has to offer its own way back: the system's display mode button only appears in a
    /// navigation bar, and the chat hides that bar to draw its own top one.
    var isSidebarHidden: Bool {
        !isCollapsed && (displayMode == .secondaryOnly || displayMode == .primaryHidden)
    }

    /// Puts the sidebar away or brings it back, the same two states the system's display mode
    /// button walks between.
    func setSidebarHidden(_ hidden: Bool) {
        guard !isCollapsed else { return }
        preferredDisplayMode = hidden ? .secondaryOnly : .oneBesideSecondary
    }

    /// The detail pane's large title sits on the same margin as the cards below it: the screen
    /// margin, or where a screen's centred column starts once the pane is wider than that column.
    private func alignTitleToContent(for viewController: UIViewController? = nil) {
        guard let bar = detailNavigationController?.navigationBar else { return }
        let shown = viewController ?? detailNavigationController.topViewController
        let width = bar.bounds.inset(by: bar.safeAreaInsets).width
        let margin = (shown as? TitleColumnAligned)?.titleInset(forWidth: width) ?? Theme.screenMargin(for: traitCollection)
        var margins = bar.directionalLayoutMargins
        guard abs(margins.leading - margin) > 0.5 || abs(margins.trailing - margin) > 0.5 else { return }
        margins.leading = margin
        margins.trailing = margin
        bar.directionalLayoutMargins = margins
    }

    /// With the device folded like a book the sidebar fills the page left of the fold and the
    /// detail column the page right of it, so no column straddles the fold. Otherwise the
    /// columns keep their usual widths.
    private func alignColumnsToFold() {
        guard !isCollapsed, let detailNavigationController else { return }
        let fold = FoldGeometry.activeFold(in: view)
        let verticalFold = fold?.orientation == .vertical ? fold : nil
        let primaryWidth = verticalFold?.frame.minX ?? Self.regularPrimaryColumnWidth
        let detailInset = verticalFold.map { $0.frame.width } ?? 0
        if abs(preferredPrimaryColumnWidth - primaryWidth) > 0.5 {
            maximumPrimaryColumnWidth = max(Self.regularMaximumPrimaryColumnWidth, primaryWidth)
            preferredPrimaryColumnWidth = primaryWidth
        }
        if abs(detailNavigationController.additionalSafeAreaInsets.left - detailInset) > 0.5 {
            detailNavigationController.additionalSafeAreaInsets.left = detailInset
        }
    }

    private static let regularPrimaryColumnWidth: CGFloat = 320
    private static let regularMaximumPrimaryColumnWidth: CGFloat = 400

    private func setupViewControllers() {
        sidebarViewController = SidebarViewController()
        sidebarViewController.delegate = self
        sidebarViewController.initialSection = restoredSection()
        
        chatViewController = ChatGenerationViewController()
        #if DEBUG
        chatViewController.demoMode = demoLaunch?.scenario
        #endif
        detailNavigationController = UINavigationController(rootViewController: chatViewController)
        detailNavigationController.delegate = self
        
        setViewController(sidebarViewController, for: .primary)
        setViewController(detailNavigationController, for: .secondary)

        setViewController(detailNavigationController, for: .compact)
    }
    
    /// The section saved by the last session, used only when the window is wide enough for the
    /// sidebar and never during a demo launch, so compact phones keep opening on the chat.
    private func restoredSection() -> SidebarSection {
        #if DEBUG
        if demoLaunch != nil { return .chat }
        #endif
        guard traitCollection.horizontalSizeClass == .regular,
              let raw = UserDefaults.standard.object(forKey: Self.selectedSectionKey) as? Int,
              let section = SidebarSection(rawValue: raw) else { return .chat }
        return section
    }

    private static func persist(_ section: SidebarSection) {
        UserDefaults.standard.set(section.rawValue, forKey: selectedSectionKey)
    }

    private func setupDelegate() {
        delegate = self
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        
        if traitCollection.horizontalSizeClass != previousTraitCollection?.horizontalSizeClass {
            adaptToSizeClass()
        }
    }
    
    private func adaptToSizeClass() {
        if traitCollection.horizontalSizeClass == .compact {
            preferredDisplayMode = .secondaryOnly
        } else {
            preferredDisplayMode = .oneBesideSecondary
        }
    }
    
    func showViewController(_ viewController: UIViewController, animated: Bool = true) {
        if isCollapsed {
            if !detailNavigationController.viewControllers.contains(where: { $0 === viewController }) {
                detailNavigationController.pushViewController(viewController, animated: animated)
            } else {
                detailNavigationController.popToViewController(viewController, animated: animated)
            }
        } else {
            if detailNavigationController.viewControllers.first !== viewController {
                detailNavigationController.setViewControllers([viewController], animated: false)
                detailNavigationController.setNavigationBarHidden(viewController === chatViewController, animated: false)
            }
        }
    }
    
    func navigateToSection(_ section: SidebarSection, animated: Bool = true) {
        selectedSection = section
        sidebarViewController.select(section)
        showViewController(viewController(for: section), animated: animated)
    }

    @objc func commandNewChat(_ sender: Any?) {
        navigateToSection(.chat)
        chatViewController.newChatTapped()
    }

    @objc func commandShowPoster(_ sender: Any?) {
        PosterStudioViewController.present(from: self)
    }

    @objc func commandShowChat(_ sender: Any?) {
        navigateToSection(.chat)
    }

    @objc func commandShowGallery(_ sender: Any?) {
        navigateToSection(.gallery)
    }

    @objc func commandShowEdits(_ sender: Any?) {
        navigateToSection(.credits)
    }

    @objc func commandShowSettings(_ sender: Any?) {
        navigateToSection(.settings)
    }

    @objc func commandToggleSidebar(_ sender: Any?) {
        setSidebarHidden(!isSidebarHidden)
    }

    @objc func commandGenerate(_ sender: Any?) {
        guard isShowingChat else { return }
        chatViewController.generateFromComposer()
    }

    @objc func commandFocusPrompt(_ sender: Any?) {
        navigateToSection(.chat)
        DispatchQueue.main.async { [weak self] in
            self?.chatViewController.focusComposer()
        }
    }

    @objc func commandSaveImage(_ sender: Any?) {
        chatViewController.saveLatestImage()
    }

    /// The shortcut a chat command answers to is only live on the chat: the same keys do nothing on the gallery.
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(commandGenerate(_:)):
            return isShowingChat
        case #selector(commandSaveImage(_:)):
            return isShowingChat && chatViewController.hasSavableImage
        case #selector(commandShowPoster(_:)):
            return ModelFeatures.isAvailable
        case #selector(commandToggleSidebar(_:)):
            return !isCollapsed
        default:
            return super.canPerformAction(action, withSender: sender)
        }
    }

    private var isShowingChat: Bool {
        detailNavigationController.topViewController === chatViewController
    }

    private func viewController(for section: SidebarSection) -> UIViewController {
        switch section {
        case .chat:
            return chatViewController
            
        case .gallery:
            if galleryViewController == nil {
                galleryViewController = GalleryViewController()
            }
            return galleryViewController!
            
        case .credits:
            if creditsViewController == nil {
                creditsViewController = CreditsMainViewController()
            }
            return creditsViewController!
            
        case .settings:
            if settingsViewController == nil {
                settingsViewController = SettingsViewController()
            }
            return settingsViewController!
            
        case .admin:
            if adminViewController == nil {
                adminViewController = AdminDashboardViewController()
            }
            return adminViewController!
        }
    }

    private func section(of viewController: UIViewController) -> SidebarSection {
        switch viewController {
        case is GalleryViewController: return .gallery
        case is CreditsMainViewController: return .credits
        case is SettingsViewController: return .settings
        case is AdminDashboardViewController: return .admin
        default: return .chat
        }
    }

    /// Folding to a single column keeps the person where they were: the chat becomes the root
    /// again with the section they were viewing pushed on top, so Back leads to the chat.
    private func restoreCollapsedStack() {
        let stack = detailNavigationController.viewControllers
        guard let first = stack.first, first !== chatViewController else { return }
        detailNavigationController.setViewControllers([chatViewController] + stack, animated: false)
    }

    /// Unfolding to two columns keeps the person where they were: the section on top of the
    /// chat becomes the detail column and the sidebar selects it.
    private func restoreExpandedStack() {
        let stack = detailNavigationController.viewControllers
        guard stack.first === chatViewController, stack.count > 1 else { return }
        let remaining = Array(stack.dropFirst())
        selectedSection = section(of: remaining[0])
        detailNavigationController.setViewControllers(remaining, animated: false)
        sidebarViewController.select(selectedSection)
    }
}

extension MainSplitViewController: UISplitViewControllerDelegate {
    
    func splitViewController(_ svc: UISplitViewController,
                             topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column) -> UISplitViewController.Column {
        return .secondary
    }

    func splitViewControllerDidCollapse(_ svc: UISplitViewController) {
        restoreCollapsedStack()
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        restoreExpandedStack()
    }

    func splitViewController(_ splitViewController: UISplitViewController,
                             displayModeForExpandingToProposedDisplayMode proposedDisplayMode: UISplitViewController.DisplayMode) -> UISplitViewController.DisplayMode {
        return .oneBesideSecondary
    }
}

extension MainSplitViewController: SidebarViewControllerDelegate {
    func sidebarViewController(_ controller: SidebarViewController, didSelectSection section: SidebarSection) {
        navigateToSection(section)
    }

    /// The sidebar's two create paths: a fresh conversation in the chat, and the poster studio,
    /// which otherwise lives only on the home banner.
    func sidebarViewController(_ controller: SidebarViewController, didSelectAction action: SidebarAction) {
        switch action {
        case .newChat:
            navigateToSection(.chat)
            chatViewController.newChatTapped()
        case .poster:
            PosterStudioViewController.present(from: self)
        }
    }

    /// A one-tap edit picked from the sidebar's shelf runs in the chat, which is where every
    /// edit starts, so the room changes first and the chat asks for the photo once it is up.
    func sidebarViewController(_ controller: SidebarViewController, didSelectPreset preset: EditPreset) {
        navigateToSection(.chat)
        chatViewController.queuePreset(preset)
    }
}

#if DEBUG
extension MainSplitViewController {
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard let demoLaunch, !demoLaunched else { return }
        demoLaunched = true
        if demoLaunch.section != .chat {
            navigateToSection(demoLaunch.section, animated: false)
        }
        demoLaunch.afterLaunch?(self, detailNavigationController)
    }
}
#endif

extension MainSplitViewController: UINavigationControllerDelegate {
    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        alignTitleToContent(for: viewController)
    }
}

/// A detail screen laid out as a centred column, whose large title starts where that column does.
protocol TitleColumnAligned: AnyObject {
    func titleInset(forWidth width: CGFloat) -> CGFloat
}
