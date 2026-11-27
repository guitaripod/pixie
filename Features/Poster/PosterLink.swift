import Foundation

/// `pixie://poster` opens Heist Poster; the in-app event and custom product pages link there. A link can arrive
/// before the main screen exists, so it is held until that screen takes it.
enum PosterLink {
    static let didArrive = Notification.Name("PosterLinkDidArrive")
    private static var pending = false

    static func handle(_ url: URL) -> Bool {
        guard url.scheme == "pixie", url.host == "poster" else { return false }
        pending = true
        NotificationCenter.default.post(name: didArrive, object: nil)
        return true
    }

    static func take() -> Bool {
        defer { pending = false }
        return pending
    }
}
