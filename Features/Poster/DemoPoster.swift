#if DEBUG
import MidgarCore
import PixiepocketCore
import UIKit

/// Heist Poster in store captures (`PX_DEMO=poster`, `posterboard`, `posterpaint`): the two demo people as partners
/// in crime with panels painted ahead of time, so nothing reaches a server. `postertaste` is the board of someone on
/// the Pixie Week alone, the opening scene painted and the rest sealed, and `posterunlock` the store it opens. `PX_POSTER_EXPORT=<path>` also writes
/// the finished poster in every lettering as PNGs (and the reel with `PX_POSTER_REEL=1`), which is how the bundled
/// example art and the localized store panels are made. `PX_POSTER_PUSH_DELAY=<seconds>` opens the studio, or pushes
/// the board, that long after launch with its animation, so a device frame watch sees it apart from the launch.
enum DemoPoster {
    static let sceneIDs = ["getaway", "neon", "swamp", "vault"]
    static let names = "ANA & LEO"

    static func project() -> PosterProject {
        let layout = PosterLayout.classic
        return PosterProject(layout: layout, cast: .duo, sceneIDs: sceneIDs, title: String(localized: "Partners in Crime"), names: names, titleStyle: PosterTitleStyle.sunset.rawValue,
                             panels: sceneIDs.indices.map { PosterPanel(slot: $0, sceneID: sceneIDs[$0], file: "demo-\($0)", shape: layout.shapes[$0]) })
    }

    static func images() -> [String: UIImage] {
        Dictionary(uniqueKeysWithValues: sceneIDs.indices.map { ("demo-\($0)", DemoMode.image("poster_\(sceneIDs[$0])")) })
    }

    static func presentStudio(from presenter: UIViewController) {
        let delay = ProcessInfo.processInfo.environment["PX_POSTER_PUSH_DELAY"].flatMap(Double.init)
        Task { @MainActor in
            if let delay {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard let studio = PosterStudioViewController.present(from: presenter, animated: delay != nil) else { return }
            studio.loadViewIfNeeded()
            studio.applyDemo(cast: .duo, photos: [DemoMode.image("demo_selfie"), DemoMode.image("demo_man")], layout: .classic, sceneIDs: sceneIDs,
                             title: String(localized: "Partners in Crime"), names: names)
        }
    }

    static func presentBoard(from presenter: UIViewController, painting: Bool, taste: Bool = false, store: Bool = false) {
        guard let studio = PosterStudioViewController.present(from: presenter, animated: false) else { return }
        var project = project()
        if painting {
            project.panels = Array(project.panels.prefix(2))
        }
        if taste {
            project.panels = Array(project.panels.prefix(1))
        }
        let delay = ProcessInfo.processInfo.environment["PX_POSTER_PUSH_DELAY"].flatMap(Double.init)
        Task { @MainActor in
            if let delay {
                try? await Task.sleep(for: .seconds(delay))
            }
            let board = PosterBoardViewController.demo(project: project, images: images(), activeSlot: painting ? 2 : nil, sealed: taste ? Set(project.missingSlots) : [])
            studio.navigationController?.pushViewController(board, animated: delay != nil)
            if store {
                try? await Task.sleep(for: .seconds(1))
                board.unlockForTesting()
                return
            }
            exportIfAsked(project: project)
        }
    }

    /// `PX_POSTER_LIVE=solo|duo[,layout]` paints a real poster of the demo people against the server the simulator
    /// is signed in to, skipping the photo picker, so the whole path can be run without hands. With
    /// `PX_POSTER_UNLOCK=1` a board left with sealed scenes opens the store by itself, so edits granted to the account
    /// meanwhile show the sealed scenes being painted once the app comes back to the front.
    static func runLiveIfAsked(in window: UIWindow?) {
        guard let raw = ProcessInfo.processInfo.environment["PX_POSTER_LIVE"] else { return }
        let parts = raw.split(separator: ",").map(String.init)
        let cast = PosterCast(rawValue: parts.first ?? "") ?? .solo
        let layout = parts.count > 1 ? PosterLayout(rawValue: parts[1]) ?? .hero : .hero
        CloudAIConsent.grant()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            var top = window?.rootViewController
            while let presented = top?.presentedViewController {
                top = presented
            }
            guard let top, let studio = PosterStudioViewController.present(from: top, animated: false) else { return }
            studio.loadViewIfNeeded()
            let photos = cast == .duo ? [DemoMode.image("demo_selfie"), DemoMode.image("demo_man")] : [DemoMode.image("demo_man")]
            studio.applyDemo(cast: cast, photos: photos, layout: layout, sceneIDs: PosterScene.filled(PosterScene.shuffled(count: 2), count: layout.panelCount),
                             title: PosterTitleIdeas.random(), names: cast == .duo ? names : "LEO")
            try? await Task.sleep(for: .seconds(1))
            studio.makeForTesting()
        }
    }

    /// An absolute path is used as it is (a simulator writes to the Mac); a relative one lands in the app's caches,
    /// which a device run copies back with `devicectl device copy from`.
    private static func exportFolder(_ raw: String) -> String {
        guard !raw.hasPrefix("/") else { return raw }
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(raw, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.path
    }

    private static func exportIfAsked(project: PosterProject) {
        guard let raw = ProcessInfo.processInfo.environment["PX_POSTER_EXPORT"], !raw.isEmpty else { return }
        let path = exportFolder(raw)
        let images = images()
        var panels: [Int: UIImage] = [:]
        for panel in project.panels {
            panels[panel.slot] = images[panel.file]
        }
        Task.detached {
            var faces: [Int: [CGRect]] = [:]
            for (slot, image) in panels {
                faces[slot] = await PosterFaces.faces(in: image)
            }
            let renderStart = Date()
            for style in PosterTitleStyle.allCases {
                let artwork = PosterArtwork(layout: project.layout, panels: panels, faces: faces, sceneIDs: project.sceneIDs, title: project.title,
                                            names: project.names, style: style, activeSlot: nil)
                let image = PosterRenderer.render(artwork, width: PosterRenderer.exportWidth)
                try? image.pngData()?.write(to: URL(fileURLWithPath: path).appendingPathComponent("poster-\(style.rawValue).png"))
            }
            MidgarLog.info("Demo poster: \(PosterTitleStyle.allCases.count) letterings rendered at \(Int(PosterRenderer.exportWidth)) px in \(Int(Date().timeIntervalSince(renderStart) * 1000)) ms", category: .poster)
            if ProcessInfo.processInfo.environment["PX_POSTER_REEL"] == "1" {
                let reelStart = Date()
                defer { MidgarLog.info("Demo poster: reel written in \(Int(Date().timeIntervalSince(reelStart) * 1000)) ms", category: .poster) }
                let poster = PosterRenderer.render(PosterArtwork(layout: project.layout, panels: panels, faces: faces, sceneIDs: project.sceneIDs, title: project.title,
                                                                 names: project.names, style: .sunset, activeSlot: nil), width: PosterReel.size.width)
                let ordered = (0..<project.layout.panelCount).compactMap { panels[$0] }
                if let url = try? await PosterReel.export(poster: poster, panels: ordered, faces: ordered.indices.map { faces[$0] ?? [] }, progress: { _ in }) {
                    try? FileManager.default.removeItem(at: URL(fileURLWithPath: path).appendingPathComponent("reel.mp4"))
                    try? FileManager.default.copyItem(at: url, to: URL(fileURLWithPath: path).appendingPathComponent("reel.mp4"))
                }
            }
            try? Data("done".utf8).write(to: URL(fileURLWithPath: path).appendingPathComponent("done"))
        }
    }
}
#endif
