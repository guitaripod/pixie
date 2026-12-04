import ImageIO
import MidgarCore
import MidgarStage
import PixiepocketCore
import UIKit

/// How the store's hero looks on the stage every Midgar app shares (`MidgarHeroView`): the person's own pictures on
/// a ring that never stops turning, in an aurora of Pixie's violet and pink with stars drifting through it. Someone
/// who has made nothing yet sees what Pixie makes.
nonisolated enum CreditStoreStage {
    static let look = MidgarHeroLook(
        atmosphere: .aurora,
        palette: [0x6C47FF, 0xB04BFF, 0xFF6FA3, 0x7F62FF].map { MidgarHeroColor(hex: $0) },
        paletteOnLight: [0x6C47FF, 0xB04BFF, 0xFF6FA3, 0x5B38F0].map { MidgarHeroColor(hex: $0) },
        motes: .stars,
        moteCount: 46,
        arrangement: .orbit,
        cardHeight: 0.86
    )

    /// The stage's height in the store: tall enough for the pictures to read.
    static let height: CGFloat = 160

    /// How far the stage reaches up past the header, between the bar's two buttons, which sit clear of the pictures
    /// at each side. The header gives up that much height, so Plus stays on a 375 by 812 phone's screen.
    static let lift: CGFloat = 48

    private static let longestSide = 640
    private static let corner = 0.06
    private static let bundled = [
        "preset_pet", "tier_max_cyber", "poster_example", "preset_figurine", "tier_max_arch", "preset_headshot", "preset_restore",
    ]

    /// Compiles the hero's pipelines shortly after launch, so the store opens without waiting for Metal.
    static func prepare() {
        MidgarHeroRenderer.prepare()
    }

    /// The store's hero, where the system has the stage: iOS 16 keeps the store's badge.
    @MainActor
    static func hero() -> (any CreditStoreHeroArt)? {
        guard #available(iOS 17.0, *) else { return nil }
        return CreditStoreHero()
    }

    /// The pictures to hang, read and decoded off the main thread: the person's own, and Pixie's when they have none.
    @MainActor
    static func cards() async -> [MidgarHeroCard] {
        #if DEBUG
        if DemoMode.isActive {
            let assets = ProcessInfo.processInfo.environment["PX_STORE_ART"] == "bundled" ? bundled : demoAssets
            return await Task.detached(priority: .userInitiated) { named(assets) }.value
        }
        #endif
        return await Task.detached(priority: .userInitiated) {
            let own = ownCards()
            return own.isEmpty ? named(bundled) : own
        }.value
    }

    /// What the person made last, then the scenes of their posters, newest first.
    private static func ownCards() -> [MidgarHeroCard] {
        let made = CreationShelf.shared.newest().map { MidgarHeroCard(id: "made." + $0.id, image: $0.image, corner: corner) }
        guard made.count < CreationShelf.most else { return made }
        return Array((made + posterCards()).prefix(CreationShelf.most))
    }

    private static func posterCards() -> [MidgarHeroCard] {
        PosterLibrary.shared.recent().flatMap { project in
            project.panels.sorted { $0.slot < $1.slot }.compactMap { panel -> MidgarHeroCard? in
                guard let image = downsampled(PosterLibrary.shared.file(of: panel, in: project)) else { return nil }
                return MidgarHeroCard(id: "poster.\(project.id.uuidString).\(panel.file)", image: image, corner: corner)
            }
        }
    }

    private static func named(_ assets: [String]) -> [MidgarHeroCard] {
        assets.compactMap { name in
            UIImage(named: name)?.cgImage.map { MidgarHeroCard(id: "pixie." + name, image: $0, corner: corner) }
        }
    }

    /// Decodes a picture straight down to the size the stage draws it at, never whole.
    private static func downsampled(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    #if DEBUG
    /// Opens the demo's store, `PX_STORE_DELAY` seconds after launch when a capture wants the launch out of its way.
    @MainActor
    static func presentForCapture(from presenter: UIViewController) {
        let delay = ProcessInfo.processInfo.environment["PX_STORE_DELAY"].flatMap(Double.init) ?? 0
        guard delay > 0 else { return CreditStoreViewController.present(from: presenter) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { CreditStoreViewController.present(from: presenter) }
    }

    /// The demo person's gallery, newest first, for a capture.
    @MainActor private static var demoAssets: [String] {
        DemoContent.galleryItems.prefix(CreationShelf.most).map { "DemoArt/" + $0.asset }
    }
    #endif
}

/// What the store asks of the art in its header when that art is the stage.
protocol CreditStoreHeroArt: UIView {
    /// Sends a swell of light out from the pictures, as when the person chooses another pack.
    func pulse()

    /// Lights the stage up for a purchase, scrolling it back into view first, and returns how long that is worth
    /// watching before the store closes: nothing under Reduce Motion, where the stage does not move.
    func celebrate() -> TimeInterval
}

/// The store's hero: the stage in the header, which loads its own pictures, stops drawing once it has scrolled
/// away, and comes back into view to celebrate a purchase.
@available(iOS 17.0, *)
final class CreditStoreHero: UIView, CreditStoreHeroArt {
    private let stage = MidgarHeroView(label: "Store hero", look: CreditStoreStage.look)
    private var loading: Task<Void, Never>?
    private var scrolling: NSKeyValueObservation?
    private var fillsColumn: NSLayoutConstraint?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stage.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stage)
        NSLayoutConstraint.activate([
            stage.topAnchor.constraint(equalTo: topAnchor, constant: -CreditStoreStage.lift),
            stage.leadingAnchor.constraint(equalTo: leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: trailingAnchor),
            stage.bottomAnchor.constraint(equalTo: bottomAnchor),
            stage.heightAnchor.constraint(equalToConstant: CreditStoreStage.height),
        ])
        hideFromAccessibility()
        loading = Task { [weak self] in
            let cards = await CreditStoreStage.cards()
            self?.stage.show(cards)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    deinit {
        loading?.cancel()
    }

    func pulse() {
        stage.pulse()
    }

    func celebrate() -> TimeInterval {
        guard let watched = MidgarHeroView.celebrationWorthWatching else { return 0 }
        if let scroll = enclosingScrollView {
            scroll.scrollRectToVisible(convert(bounds, to: scroll), animated: true)
        }
        stage.celebrate()
        return TimeInterval(watched.components.seconds) + TimeInterval(watched.components.attoseconds) / 1e18
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        fillsColumn?.isActive = false
        fillsColumn = superview.map { widthAnchor.constraint(equalTo: $0.widthAnchor) }
        fillsColumn?.isActive = true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        scrolling = nil
        guard window != nil, let scroll = enclosingScrollView else { return }
        scrolling = scroll.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.noteWhetherSeen() }
        }
        #if DEBUG
        applyCaptureAppearance()
        #endif
    }

    /// The light fades out over the column's own margin at each side, so it ends at the sheet's edge and the scroll
    /// view never cuts it.
    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Theme.screenMargin(for: traitCollection)
        stage.bleed = UIEdgeInsets(top: 16, left: side, bottom: 36, right: side)
        noteWhetherSeen()
    }

    override var isHidden: Bool {
        didSet { noteWhetherSeen() }
    }

    private var enclosingScrollView: UIScrollView? {
        var view = superview
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }

    /// Tells the stage whether any of it shows: a short sheet hides the header's art, and the list scrolls it away.
    private func noteWhetherSeen() {
        guard let scroll = enclosingScrollView else { return }
        let seen = scroll.bounds.inset(by: scroll.adjustedContentInset)
        stage.isOutOfSight = isHidden || !convert(bounds, to: scroll).intersects(seen)
    }

    #if DEBUG
    /// `PX_APPEARANCE=light` or `dark` shows a capture of the store in that appearance, whatever the device is set to.
    private func applyCaptureAppearance() {
        switch ProcessInfo.processInfo.environment["PX_APPEARANCE"] {
        case "light": window?.overrideUserInterfaceStyle = .light
        case "dark": window?.overrideUserInterfaceStyle = .dark
        default: break
        }
    }
    #endif
}
