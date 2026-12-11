import UIKit
import Photos


enum SuggestionsViewState {
    case suggestions
    case chat
}


class FullScreenSuggestionsView: UIView {
    static let topBarClearance: CGFloat = 76
    static let composerClearance: CGFloat = 120
    /// How far above the composer the last row rests so it clears the composer's soft edge, on top of
    /// the composer itself. The home layout is judged without it, as the rows above are meant to dissolve into it.
    static let composerFadeClearance: CGFloat = 56
    private static let sectionSpacing: CGFloat = 28
    private static let chipRowHeight: CGFloat = 44

    private let contentHost = UIView()
    private let topFade = CAGradientLayer()
    private lazy var collectionView: UICollectionView = {
        let layout = createLayout()
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = .clear
        cv.contentInsetAdjustmentBehavior = .never // duo-audit:ignore the view lays itself out from safeAreaInsets, the top bar and the composer
        cv.alwaysBounceVertical = true
        cv.delegate = self
        return cv
    }()
    private var appliedTopInset: CGFloat = 0
    private static let compactEnterHeight: CGFloat = 560
    private static let compactExitHeight: CGFloat = 600
    private static let compactSideBySideWidth: CGFloat = 400
    private static let bottomFadeLength: CGFloat = 18
    private static let veryShortEnterHeight: CGFloat = 300
    private static let veryShortExitHeight: CGFloat = 340
    private static let veryShortCardHeight: CGFloat = 104
    private static let veryShortCardChrome: CGFloat = 40
    private var isCompactHeight = false
    private var isVeryShort = false
    private var dataSource: UICollectionViewDiffableDataSource<SuggestionsSection, SuggestionItem>!
    var selectedSuggestionsManager: SelectedSuggestionsManager?
    var onPromptSelected: ((String) -> Void)?
    var onImageSelected: ((UIImage) -> Void)?
    var onEditImageTapped: (() -> Void)?
    var onSelectionChanged: (() -> Void)?
    var onImageTapped: ((UIImage) -> Void)?
    var onPresetSelected: ((EditPreset) -> Void)?
    var onSampleTapped: (() -> Void)?
    var onPhotoRemoved: (() -> Void)?
    /// Called with the photo of the edit whenever it changes, and with nil when there is none.
    var onPhotoChanged: ((UIImage?) -> Void)?
    var onIdeaSelected: ((String) -> Void)?
    var onPhotoIdeasAgreed: (() -> Void)?
    var onPhotoIdeasAsked: (() -> Void)?
    var onPlusWanted: (() -> Void)?
    var onPosterTapped: (() -> Void)?
    /// Whether a picked photo is looked at for ideas without a further tap, which the picker's line then says.
    var suggestsFromPickedPhoto = false {
        didSet {
            guard suggestsFromPickedPhoto != oldValue, selectedPhoto == nil, dataSource != nil else { return }
            var snapshot = dataSource.snapshot()
            snapshot.reloadSections([.editImage])
            dataSource.apply(snapshot, animatingDifferences: false)
        }
    }
    private var photoIdeas: PhotoIdeasState = .hidden
    private static let addImageItem = "add_image"
    private static let posterItem = "poster_banner"

    /// Today, or a DEBUG capture's `PX_DATE`.
    private static var presetDate: Date {
        #if DEBUG
        DemoMode.date ?? Date()
        #else
        Date()
        #endif
    }
    private static let sampleTileItem = "sample_tile"
    private static let selectedPhotoItem = "selected_photo"
    private var recentImages: [UIImage] = []
    private var selectedPhoto: UIImage?
    private var editSectionItems: [SuggestionItem] = []
    private let popularPresets = EditPreset.popular()
    private let moreEditPresets = EditPreset.moreEdits(on: FullScreenSuggestionsView.presetDate)
    private var selectedCreativeCategory = 0
    private var selectedModifierCategory = 0
    private var isEditMode = false
    private let haptics = HapticManager.shared
    private let quickActions = SuggestionsCatalog.quickActions
    private let editModeQuickActions = SuggestionsCatalog.editModeQuickActions
    private let creativePrompts = SuggestionsCatalog.creativePrompts
    private let stylePresets = SuggestionsCatalog.stylePresets
    private let modifierCategories = SuggestionsCatalog.modifierCategories
    private let modifiers = SuggestionsCatalog.modifiers
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
        setupDataSource()
        checkPhotoPermissions()
    }
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    private func setupUI() {
        backgroundColor = Theme.Color.canvas
        contentHost.translatesAutoresizingMaskIntoConstraints = false
        contentHost.backgroundColor = .clear
        addSubview(contentHost)
        contentHost.pinEdges(to: self)
        collectionView.translatesAutoresizingMaskIntoConstraints = false
        contentHost.addSubview(collectionView)
        collectionView.pinEdges(to: contentHost)
        topFade.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        contentHost.layer.mask = topFade
        registerCells()
        updateInsets()
    }
    private func registerCells() {
        collectionView.register(SuggestionsSectionHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: SuggestionsSectionHeaderView.reuseIdentifier)
        collectionView.register(CreativePromptsHeaderView.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: CreativePromptsHeaderView.reuseIdentifier)
        collectionView.register(ImageCell.self, forCellWithReuseIdentifier: ImageCell.reuseIdentifier)
        collectionView.register(SelectedPhotoCell.self, forCellWithReuseIdentifier: SelectedPhotoCell.reuseIdentifier)
        collectionView.register(PhotoDropZoneCell.self, forCellWithReuseIdentifier: PhotoDropZoneCell.reuseIdentifier)
        collectionView.register(SampleTileCell.self, forCellWithReuseIdentifier: SampleTileCell.reuseIdentifier)
        collectionView.register(PresetCell.self, forCellWithReuseIdentifier: PresetCell.reuseIdentifier)
        collectionView.register(PosterBannerCell.self, forCellWithReuseIdentifier: PosterBannerCell.reuseIdentifier)
        collectionView.register(MoreEditCell.self, forCellWithReuseIdentifier: MoreEditCell.reuseIdentifier)
        collectionView.register(QuickActionCell.self, forCellWithReuseIdentifier: QuickActionCell.reuseIdentifier)
        collectionView.register(PromptCardCell.self, forCellWithReuseIdentifier: PromptCardCell.reuseIdentifier)
        collectionView.register(StylePresetCell.self, forCellWithReuseIdentifier: StylePresetCell.reuseIdentifier)
        collectionView.register(ModifierChipCell.self, forCellWithReuseIdentifier: ModifierChipCell.reuseIdentifier)
        collectionView.register(CategoryChipCell.self, forCellWithReuseIdentifier: CategoryChipCell.reuseIdentifier)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        updateInsets()
        updateCompactHeight()
        updateEdgeFades()
    }
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updateInsets()
    }
    /// The floating top bar sits over the first rows, so content starts one bar-height below the
    /// safe area and the bottom leaves room for the composer.
    private func updateInsets() {
        let top = safeAreaInsets.top + Self.topBarClearance
        guard abs(top - appliedTopInset) > 0.5 else { return }
        let wasAtTop = collectionView.contentOffset.y <= -appliedTopInset + 1
        appliedTopInset = top
        collectionView.contentInset = UIEdgeInsets(top: top, left: 0, bottom: Self.composerClearance, right: 0)
        collectionView.verticalScrollIndicatorInsets = UIEdgeInsets(top: top, left: 0, bottom: Self.composerClearance, right: 0)
        if wasAtTop {
            collectionView.contentOffset = CGPoint(x: 0, y: -top)
        }
    }
    /// The scrollable band between the top bar and the composer; the home layout adapts to its height.
    private var visibleHeight: CGFloat {
        bounds.height - collectionView.contentInset.top - max(0, collectionView.contentInset.bottom - Self.composerFadeClearance)
    }
    /// A short band (a folded display, landscape, a small phone) drops the Recent strip and tightens the
    /// hero so the Popular edits stay above the composer. Entering and leaving use different heights so a
    /// growing composer cannot flip the layout back and forth.
    private func updateCompactHeight() {
        let height = visibleHeight
        guard height > 0 else { return }
        let compact = isCompactHeight ? height < Self.compactExitHeight : height < Self.compactEnterHeight
        let veryShort = isVeryShort ? height < Self.veryShortExitHeight : height < Self.veryShortEnterHeight
        guard compact != isCompactHeight || veryShort != isVeryShort else { return }
        isCompactHeight = compact
        isVeryShort = veryShort
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.applySnapshot()
            var snapshot = self.dataSource.snapshot()
            snapshot.reloadSections([.editImage, .presets])
            self.dataSource.apply(snapshot, animatingDifferences: false)
            self.collectionView.collectionViewLayout.invalidateLayout()
        }
    }
    /// Rows scrolling up under the top bar dissolve over its height, and rows scrolling down under the
    /// composer dissolve just above it, instead of being cut off or showing through the capsule.
    private func updateEdgeFades() {
        topFade.frame = bounds
        let inputs = EdgeFadeInputs(height: bounds.height, top: safeAreaInsets.top, bottom: collectionView.contentInset.bottom)
        guard inputs != edgeFadeInputs else { return }
        edgeFadeInputs = inputs
        let height = max(1, bounds.height)
        let start = min(1, safeAreaInsets.top / height)
        let end = min(1, (safeAreaInsets.top + 56) / height)
        let bottomStart = min(1, max(end, (height - collectionView.contentInset.bottom) / height))
        let bottomEnd = min(1, bottomStart + Self.bottomFadeLength / height)
        topFade.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor, UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        topFade.locations = [0, NSNumber(value: Double(start)), NSNumber(value: Double(end)), NSNumber(value: Double(bottomStart)), NSNumber(value: Double(bottomEnd))]
    }

    private var edgeFadeInputs: EdgeFadeInputs?
    private func section(at index: Int) -> SuggestionsSection? {
        guard let identifiers = dataSource?.snapshot().sectionIdentifiers, identifiers.indices.contains(index) else { return nil }
        return identifiers[index]
    }

    private struct Metrics {
        let width: CGFloat
        let contentWidth: CGFloat
        let sideInset: CGFloat

        init(width: CGFloat, traits: UITraitCollection, maxWidth: CGFloat = Theme.Width.grid) {
            self.width = width
            let margin = Theme.screenMargin(for: traits)
            contentWidth = max(0, min(width - margin * 2, maxWidth))
            sideInset = max(0, (width - contentWidth) / 2)
        }

        init(_ environment: NSCollectionLayoutEnvironment, maxWidth: CGFloat = Theme.Width.grid) {
            self.init(width: environment.container.effectiveContentSize.width, traits: environment.traitCollection, maxWidth: maxWidth)
        }
    }

    private static func maxContentWidth(of section: SuggestionsSection) -> CGFloat {
        section == .editImage || section == .photoIdeas || section == .feature ? Theme.Width.form : Theme.Width.grid
    }

    private func createLayout() -> UICollectionViewLayout {
        let layout = UICollectionViewCompositionalLayout { [weak self] sectionIndex, environment in
            guard let self = self, let section = self.section(at: sectionIndex) else { return Self.placeholderSection() }
            switch section {
            case .editImage:
                return self.createEditImageSection(environment: environment)
            case .recents:
                return self.createRecentsSection(environment: environment)
            case .presets:
                return self.createPopularSection(environment: environment)
            case .moreEdits:
                return self.createMoreEditsSection(environment: environment)
            case .quickActions:
                return self.createQuickActionsSection(environment: environment)
            case .creativePrompts:
                return self.createCreativePromptsSection(environment: environment)
            case .stylePresets:
                return self.createStylePresetsSection(environment: environment)
            case .promptModifiers:
                return self.createPromptModifiersSection(environment: environment)
            case .photoIdeas:
                return self.createPhotoIdeasSection(environment: environment)
            case .feature:
                return self.createFeatureSection(environment: environment)
            }
        }
        let config = UICollectionViewCompositionalLayoutConfiguration()
        config.interSectionSpacing = Self.sectionSpacing
        layout.configuration = config
        return layout
    }
    private static func placeholderSection() -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(1))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        return NSCollectionLayoutSection(group: group)
    }
    private func isTextEnlarged(_ environment: NSCollectionLayoutEnvironment) -> Bool {
        environment.traitCollection.preferredContentSizeCategory > .large
    }
    /// `base` points at the default text size, growing with Dynamic Type up to `cap` times so a
    /// tile keeps room for its label without taking over the screen.
    private func scaledSize(_ base: CGFloat, _ environment: NSCollectionLayoutEnvironment, cap: CGFloat = 2) -> CGFloat {
        let scaled = UIFontMetrics.default.scaledValue(for: base, compatibleWith: environment.traitCollection)
        return min(max(base, scaled), base * cap)
    }
    /// A fixed height at the default text size, and a self-sizing one when the text is larger
    /// so a label never clips inside its tile.
    private func rowHeight(_ base: CGFloat, _ environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutDimension {
        isTextEnlarged(environment) ? .estimated(base) : .absolute(base)
    }
    private func sectionHeader(estimatedHeight: CGFloat = 56) -> NSCollectionLayoutBoundarySupplementaryItem {
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(estimatedHeight))
        return NSCollectionLayoutBoundarySupplementaryItem(layoutSize: size, elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
    }
    /// In a short window the drop zone sits beside the sample card when the row is wide enough for both.
    private var sharesRowWithSample: Bool {
        let width = bounds.width - 2 * Theme.screenMargin(for: traitCollection)
        let hasSample = editSectionItems.contains { $0.marker == Self.sampleTileItem }
        return isCompactHeight && hasSample && min(width, Theme.Width.form) >= Self.compactSideBySideWidth
    }

    /// A pane wide enough for the drop zone to stand as a banner instead of a 16:9 letterbox, so
    /// the sample card and the poster stay above the composer.
    private var usesWideDropZone: Bool {
        guard !isCompactHeight else { return false }
        let metrics = Metrics(width: collectionView.bounds.width, traits: collectionView.traitCollection, maxWidth: Theme.Width.form)
        return metrics.contentWidth >= PhotoDropZoneCell.wideMinimumWidth
    }
    private func createEditImageSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment, maxWidth: Theme.Width.form)
        let compact = isCompactHeight
        let sideBySide = sharesRowWithSample
        let wideHero = !compact && metrics.contentWidth >= PhotoDropZoneCell.wideMinimumWidth
        let group: NSCollectionLayoutGroup
        if sideBySide {
            let gap = Theme.Space.md
            let rowHeight = max(SampleTileCell.height(forWidth: (metrics.contentWidth - gap) / 2), isVeryShort ? PhotoDropZoneCell.compactRowHeight : PhotoDropZoneCell.compactHeight)
            let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(0.5), heightDimension: .fractionalHeight(1.0)))
            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(rowHeight))
            group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, repeatingSubitem: item, count: 2)
            group.interItemSpacing = .fixed(gap)
        } else {
            let items = editSectionItems.map { item -> NSCollectionLayoutItem in
                let height: CGFloat
                if item.marker == Self.sampleTileItem {
                    height = SampleTileCell.height(forWidth: metrics.contentWidth)
                } else if item.marker == Self.selectedPhotoItem {
                    height = SelectedPhotoCell.height(forWidth: metrics.contentWidth, compact: compact)
                } else if wideHero {
                    height = PhotoDropZoneCell.wideHeight
                } else {
                    height = compact ? PhotoDropZoneCell.compactRowHeight : metrics.contentWidth * 9 / 16
                }
                let isDropZone = item.marker == Self.addImageItem
                let dimension: NSCollectionLayoutDimension = isDropZone && !compact && !wideHero ? .estimated(height) : .absolute(height)
                return NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: dimension))
            }
            let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .estimated(240))
            group = NSCollectionLayoutGroup.vertical(layoutSize: groupSize, subitems: items) // duo-audit:ignore vertical group: the hero card and the sample card stack on top of each other
            group.interItemSpacing = .fixed(Theme.Space.md)
        }
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader()]
        return section
    }
    private func createFeatureSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment, maxWidth: Theme.Width.form)
        let height = PosterBannerCell.height(forWidth: metrics.contentWidth, traits: environment.traitCollection)
        let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        return section
    }
    private func createRecentsSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment, maxWidth: Theme.Width.form)
        let side = scaledSize(72, environment, cap: 1.4)
        let itemSize = NSCollectionLayoutSize(widthDimension: .absolute(side), heightDimension: .absolute(side))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: itemSize, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = Theme.Space.sm
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader(estimatedHeight: 28)]
        return section
    }
    private func createPopularSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment)
        let isRegular = environment.traitCollection.horizontalSizeClass == .regular
        let baseWidth: CGFloat = isCompactHeight ? 132 : (isRegular ? 176 : 150)
        let width = scaledSize(baseWidth, environment, cap: 1.5)
        var height = (width * 4 / 3).rounded()
        var cardWidth = width
        if isVeryShort && !isTextEnlarged(environment) {
            height = max(Self.veryShortCardHeight, min(height, visibleHeight - Self.veryShortCardChrome)).rounded()
            cardWidth = max(width, height * 1.1).rounded()
        }
        let size = NSCollectionLayoutSize(widthDimension: .absolute(cardWidth), heightDimension: .absolute(height))
        let item = NSCollectionLayoutItem(layoutSize: size)
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuousGroupLeadingBoundary
        section.interGroupSpacing = Theme.Space.md
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: Theme.Space.sm, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader()]
        return section
    }
    private func createMoreEditsSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment)
        let gap = Theme.Space.md
        let columns: Int
        if isTextEnlarged(environment) {
            columns = 1
        } else if environment.traitCollection.horizontalSizeClass == .regular {
            columns = max(2, min(4, Int((metrics.contentWidth + gap) / 232)))
        } else {
            columns = 2
        }
        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0 / CGFloat(columns)), heightDimension: .fractionalHeight(1.0))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        item.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: gap / 2, bottom: 0, trailing: gap / 2)
        let tileHeight = MoreEditCell.height(titleLines: isTextEnlarged(environment) ? 2 : 1)
        let groupSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: .absolute(tileHeight))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: groupSize, repeatingSubitem: item, count: columns)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = gap
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset - gap / 2, bottom: 0, trailing: metrics.sideInset - gap / 2)
        let header = sectionHeader()
        header.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: gap / 2, bottom: 0, trailing: gap / 2)
        section.boundarySupplementaryItems = [header]
        return section
    }
    private func createQuickActionsSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment)
        let actions = isEditMode ? editModeQuickActions : quickActions
        let widths = actions.map { ChipSizing.width(title: $0.title, symbol: $0.icon) }
        let group = wrappedChipsGroup(widths: widths, available: metrics.contentWidth, breakBefore: nil, environment: environment)
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader()]
        return section
    }
    private func createCreativePromptsSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment)
        let itemSize = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1.0), heightDimension: rowHeight(64, environment))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        item.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0)
        let groupWidth: NSCollectionLayoutDimension = isTextEnlarged(environment) ? .fractionalWidth(0.8) : .absolute(min(metrics.contentWidth * 0.62, 340))
        let groupSize = NSCollectionLayoutSize(widthDimension: groupWidth, heightDimension: rowHeight(136, environment))
        let group = NSCollectionLayoutGroup.vertical(layoutSize: groupSize, repeatingSubitem: item, count: 2) // duo-audit:ignore vertical group: each item spans the group width and the two stack on top of each other
        group.interItemSpacing = .fixed(Theme.Space.sm)
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = Theme.Space.md
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader(estimatedHeight: 140)]
        return section
    }
    private func createStylePresetsSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment)
        let width = scaledSize(176, environment)
        let itemSize = NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: rowHeight(60, environment))
        let item = NSCollectionLayoutItem(layoutSize: itemSize)
        let groupSize = NSCollectionLayoutSize(widthDimension: .absolute(width), heightDimension: rowHeight(128, environment))
        let group = NSCollectionLayoutGroup.vertical(layoutSize: groupSize, repeatingSubitem: item, count: 2) // duo-audit:ignore vertical group: each item spans the group width and the two stack on top of each other
        group.interItemSpacing = .fixed(Theme.Space.sm)
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = Theme.Space.sm
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader()]
        return section
    }
    private func createPhotoIdeasSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment, maxWidth: Self.maxContentWidth(of: .photoIdeas))
        let widths = photoIdeaItems.map { ChipSizing.width(title: PhotoIdeasCopy.title(of: $0), symbol: PhotoIdeasCopy.symbol(of: $0)) }
        let section = NSCollectionLayoutSection(group: PhotoIdeasRow.group(widths: widths, height: Self.chipRowHeight))
        section.orthogonalScrollingBehavior = .continuous
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader()]
        return section
    }

    /// The chips of the ideas row for the state it is in, or none while it is hidden.
    private var photoIdeaItems: [PhotoIdeaItem] {
        PhotoIdeasRow.items(for: photoIdeas, hasPhoto: selectedPhoto != nil)
    }

    /// Shows the ideas row in `state` under the picked photo.
    func setPhotoIdeas(_ state: PhotoIdeasState) {
        guard state != photoIdeas else { return }
        photoIdeas = state
        applySnapshot()
    }

    private func createPromptModifiersSection(environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        let metrics = Metrics(environment)
        let categoryWidths = modifierCategories.map { ChipSizing.width(title: $0, symbol: nil) }
        let modifierWidths = modifiers[selectedModifierCategory].map { ChipSizing.width(title: $0, symbol: nil) }
        let group = wrappedChipsGroup(widths: categoryWidths + modifierWidths, available: metrics.contentWidth, breakBefore: categoryWidths.count, environment: environment)
        let section = NSCollectionLayoutSection(group: group)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: metrics.sideInset, bottom: 0, trailing: metrics.sideInset)
        section.boundarySupplementaryItems = [sectionHeader()]
        return section
    }
    /// Chips laid out in reading order (the layout mirrors them for right-to-left) and wrapped onto new rows by their measured widths. Each cell is a
    /// 44-point-tall touch target around a smaller pill; `breakBefore` starts a fresh row at that index.
    private func wrappedChipsGroup(widths: [CGFloat], available: CGFloat, breakBefore: Int?, environment: NSCollectionLayoutEnvironment) -> NSCollectionLayoutGroup {
        let rowHeight = Self.chipRowHeight
        let columnSpacing = Theme.Space.sm
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        for (index, rawWidth) in widths.enumerated() {
            let width = min(rawWidth, available)
            if x > 0 && (x + width > available || index == breakBefore) {
                x = 0
                y += rowHeight
            }
            frames.append(CGRect(x: x, y: y, width: width, height: rowHeight))
            x += width + columnSpacing
        }
        let height = frames.isEmpty ? 1 : y + rowHeight
        let size = NSCollectionLayoutSize(widthDimension: .absolute(available), heightDimension: .absolute(height))
        return NSCollectionLayoutGroup.custom(layoutSize: size) { _ in
            frames.map { NSCollectionLayoutGroupCustomItem(frame: $0) }
        }
    }
    private func setupDataSource() {
        dataSource = UICollectionViewDiffableDataSource<SuggestionsSection, SuggestionItem>(collectionView: collectionView) { [weak self] collectionView, indexPath, item in
            guard let self = self else { return nil }
            switch self.section(at: indexPath.section) {
            case .editImage:
                if item.marker == Self.sampleTileItem {
                    return collectionView.dequeueReusableCell(withReuseIdentifier: SampleTileCell.reuseIdentifier, for: indexPath)
                }
                if item.marker == Self.selectedPhotoItem {
                    let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SelectedPhotoCell.reuseIdentifier, for: indexPath) as! SelectedPhotoCell
                    cell.configure(with: self.selectedPhoto, canRemove: self.onPhotoRemoved != nil, compact: self.isCompactHeight)
                    cell.onChange = { [weak self] in self?.onEditImageTapped?() }
                    cell.onRemove = { [weak self] in self?.onPhotoRemoved?() }
                    return cell
                }
                let dropZone = collectionView.dequeueReusableCell(withReuseIdentifier: PhotoDropZoneCell.reuseIdentifier, for: indexPath) as! PhotoDropZoneCell
                dropZone.configure(
                    compact: self.isCompactHeight,
                    stacksVertically: self.sharesRowWithSample && !self.isVeryShort,
                    wide: self.usesWideDropZone
                )
                return dropZone
            case .feature:
                return collectionView.dequeueReusableCell(withReuseIdentifier: PosterBannerCell.reuseIdentifier, for: indexPath)
            case .recents:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ImageCell.reuseIdentifier, for: indexPath) as! ImageCell
                cell.configure(with: item.image)
                return cell
            case .presets:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PresetCell.reuseIdentifier, for: indexPath) as! PresetCell
                if let preset = item.preset {
                    cell.configure(with: preset)
                }
                return cell
            case .moreEdits:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: MoreEditCell.reuseIdentifier, for: indexPath) as! MoreEditCell
                if let preset = item.preset {
                    cell.configure(with: preset)
                }
                return cell
            case .quickActions:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: QuickActionCell.reuseIdentifier, for: indexPath) as! QuickActionCell
                let actions = self.isEditMode ? self.editModeQuickActions : self.quickActions
                let action = actions[indexPath.item]
                let isSelected = self.selectedSuggestionsManager?.isSelected(action.title, type: .quickAction) ?? false
                let category = self.isEditMode ? String(localized: "Edit") : String(localized: "Template")
                cell.configure(with: action, isSelected: isSelected, category: category)
                return cell
            case .creativePrompts:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: PromptCardCell.reuseIdentifier, for: indexPath) as! PromptCardCell
                let prompts = self.creativePrompts[self.selectedCreativeCategory].prompts
                if indexPath.item < prompts.count {
                    let prompt = prompts[indexPath.item]
                    let isSelected = self.selectedSuggestionsManager?.isSelected(prompt, type: .creativePrompt) ?? false
                    cell.configure(with: prompt, color: self.creativePrompts[self.selectedCreativeCategory].color, isSelected: isSelected, category: self.creativePrompts[self.selectedCreativeCategory].category)
                }
                return cell
            case .stylePresets:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: StylePresetCell.reuseIdentifier, for: indexPath) as! StylePresetCell
                let style = self.stylePresets[indexPath.item]
                let isSelected = self.selectedSuggestionsManager?.isSelected(style.name, type: .stylePreset) ?? false
                cell.configure(with: style, isSelected: isSelected)
                return cell
            case .photoIdeas:
                let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ModifierChipCell.reuseIdentifier, for: indexPath) as! ModifierChipCell
                if let idea = item.photoIdea {
                    cell.configure(with: PhotoIdeasCopy.title(of: idea), symbol: PhotoIdeasCopy.symbol(of: idea), category: PhotoIdeasCopy.header)
                    cell.accessibilityIdentifier = "photoIdea"
                }
                return cell
            case .promptModifiers:
                if indexPath.item < self.modifierCategories.count {
                    let cell = collectionView.dequeueReusableCell(withReuseIdentifier: CategoryChipCell.reuseIdentifier, for: indexPath) as! CategoryChipCell
                    cell.configure(with: self.modifierCategories[indexPath.item])
                    cell.isSelected = indexPath.item == self.selectedModifierCategory
                    return cell
                } else {
                    let modifierIndex = indexPath.item - self.modifierCategories.count
                    let modifiers = self.modifiers[self.selectedModifierCategory]
                    if modifierIndex < modifiers.count {
                        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: ModifierChipCell.reuseIdentifier, for: indexPath) as! ModifierChipCell
                        let modifier = modifiers[modifierIndex]
                        let isSelected = self.selectedSuggestionsManager?.isSelected(modifier, type: .promptModifier) ?? false
                        cell.configure(with: modifier, isSelected: isSelected, category: self.modifierCategories[self.selectedModifierCategory])
                        return cell
                    }
                }
            case .none:
                return nil
            }
            return nil
        }
        dataSource.supplementaryViewProvider = { [weak self] (collectionView: UICollectionView, kind: String, indexPath: IndexPath) -> UICollectionReusableView? in
            guard let self = self, let section = self.section(at: indexPath.section) else { return UICollectionReusableView() }
            let inset = Metrics(width: collectionView.bounds.width, traits: collectionView.traitCollection, maxWidth: Self.maxContentWidth(of: section)).sideInset
            switch section {
            case .creativePrompts:
                let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: CreativePromptsHeaderView.reuseIdentifier, for: indexPath) as! CreativePromptsHeaderView
                header.horizontalInset = inset
                header.configure(
                    categories: self.creativePrompts,
                    selectedIndex: self.selectedCreativeCategory,
                    onCategorySelected: { [weak self] index in
                        self?.haptics.selectionChanged()
                        self?.selectedCreativeCategory = index
                        self?.applySnapshot()
                    }
                )
                return header
            default:
                let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: SuggestionsSectionHeaderView.reuseIdentifier, for: indexPath) as! SuggestionsSectionHeaderView
                                switch section {
                case .editImage:
                    if self.selectedPhoto != nil {
                        header.configure(title: String(localized: "Your photo"), subtitle: nil, prominence: self.isCompactHeight ? .section : .hero)
                    } else {
                        let subtitle = self.suggestsFromPickedPhoto ? PhotoIdeasCopy.pickerLine : String(localized: "Pick one, then tap an edit")
                        header.configure(title: String(localized: "Start with a photo"), subtitle: subtitle, prominence: self.isCompactHeight ? .section : .hero)
                    }
                case .photoIdeas:
                    header.configure(title: PhotoIdeasCopy.header, subtitle: PhotoIdeasCopy.subtitle(for: self.photoIdeas), prominence: .label)
                case .recents:
                    header.configure(title: String(localized: "Recent"), subtitle: nil, prominence: .label)
                case .presets:
                    header.configure(title: String(localized: "Popular edits"), subtitle: nil, prominence: self.isVeryShort ? .label : .section)
                case .moreEdits:
                    header.configure(title: String(localized: "More edits"), subtitle: nil)
                case .quickActions:
                    if self.isEditMode {
                        header.configure(title: String(localized: "Mix your own edit"), subtitle: String(localized: "Tap ideas to build a prompt"))
                    } else {
                        header.configure(title: String(localized: "Create from text"), subtitle: String(localized: "Start from a template"))
                    }
                case .stylePresets:
                    header.configure(title: String(localized: "Style Presets"), subtitle: String(localized: "Apply to any prompt with ' + style'"))
                case .promptModifiers:
                    header.configure(title: String(localized: "Prompt Modifiers"), subtitle: String(localized: "Add these to enhance your prompts"))
                default:
                    break
                }
                return header
            }
        }
        applySnapshot()
    }
    /// The sample photo is for people who have not made an image yet, and only while no photo of
    /// their own is already picked.
    private var showsSampleTile: Bool {
        selectedPhoto == nil && ReviewPrompt.successfulGenerationCount == 0
    }
    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<SuggestionsSection, SuggestionItem>()
        let popularFirst = isVeryShort && selectedPhoto != nil
        if popularFirst {
            snapshot.appendSections([.presets])
            snapshot.appendItems(popularPresets.map(SuggestionItem.init), toSection: .presets)
        }
        snapshot.appendSections([.editImage])
        var editItems: [SuggestionItem] = []
        if selectedPhoto != nil {
            editItems.append(SuggestionItem(Self.selectedPhotoItem))
        } else {
            editItems.append(SuggestionItem(Self.addImageItem))
            if showsSampleTile {
                editItems.append(SuggestionItem(Self.sampleTileItem))
            }
        }
        editSectionItems = editItems
        snapshot.appendItems(editItems, toSection: .editImage)
        let ideaItems = photoIdeaItems
        if !ideaItems.isEmpty {
            snapshot.appendSections([.photoIdeas])
            snapshot.appendItems(ideaItems.map(SuggestionItem.init), toSection: .photoIdeas)
            snapshot.reloadSections([.photoIdeas])
        }
        if !isVeryShort && ModelFeatures.isAvailable {
            snapshot.appendSections([.feature])
            snapshot.appendItems([SuggestionItem(Self.posterItem)], toSection: .feature)
        }
        if !recentImages.isEmpty && !isCompactHeight {
            snapshot.appendSections([.recents])
            snapshot.appendItems(recentImages.prefix(10).map(SuggestionItem.init), toSection: .recents)
        }
        if !popularFirst {
            snapshot.appendSections([.presets])
            snapshot.appendItems(popularPresets.map(SuggestionItem.init), toSection: .presets)
        }
        snapshot.appendSections([.moreEdits])
        snapshot.appendItems(moreEditPresets.map(SuggestionItem.init), toSection: .moreEdits)
        snapshot.appendSections([.quickActions])
        let actions = isEditMode ? editModeQuickActions : quickActions
        snapshot.appendItems(actions.map(SuggestionItem.init), toSection: .quickActions)
        snapshot.appendSections([.creativePrompts])
        let creativeItems = creativePrompts[selectedCreativeCategory].prompts.map(SuggestionItem.init)
        snapshot.appendItems(creativeItems, toSection: .creativePrompts)
        snapshot.appendSections([.stylePresets])
        snapshot.appendItems(stylePresets.map(SuggestionItem.init), toSection: .stylePresets)
        snapshot.appendSections([.promptModifiers])
        var modifierItems: [SuggestionItem] = modifierCategories.map(SuggestionItem.init)
        modifierItems.append(contentsOf: modifiers[selectedModifierCategory].map(SuggestionItem.init))
        snapshot.appendItems(modifierItems, toSection: .promptModifiers)
        dataSource.apply(snapshot, animatingDifferences: true)
    }
    private func checkPhotoPermissions() {
        #if DEBUG
        if DemoMode.isActive {
            recentImages = DemoContent.recentPhotos()
            applySnapshot()
            return
        }
        #endif
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited {
            loadRecentImages()
        }
    }
    
    func refreshRecentImages() {
        checkPhotoPermissions()
        applySnapshot()
    }
    private func loadRecentImages() {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.fetchLimit = 20
        let fetchResult = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        let manager = PHImageManager.default()
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        var images: [UIImage] = []
        let scale = traitCollection.displayScale
        let targetSize = CGSize(width: 240 * scale, height: 240 * scale)
        fetchResult.enumerateObjects { [weak self] asset, _, _ in
            manager.requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { [weak self] image, _ in
                guard let self, let image else { return }
                images.append(image)
                if images.count == fetchResult.count || images.count == 10 {
                    self.recentImages = images
                    self.applySnapshot()
                }
            }
        }
    }
}


extension FullScreenSuggestionsView: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        haptics.impact(.click)
        switch section(at: indexPath.section) {
        case .editImage:
            let item = dataSource.itemIdentifier(for: indexPath)
            if item?.marker == Self.addImageItem {
                onEditImageTapped?()
            } else if item?.marker == Self.sampleTileItem {
                onSampleTapped?()
            }
        case .feature:
            onPosterTapped?()
        case .recents:
            if let image = dataSource.itemIdentifier(for: indexPath)?.image {
                onImageTapped?(image)
            }
        case .presets, .moreEdits:
            if let preset = dataSource.itemIdentifier(for: indexPath)?.preset {
                onPresetSelected?(preset)
            }
        case .quickActions:
            let actions = isEditMode ? editModeQuickActions : quickActions
            if indexPath.item < actions.count {
                let action = actions[indexPath.item]
                let suggestion = SelectedSuggestion(
                    type: .quickAction,
                    title: action.title,
                    prompt: action.prompt,
                    color: action.color,
                    icon: action.icon
                )
                selectedSuggestionsManager?.toggleSelection(suggestion)
                applySnapshot()
                onSelectionChanged?()
            }
        case .creativePrompts:
            let prompts = creativePrompts[selectedCreativeCategory].prompts
            if indexPath.item < prompts.count {
                let creative = creativePrompts[selectedCreativeCategory]
                let suggestion = SelectedSuggestion(
                    type: .creativePrompt,
                    title: prompts[indexPath.item],
                    prompt: prompts[indexPath.item],
                    color: creative.color,
                    icon: creative.symbol
                )
                selectedSuggestionsManager?.toggleSelection(suggestion)
                applySnapshot()
                onSelectionChanged?()
            }
        case .stylePresets:
            if indexPath.item < stylePresets.count {
                let style = stylePresets[indexPath.item]
                let suggestion = SelectedSuggestion(
                    type: .stylePreset,
                    title: style.name,
                    prompt: style.prompt,
                    color: style.gradientColors.first ?? .systemBlue,
                    icon: style.icon
                )
                selectedSuggestionsManager?.toggleSelection(suggestion)
                applySnapshot()
                onSelectionChanged?()
            }
        case .photoIdeas:
            switch dataSource.itemIdentifier(for: indexPath)?.photoIdea {
            case .idea(let idea): onIdeaSelected?(idea)
            case .offer, .tasteOffer: onPhotoIdeasAgreed?()
            case .tryAgain: onPhotoIdeasAsked?()
            case .plus, .more: onPlusWanted?()
            case .loading, nil: break
            }
        case .promptModifiers:
            if indexPath.item < modifierCategories.count {
                selectedModifierCategory = indexPath.item
                applySnapshot()
            } else {
                let modifierIndex = indexPath.item - modifierCategories.count
                let modifiers = self.modifiers[selectedModifierCategory]
                if modifierIndex < modifiers.count {
                    let modifier = modifiers[modifierIndex]
                    let suggestion = SelectedSuggestion(
                        type: .promptModifier,
                        title: modifier,
                        prompt: modifier,
                        color: .systemGray,
                        icon: nil
                    )
                    selectedSuggestionsManager?.toggleSelection(suggestion)
                    applySnapshot()
                    onSelectionChanged?()
                }
            }
        case .none:
            break
        }
    }
    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        if dataSource.itemIdentifier(for: indexPath)?.marker == Self.selectedPhotoItem {
            return false
        }
        return true
    }
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        if dataSource.itemIdentifier(for: indexPath)?.marker == Self.selectedPhotoItem {
            return false
        }
        return true
    }
    func collectionView(_ collectionView: UICollectionView, didHighlightItemAt indexPath: IndexPath) {
        animateCell(at: indexPath, highlighted: true)
    }
    func collectionView(_ collectionView: UICollectionView, didUnhighlightItemAt indexPath: IndexPath) {
        animateCell(at: indexPath, highlighted: false)
    }
    private func animateCell(at indexPath: IndexPath, highlighted: Bool) {
        guard let cell = collectionView.cellForItem(at: indexPath) else { return }
        Motion.animate(0.1, options: [.beginFromCurrentState, .allowUserInteraction]) {
            if Motion.isReduced {
                cell.alpha = highlighted ? 0.7 : 1
            } else {
                cell.transform = highlighted ? CGAffineTransform(scaleX: 0.97, y: 0.97) : .identity
            }
        }
    }
    func refreshView() {
        applySnapshot()
    }
    func setEditMode(_ editMode: Bool, photo: UIImage? = nil) {
        isEditMode = editMode
        selectedPhoto = editMode ? photo : nil
        onPhotoChanged?(selectedPhoto)
        applySnapshot()
        var snapshot = dataSource.snapshot()
        snapshot.reloadSections([.editImage, .quickActions])
        dataSource.apply(snapshot, animatingDifferences: false)
        if editMode {
            collectionView.setContentOffset(CGPoint(x: 0, y: -collectionView.adjustedContentInset.top), animated: true)
        }
    }
    
    var contentInset: UIEdgeInsets {
        get { collectionView.contentInset }
        set { 
            collectionView.contentInset = newValue
            collectionView.scrollIndicatorInsets = UIEdgeInsets.zero
            setNeedsLayout()
        }
    }
    
    var scrollIndicatorInsets: UIEdgeInsets {
        get { collectionView.scrollIndicatorInsets }
        set { collectionView.scrollIndicatorInsets = newValue }
    }
}




nonisolated enum SuggestionsSection: Int, CaseIterable {
    case editImage
    case recents
    case presets
    case moreEdits
    case quickActions
    case creativePrompts
    case stylePresets
    case promptModifiers
    case photoIdeas
    case feature
}
