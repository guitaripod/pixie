import CryptoKit
import ImageIO
import MidgarCore
import UIKit

/// The person's newest pictures, kept small on this device so the store can hang them on its hero without asking the
/// network. Every picture the app makes, and every one the person's gallery shows, is offered to the shelf, and it
/// keeps the newest few. The copies live in Caches: Clear Cache and deleting the account remove them, and so may the
/// system. A demo capture keeps nothing.
nonisolated final class CreationShelf: Sendable {
    static let shared = CreationShelf()
    static let most = 9

    private static let longestSide: CGFloat = 640
    private let folder: URL
    private let work = DispatchQueue(label: "com.guitaripod.pixie.creationshelf", qos: .utility)

    init(folder: URL? = nil) {
        self.folder = folder
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Creations", isDirectory: true)
    }

    /// Offers the shelf a picture made at `madeAt`, known by the address it came from. A picture the shelf has, or
    /// one older than everything on a full shelf, is left alone.
    func keep(_ image: UIImage, from source: String, madeAt: Date = Date()) {
        #if DEBUG
        guard !DemoMode.isActive else { return }
        #endif
        work.async { [self] in store(image, as: Self.name(for: source), madeAt: madeAt) }
    }

    /// The shelf's pictures, newest first. It reads and decodes files, so call it off the main thread.
    func newest() -> [(id: String, image: CGImage)] {
        work.sync {
            shelved().compactMap { file in
                guard let source = CGImageSourceCreateWithURL(file.url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
                else { return nil }
                return (file.url.deletingPathExtension().lastPathComponent, image)
            }
        }
    }

    /// Empties the shelf, as when the person deletes a picture: none of the copies says which picture it is of, and
    /// the shelf fills again from the gallery and from what is made next.
    func removeAll() {
        work.async { [folder] in try? FileManager.default.removeItem(at: folder) }
    }

    /// Waits for everything offered so far to be on the shelf.
    func settle() {
        work.sync {}
    }

    private func store(_ image: UIImage, as name: String, madeAt: Date) {
        let files = shelved()
        guard !files.contains(where: { $0.url.lastPathComponent == name }) else { return }
        if files.count >= Self.most, let oldest = files.last, madeAt <= oldest.madeAt { return }
        guard let data = Self.small(image)?.jpegData(compressionQuality: 0.86) else { return }
        let file = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.modificationDate: madeAt], ofItemAtPath: file.path)
        } catch {
            MidgarLog.error("A picture could not be put on the shelf: \(error.localizedDescription)", category: .credits)
            return
        }
        for extra in shelved().dropFirst(Self.most) {
            try? FileManager.default.removeItem(at: extra.url)
        }
    }

    /// The files on the shelf, newest first by the day their picture was made.
    private func shelved() -> [(url: URL, madeAt: Date)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files
            .filter { $0.pathExtension == "jpg" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            .sorted { $0.madeAt > $1.madeAt }
    }

    private static func small(_ image: UIImage) -> UIImage? {
        let longest = max(image.size.width, image.size.height) * image.scale
        guard longest > longestSide else { return image }
        let scale = longestSide / longest
        let size = CGSize(width: image.size.width * image.scale * scale, height: image.size.height * image.scale * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// A file name that says nothing about the picture: the start of the hash of where it came from.
    private static func name(for source: String) -> String {
        SHA256.hash(data: Data(source.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".jpg"
    }
}
