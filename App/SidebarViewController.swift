import MidgarBoardUI
import UIKit

nonisolated enum SidebarSection: Int, CaseIterable {
    case chat
    case gallery
    case credits
    case settings
    case admin
    
    var title: String {
        switch self {
        case .chat: return String(localized: "Generate")
        case .gallery: return String(localized: "Gallery")
        case .credits: return String(localized: "Edits")
        case .settings: return String(localized: "Settings")
        case .admin: return String(localized: "Admin")
        }
    }
    
    var icon: UIImage? {
        UIImage(systemName: symbolName)
    }

    var symbolName: String {
        switch self {
        case .chat: return "sparkles"
        case .gallery: return "photo.stack"
        case .credits: return "dollarsign.circle"
        case .settings: return "gearshape.fill"
        case .admin: return "person.badge.shield.checkmark"
        }
    }
}

/// Plain bar items for the foot of a vertical bar, each with an icon and a title: the system
/// drops a custom view from that bar, and a title alone never turns vertical.
enum PixieBarItems {
    static func action(_ title: String, _ symbol: String, _ handler: @escaping @MainActor () -> Void) -> UIBarButtonItem {
        UIBarButtonItem(
            title: title,
            image: UIImage(systemName: symbol),
            primaryAction: UIAction { _ in handler() }
        )
    }

    /// The rooms Pixie has, one press each, leaving out the room the person is already in.
    static func rooms(without current: SidebarSection, open: @escaping @MainActor (SidebarSection) -> Void) -> [UIBarButtonItem] {
        [SidebarSection.chat, .gallery, .credits, .settings]
            .filter { $0 != current }
            .map { section in
                let item = action(section.title, section.symbolName) { open(section) }
                VerticalBar.rank(item, .standard)
                return item
            }
    }
}

/// Hands one screen's foot items to the system bar while the system draws it down a side edge,
/// and puts the toolbar away otherwise, where the same items would be a strip along the bottom
/// and take the composer's room.
@MainActor
final class SideBarHost {
    private unowned let controller: UIViewController
    private let makeItems: () -> [UIBarButtonItem]
    private(set) var isVertical = false

    init(_ controller: UIViewController, items: @escaping () -> [UIBarButtonItem]) {
        self.controller = controller
        self.makeItems = items
        VerticalBar.observe(controller) { [weak self] _ in self?.refresh() }
    }

    /// Rebuilds the foot from the traits the screen has now, and from whatever it has changed
    /// since the last call.
    func refresh() {
        let vertical = VerticalBar.isPresent(in: controller.traitCollection)
        isVertical = vertical
        let items = vertical ? makeItems() : []
        controller.setToolbarItems(items.isEmpty ? nil : items, animated: false)
        syncToolbar()
    }

    /// Shows the toolbar only while this screen is the visible one and its bar runs down a side.
    func syncToolbar() {
        guard let navigation = controller.navigationController,
              navigation.topViewController === controller else { return }
        let hidden = !isVertical
        guard navigation.isToolbarHidden != hidden else { return }
        navigation.setToolbarHidden(hidden, animated: false)
    }

    /// Puts the toolbar away as this screen leaves, so a screen that never opted in does not
    /// inherit the previous one's foot.
    func release() {
        guard let navigation = controller.navigationController, !navigation.isToolbarHidden else { return }
        navigation.setToolbarHidden(true, animated: false)
    }
}

/// Draws the 28-point gradient tile with a white glyph that stands in front of a sidebar row.
private enum SidebarBadge {
    static let size = CGSize(width: 28, height: 28)

    static func image(symbol: String, traits: UITraitCollection) -> UIImage {
        render(symbol: symbol) { rect, context in
            let colors = Theme.Color.gradient.map { $0.resolvedColor(with: traits).cgColor } as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) else { return }
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: rect.width, y: rect.height), options: [])
        }
    }

    /// The tile a one-tap edit wears, in its own tint rather than the app gradient.
    static func image(symbol: String, tint: UIColor, traits: UITraitCollection) -> UIImage {
        render(symbol: symbol) { rect, context in
            tint.resolvedColor(with: traits).setFill()
            context.fill(rect)
        }
    }

    private static func render(symbol: String, fill: (CGRect, UIGraphicsImageRendererContext) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { context in
            let rect = CGRect(origin: .zero, size: size)
            UIBezierPath(roundedRect: rect, cornerRadius: size.width * 0.3).addClip()
            fill(rect, context)
            let configuration = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            guard let glyph = UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
            glyph.draw(in: CGRect(
                x: (size.width - glyph.size.width) / 2,
                y: (size.height - glyph.size.height) / 2,
                width: glyph.size.width,
                height: glyph.size.height
            ))
        }
    }
}

nonisolated private enum SidebarItem: Hashable {
    case room(SidebarSection)
    case action(SidebarAction)
    case preset(EditPreset)
}

nonisolated enum SidebarAction: Hashable {
    case newChat
    case poster

    var title: String {
        switch self {
        case .newChat: return String(localized: "New Chat")
        case .poster: return String(localized: "Movie Poster")
        }
    }

    var symbolName: String {
        switch self {
        case .newChat: return "square.and.pencil"
        case .poster: return "theatermasks.fill"
        }
    }

    @MainActor
    var tint: UIColor {
        switch self {
        case .newChat: return Theme.Color.accent
        case .poster: return UIColor(hex: 0xF26B4F)
        }
    }
}

protocol SidebarViewControllerDelegate: AnyObject {
    func sidebarViewController(_ controller: SidebarViewController, didSelectSection section: SidebarSection)
    func sidebarViewController(_ controller: SidebarViewController, didSelectAction action: SidebarAction)
    func sidebarViewController(_ controller: SidebarViewController, didSelectPreset preset: EditPreset)
}

extension SidebarViewControllerDelegate {
    func sidebarViewController(_ controller: SidebarViewController, didSelectPreset preset: EditPreset) {}
}

class SidebarViewController: UIViewController {

    weak var delegate: SidebarViewControllerDelegate?
    var initialSection: SidebarSection = .chat

    private static let roomsSection = 0
    private static let createSection = 1
    private static let presetsSection = 2

    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, SidebarItem>!
    private var sections: [SidebarSection] = []
    private var presets: [EditPreset] = []

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Pixie"

        setupSections()
        setupCollectionView()
        configureDataSource()
        applySnapshot()
        selectInitialItem()
    }

    private func setupSections() {
        sections = [.chat, .gallery, .credits, .settings]

        if AuthenticationManager.shared.currentUser?.isAdmin == true {
            sections.append(.admin)
        }
        presets = EditPreset.all()
    }

    private func setupCollectionView() {
        let layout = UICollectionViewCompositionalLayout { section, environment in
            Self.sectionLayout(section, environment)
        }

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.backgroundColor = Theme.Color.canvas
        collectionView.delegate = self
        view.backgroundColor = Theme.Color.canvas
        view.addSubview(collectionView)

        let foot = MidgarBugBoard.sidebarFoot()
        foot.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(foot)
        NSLayoutConstraint.activate([
            collectionView.topAnchor.constraint(equalTo: view.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: foot.topAnchor),
            foot.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            foot.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            foot.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private static func sectionLayout(_ section: Int, _ environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        var configuration = UICollectionLayoutListConfiguration(appearance: .sidebar)
        configuration.backgroundColor = Theme.Color.canvas
        configuration.showsSeparators = false
        configuration.headerMode = section == presetsSection ? .supplementary : .none
        return NSCollectionLayoutSection.list(using: configuration, layoutEnvironment: environment)
    }

    private func configureDataSource() {
        let roomRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, SidebarSection> { cell, indexPath, section in
            cell.isAccessibilityElement = true
            cell.accessibilityLabel = section.title
            cell.configurationUpdateHandler = { cell, state in
                var content = UIListContentConfiguration.sidebarCell()
                content.text = section.title
                content.textProperties.font = Theme.TextStyle.headline.font
                content.textProperties.color = state.isSelected ? Theme.Color.accentText : Theme.Color.ink
                content.image = SidebarBadge.image(symbol: section.symbolName, traits: state.traitCollection)
                content.imageProperties.reservedLayoutSize = SidebarBadge.size
                content.imageProperties.maximumSize = SidebarBadge.size
                content.imageToTextPadding = Theme.Space.md
                cell.contentConfiguration = content

                var background = UIBackgroundConfiguration.clear()
                background.backgroundColor = state.isSelected ? Theme.Color.accentSoft : .clear
                background.cornerRadius = Theme.Radius.md
                background.backgroundInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
                cell.backgroundConfiguration = background

                cell.accessibilityTraits = state.isSelected ? [.button, .selected] : .button
            }
        }

        let actionRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, SidebarAction> { cell, indexPath, action in
            var content = UIListContentConfiguration.sidebarCell()
            content.text = action.title
            content.textProperties.font = Theme.TextStyle.headline.font
            content.textProperties.color = Theme.Color.ink
            content.image = SidebarBadge.image(symbol: action.symbolName, tint: action.tint, traits: cell.traitCollection)
            content.imageProperties.reservedLayoutSize = SidebarBadge.size
            content.imageProperties.maximumSize = SidebarBadge.size
            content.imageToTextPadding = Theme.Space.md
            cell.contentConfiguration = content
            cell.backgroundConfiguration = UIBackgroundConfiguration.clear()
            cell.accessibilityLabel = action.title
            cell.accessibilityTraits = .button
        }

        let presetRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, EditPreset> { cell, indexPath, preset in
            var content = UIListContentConfiguration.subtitleCell()
            content.text = preset.title
            content.textProperties.font = Theme.TextStyle.subhead.font
            content.textProperties.color = Theme.Color.ink
            content.textProperties.numberOfLines = 1
            content.secondaryText = preset.subtitle
            content.secondaryTextProperties.font = Theme.TextStyle.footnote.font
            content.secondaryTextProperties.color = Theme.Color.inkSecondary
            content.secondaryTextProperties.numberOfLines = 1
            content.image = SidebarBadge.image(symbol: preset.symbol, tint: preset.tint, traits: cell.traitCollection)
            content.imageProperties.reservedLayoutSize = SidebarBadge.size
            content.imageProperties.maximumSize = SidebarBadge.size
            content.imageToTextPadding = Theme.Space.md
            cell.contentConfiguration = content
            cell.backgroundConfiguration = UIBackgroundConfiguration.clear()
            cell.accessibilityLabel = preset.title
            cell.accessibilityHint = preset.subtitle
            cell.accessibilityTraits = .button
        }

        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(elementKind: UICollectionView.elementKindSectionHeader) { header, _, _ in
            var content = UIListContentConfiguration.groupedHeader()
            content.text = String(localized: "One-tap edits")
            content.textProperties.font = Theme.TextStyle.caption.font
            content.textProperties.color = Theme.Color.inkSecondary
            header.contentConfiguration = content
        }

        dataSource = UICollectionViewDiffableDataSource<Int, SidebarItem>(collectionView: collectionView) { (collectionView: UICollectionView, indexPath: IndexPath, item: SidebarItem) in
            switch item {
            case .room(let section):
                return collectionView.dequeueConfiguredReusableCell(using: roomRegistration, for: indexPath, item: section)
            case .action(let action):
                return collectionView.dequeueConfiguredReusableCell(using: actionRegistration, for: indexPath, item: action)
            case .preset(let preset):
                return collectionView.dequeueConfiguredReusableCell(using: presetRegistration, for: indexPath, item: preset)
            }
        }

        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }
    }

    /// The create rows: the poster studio needs the hosted models, so a region without them is
    /// offered only a new chat, as the home banner and the edit tiles already do.
    private static var createActions: [SidebarAction] {
        ModelFeatures.isAvailable ? [.newChat, .poster] : [.newChat]
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Int, SidebarItem>()
        snapshot.appendSections([Self.roomsSection, Self.createSection, Self.presetsSection])
        snapshot.appendItems(sections.map(SidebarItem.room), toSection: Self.roomsSection)
        snapshot.appendItems(Self.createActions.map(SidebarItem.action), toSection: Self.createSection)
        snapshot.appendItems(presets.map(SidebarItem.preset), toSection: Self.presetsSection)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func selectInitialItem() {
        let isExpanded = splitViewController.map { !$0.isCollapsed } ?? false
        let section = isExpanded && sections.contains(initialSection) ? initialSection : .chat
        select(section)

        if isExpanded {
            delegate?.sidebarViewController(self, didSelectSection: section)
        }
    }

    func select(_ section: SidebarSection) {
        guard isViewLoaded, sections.contains(section),
              let indexPath = dataSource.indexPath(for: .room(section)) else { return }
        collectionView.selectItem(at: indexPath, animated: false, scrollPosition: [])
    }

    func refreshSections() {
        setupSections()
        applySnapshot()
    }
}

extension SidebarViewController: UICollectionViewDelegate {

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        HapticManager.shared.impact(.click)
        switch item {
        case .room(let section):
            delegate?.sidebarViewController(self, didSelectSection: section)
        case .action(let action):
            collectionView.deselectItem(at: indexPath, animated: false)
            delegate?.sidebarViewController(self, didSelectAction: action)
        case .preset(let preset):
            collectionView.deselectItem(at: indexPath, animated: false)
            delegate?.sidebarViewController(self, didSelectPreset: preset)
        }
    }
}