import Foundation
import MidgarCore
import PixiepocketCore
import UIKit

/// The posters kept on this device, one folder each under Application Support: `project.json`, a PNG per panel and
/// the cast's photos. The photos travel with each panel's edit like any photo edited in the app, and mako keeps each
/// panel as it keeps any edit, so the gallery has them too; these copies stay on the device.
nonisolated final class PosterLibrary: Sendable {
    static let shared = PosterLibrary()
    static let maxKept = 24
    /// Posted, from any thread, after a poster was saved or deleted.
    static let didChange = Notification.Name("PosterLibraryDidChange")

    private let root: URL

    init(root: URL? = nil) {
        let base = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Posters", isDirectory: true)
        self.root = base
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    private func folder(of id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func save(_ project: PosterProject) {
        let folder = folder(of: project.id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(project)
            try data.write(to: folder.appendingPathComponent("project.json"), options: .atomic)
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        } catch {
            MidgarLog.error("Poster \(project.id) could not be saved: \(error.localizedDescription)", category: .poster)
        }
    }

    /// Writes a panel's image and returns its file name inside the poster's folder.
    func storePanel(_ data: Data, for project: PosterProject, slot: Int) throws -> String {
        let folder = folder(of: project.id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = "panel-\(slot)-\(UUID().uuidString.prefix(8)).png"
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
        return name
    }

    /// Keeps the cast's photos beside the poster, on this device only, so a scene can be reshot or a bigger layout
    /// filled later without picking them again.
    func storeCast(_ photos: [UIImage], for project: PosterProject) {
        let folder = folder(of: project.id)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, photo) in photos.enumerated() {
            guard let data = photo.jpegData(compressionQuality: 0.9) else { continue }
            try? data.write(to: folder.appendingPathComponent("cast-\(index).jpg"), options: .atomic)
        }
    }

    func cast(of project: PosterProject) -> [UIImage] {
        (0..<project.cast.photoCount).compactMap { index in
            UIImage(contentsOfFile: folder(of: project.id).appendingPathComponent("cast-\(index).jpg").path)
        }
    }

    /// Where a panel's image is kept, for a reader that decodes it smaller than it is.
    func file(of panel: PosterPanel, in project: PosterProject) -> URL {
        folder(of: project.id).appendingPathComponent(panel.file)
    }

    func image(of panel: PosterPanel, in project: PosterProject) -> UIImage? {
        UIImage(contentsOfFile: file(of: panel, in: project).path)
    }

    /// Every panel image of the project by slot.
    func images(of project: PosterProject) -> [Int: UIImage] {
        var images: [Int: UIImage] = [:]
        for panel in project.panels {
            images[panel.slot] = image(of: panel, in: project)
        }
        return images
    }

    /// Removes panel files the project no longer names, after a reshoot replaced one.
    func pruneUnusedPanels(of project: PosterProject) {
        let folder = folder(of: project.id)
        let kept = Set(project.panels.map(\.file) + ["project.json"])
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where !kept.contains(file) && file.hasPrefix("panel-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    /// Saved posters with at least one panel, newest first. Older ones beyond `maxKept` are deleted.
    func recent() -> [PosterProject] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let projects = folders.compactMap { folder -> PosterProject? in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("project.json")) else { return nil }
            return try? JSONDecoder().decode(PosterProject.self, from: data)
        }
        let sorted = projects.filter { !$0.panels.isEmpty }.sorted { $0.createdAt > $1.createdAt }
        for project in sorted.dropFirst(Self.maxKept) {
            delete(project)
        }
        for project in projects where project.panels.isEmpty && project.createdAt < Date().addingTimeInterval(-86_400) {
            delete(project)
        }
        return Array(sorted.prefix(Self.maxKept))
    }

    func delete(_ project: PosterProject) {
        try? FileManager.default.removeItem(at: folder(of: project.id))
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The newest poster when it still has scenes to paint, which the home screen offers to finish.
    func unfinished() -> PosterProject? {
        guard let newest = recent().first, !newest.missingSlots.isEmpty else { return nil }
        return newest
    }

    /// Deletes every poster, for account deletion.
    func deleteAll() {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
