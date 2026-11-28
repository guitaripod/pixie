import ImageIO
import UIKit
import UniformTypeIdentifiers

/// A photo a person picks, brought in at the size the app works at. The image models take at most
/// `maxLongEdge` pixels, yet a photo from a recent iPhone is 12 to 48 megapixels, which is 48 to 190 MB once
/// decoded and was held at that size for as long as the photo stayed picked. A picked file is read straight down to
/// size without ever being decoded whole, and any other photo that arrives larger is redrawn once.
nonisolated enum PickedPhoto {
    static let maxLongEdge: CGFloat = 2048

    static func load(from provider: NSItemProvider) async throws -> UIImage {
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier), let image = try? await downsampledFile(from: provider) {
            return image
        }
        return fitted(try await wholeImage(from: provider))
    }

    /// The file the picker hands over exists only inside the handler, so it is read down to size there.
    private static func downsampledFile(from provider: NSItemProvider) async throws -> UIImage {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { url, error in
                if let url, let image = downsampled(url) {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadCorruptFile))
                }
            }
        }
    }

    private static func wholeImage(from provider: NSItemProvider) async throws -> UIImage {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadObject(ofClass: UIImage.self) { object, error in
                if let image = object as? UIImage {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadCorruptFile))
                }
            }
        }
    }

    /// The image in a file, upright and no longer than `maxLongEdge` pixels, decoded at that size only.
    static func downsampled(_ url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxLongEdge
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    /// `image` as it is when it fits, otherwise redrawn upright at `maxLongEdge` pixels on its longer side.
    static func fitted(_ image: UIImage) -> UIImage {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PX_NO_FIT"] != nil { return image }
        #endif
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longEdge = max(pixels.width, pixels.height)
        guard longEdge > maxLongEdge else { return image }
        let factor = maxLongEdge / longEdge
        let target = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !hasAlpha(image)
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private static func hasAlpha(_ image: UIImage) -> Bool {
        switch image.cgImage?.alphaInfo {
        case .first, .last, .premultipliedFirst, .premultipliedLast: return true
        default: return false
        }
    }
}
