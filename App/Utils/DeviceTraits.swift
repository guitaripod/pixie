import UIKit

extension UITraitCollection {
    var isRegularWidth: Bool {
        return horizontalSizeClass == .regular
    }

    var isRegularHeight: Bool {
        return verticalSizeClass == .regular
    }
}

/// Whether the system draws a screen's bars down a side edge rather than across its top and
/// bottom, as it does on the iPhone Duo's outer display and on its inner display held sideways.
/// Read from the traits every time, never from the device: one window gains and loses the bar by
/// folding, turning or sharing the screen, and a split view's own list column keeps horizontal
/// bars while the window around it has a vertical one.
enum VerticalBar {
    static func isPresent(in traits: UITraitCollection?) -> Bool {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *), let traits else { return false }
        return traits.verticalBarEdge == .leading || traits.verticalBarEdge == .trailing
        #else
        return false
        #endif
    }

    /// Calls `changed` on `controller` whenever a trait that can move its bars changes.
    @MainActor
    static func observe<Controller: UIViewController>(_ controller: Controller, _ changed: @escaping @MainActor (Controller) -> Void) {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.1, *) else { return }
        controller.registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
            (observed: Controller, _: UITraitCollection) in
            MainActor.assumeIsolated { changed(observed) }
        }
        #endif
    }

    /// Asks a bar item to stay in the bar ahead of its neighbours, or to be the first to leave for
    /// the overflow, when the bar runs short.
    @MainActor
    static func rank(_ item: UIBarButtonItem, _ rank: Rank) {
        #if canImport(UIKit, _version: 9127.0.85)
        guard #available(iOS 27.0, *) else { return }
        switch rank {
        case .keep: item.visibilityPriority = .high
        case .standard: item.visibilityPriority = .standard
        case .first: item.visibilityPriority = .low
        }
        #endif
    }

    enum Rank { case keep, standard, first }
}

/// How a screen that needs the display should be presented on this window. A sheet keeps its
/// panel placement around a vertical fold, but a window narrower than the display it sits on (the
/// inner display held tall, a Split View half) gets a sheet sized from the display and hanging off
/// the side, and a window with a vertical bar gets one whose bar draws over its content. Both take
/// the whole display instead, where the safe area still applies.
enum ModalPresentation {
    static func style(for presenter: UIViewController) -> UIModalPresentationStyle {
        guard let window = window(of: presenter) else { return .pageSheet }
        if let root = window.rootViewController?.view, let fold = FoldGeometry.activeFold(in: root),
           fold.orientation == .vertical, window.bounds.width >= window.bounds.height {
            return .pageSheet
        }
        if isOnWiderDisplay(window) || VerticalBar.isPresent(in: presenter.traitCollection) {
            return .fullScreen
        }
        return .pageSheet
    }

    /// A screen that has just been put in the split view may not be in a window yet, while its
    /// container already is.
    private static func window(of presenter: UIViewController) -> UIWindow? {
        if let window = presenter.viewIfLoaded?.window { return window }
        if let window = presenter.splitViewController?.view.window { return window }
        if let window = presenter.navigationController?.view.window { return window }
        return presenter.parent?.viewIfLoaded?.window
    }

    /// The inner display's window is wider than the main screen, which keeps reporting the cover
    /// display's size. A sheet on that window is sized from the display and hangs off its side.
    private static func isOnWiderDisplay(_ window: UIWindow) -> Bool {
        window.bounds.width > UIScreen.main.bounds.width + 1 // duo-audit:ignore display identity: the main screen reports the cover display, the window's width is the scene's
    }
}

enum AdaptiveLayout {
    case compact
    case regular
    case spacious

    init(traitCollection: UITraitCollection) {
        if traitCollection.isRegularWidth && traitCollection.isRegularHeight {
            self = .spacious
        } else if traitCollection.isRegularWidth {
            self = .regular
        } else {
            self = .compact
        }
    }

    /// Columns for an image grid in a container of this width. Wide containers always get an
    /// even count so no column sits on the fold when the window is divided in book pose.
    func galleryColumns(containerWidth: CGFloat) -> Int {
        let fitted = Int(containerWidth / Self.targetCellWidth)
        switch self {
        case .compact:
            return max(3, fitted)
        case .regular, .spacious:
            let columns = containerWidth < Self.narrowContainerWidth ? max(2, fitted) : max(4, fitted)
            return columns + columns % 2
        }
    }

    var contentInsets: UIEdgeInsets {
        switch self {
        case .compact:
            return .zero
        case .regular:
            return UIEdgeInsets(top: 0, left: 40, bottom: 0, right: 40)
        case .spacious:
            return UIEdgeInsets(top: 0, left: 60, bottom: 0, right: 60)
        }
    }

    private static let targetCellWidth: CGFloat = 150
    private static let narrowContainerWidth: CGFloat = 400
}
