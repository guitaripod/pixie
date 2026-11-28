import CoreImage
import PixiepocketCore
import UIKit

/// Everything a poster is drawn from, gathered on the main actor and handed to `PosterRenderer` off it.
nonisolated struct PosterArtwork: Sendable {
    let layout: PosterLayout
    let panels: [Int: UIImage]
    let faces: [Int: [CGRect]]
    let sceneIDs: [String]
    let title: String
    let names: String
    let style: PosterTitleStyle
    /// The slot being drawn right now, which its placeholder marks.
    let activeSlot: Int?
    /// Slots that wait for Plus or more edits, drawn locked over `teaser`.
    var sealedSlots: Set<Int> = []
    /// A blurred look at the person's own painted scene (`PosterRenderer.teaser(from:)`), which fills sealed slots.
    var teaser: UIImage?
}

/// Draws a poster: black ground, each panel cut to its slot around the faces in it, a placeholder for a slot still
/// waiting, a locked one for a slot that is sealed, and the title lockup in the band underneath.
nonisolated enum PosterRenderer {
    static let exportWidth: CGFloat = 2160

    static func render(_ artwork: PosterArtwork, width: CGFloat) -> UIImage {
        let canvas = artwork.layout.canvasSize
        let scale = width / canvas.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: (canvas.width * scale).rounded(), height: (canvas.height * scale).rounded())
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: scale, y: scale)
            UIColor(hex: 0x07050C).setFill()
            context.fill(CGRect(origin: .zero, size: canvas))
            for (slot, frame) in artwork.layout.slots.enumerated() {
                if let image = artwork.panels[slot] {
                    drawPanel(image, faces: artwork.faces[slot] ?? [], in: frame, context: context)
                } else if artwork.sealedSlots.contains(slot) {
                    let scene = artwork.sceneIDs.indices.contains(slot) ? PosterScene.scene(id: artwork.sceneIDs[slot]) : nil
                    drawSealed(scene: scene, slot: slot, teaser: artwork.teaser, in: frame, context: context)
                } else {
                    let scene = artwork.sceneIDs.indices.contains(slot) ? PosterScene.scene(id: artwork.sceneIDs[slot]) : nil
                    drawPlaceholder(scene: scene, active: artwork.activeSlot == slot, in: frame, context: context)
                }
            }
            PosterTitleLockup.draw(title: artwork.title, names: artwork.names, style: artwork.style, in: artwork.layout.titleFrame, context: context)
        }
    }

    /// Draws one panel alone, filling `size`, for the reel and for saving a single scene.
    static func renderPanel(_ image: UIImage, faces: [CGRect], size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            drawPanel(image, faces: faces, in: CGRect(origin: .zero, size: size), context: renderer.cgContext)
        }
    }

    private static func drawPanel(_ image: UIImage, faces: [CGRect], in frame: CGRect, context: CGContext) {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let crop = PosterCrop.rect(imageSize: pixels, faces: faces, targetAspect: frame.width / frame.height)
        guard crop.width > 0, crop.height > 0 else { return }
        let factor = frame.width / crop.width
        let drawRect = CGRect(x: frame.minX - crop.minX * factor, y: frame.minY - crop.minY * factor,
                              width: pixels.width * factor, height: pixels.height * factor)
        context.saveGState()
        context.clip(to: frame)
        image.draw(in: drawRect)
        context.restoreGState()
    }

    private static func drawPlaceholder(scene: PosterScene?, active: Bool, in frame: CGRect, context: CGContext) {
        context.saveGState()
        context.clip(to: frame)
        let colors = (active ? [UIColor(hex: 0x3A1F5C), UIColor(hex: 0x7A2A6B)] : [UIColor(hex: 0x1A1427), UIColor(hex: 0x261C3A)]).map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
            context.drawLinearGradient(gradient, start: CGPoint(x: frame.minX, y: frame.minY), end: CGPoint(x: frame.maxX, y: frame.maxY), options: [])
        }
        if let scene {
            let side = min(frame.width, frame.height)
            let symbolSize = side * 0.22
            let configuration = UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .semibold)
            if let symbol = UIImage(systemName: scene.symbol, withConfiguration: configuration)?.withTintColor(UIColor(white: 1, alpha: active ? 0.9 : 0.35), renderingMode: .alwaysOriginal) {
                let symbolRect = CGRect(x: frame.midX - symbol.size.width / 2, y: frame.midY - symbol.size.height * 0.85, width: symbol.size.width, height: symbol.size.height)
                symbol.draw(in: symbolRect)
            }
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let font = UIFont.systemFont(ofSize: max(14, side * 0.075), weight: .bold)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 1, alpha: active ? 0.95 : 0.5), .paragraphStyle: paragraph]
            let textRect = CGRect(x: frame.minX + 8, y: frame.midY + side * 0.08, width: frame.width - 16, height: font.lineHeight * 1.2)
            NSAttributedString(string: scene.title, attributes: attributes).draw(in: textRect)
        }
        context.restoreGState()
    }

    /// A soft, unreadable version of a painted panel: its colours without its content, small enough to draw fast.
    static func teaser(from image: UIImage) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let input = CIImage(cgImage: source)
        let shrink = 240 / max(input.extent.width, input.extent.height, 1)
        let small = input.transformed(by: CGAffineTransform(scaleX: shrink, y: shrink))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 9).cropped(to: small.extent)
        guard let output = teaserContext.createCGImage(blurred, from: small.extent) else { return nil }
        return UIImage(cgImage: output)
    }

    private static let teaserContext = CIContext(options: [.cacheIntermediates: false])
    private static let sealTints: [UIColor] = [UIColor(hex: 0xFF4F9A), UIColor(hex: 0x19B8B0), UIColor(hex: 0xFF8A3D), UIColor(hex: 0xF7C948), UIColor(hex: 0x8E5BFF)]

    /// A sealed slot: the teaser filling it in one of the poster's colours (mirrored on every other slot so the
    /// slots differ), darkened, with a lock and the scene's name.
    private static func drawSealed(scene: PosterScene?, slot: Int, teaser: UIImage?, in frame: CGRect, context: CGContext) {
        context.saveGState()
        context.clip(to: frame)
        UIColor(hex: 0x1A1427).setFill()
        context.fill(frame)
        if let teaser, teaser.size.width > 0, teaser.size.height > 0 {
            let factor = max(frame.width / teaser.size.width, frame.height / teaser.size.height) * 1.15
            let size = CGSize(width: teaser.size.width * factor, height: teaser.size.height * factor)
            context.saveGState()
            if slot.isMultiple(of: 2) {
                context.translateBy(x: frame.midX * 2, y: 0)
                context.scaleBy(x: -1, y: 1)
            }
            teaser.draw(in: CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height))
            context.restoreGState()
        }
        sealTints[slot % sealTints.count].withAlphaComponent(0.24).setFill()
        context.fill(frame)
        let shade = [UIColor(white: 0, alpha: 0.05), UIColor(white: 0, alpha: 0.5)].map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade, locations: nil) {
            context.drawLinearGradient(gradient, start: CGPoint(x: frame.midX, y: frame.minY), end: CGPoint(x: frame.midX, y: frame.maxY), options: [])
        }
        let side = min(frame.width, frame.height)
        let disc = side * 0.3
        let discRect = CGRect(x: frame.midX - disc / 2, y: frame.midY - disc * 0.78, width: disc, height: disc)
        UIColor(white: 1, alpha: 0.94).setFill()
        context.fillEllipse(in: discRect)
        let configuration = UIImage.SymbolConfiguration(pointSize: disc * 0.42, weight: .bold)
        if let lock = UIImage(systemName: "lock.fill", withConfiguration: configuration)?.withTintColor(UIColor(hex: 0x24103A), renderingMode: .alwaysOriginal) {
            lock.draw(in: CGRect(x: discRect.midX - lock.size.width / 2, y: discRect.midY - lock.size.height / 2, width: lock.size.width, height: lock.size.height))
        }
        if let scene {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            paragraph.lineBreakMode = .byTruncatingTail
            let font = UIFont.systemFont(ofSize: max(15, side * 0.085), weight: .heavy)
            let shadow = NSShadow()
            shadow.shadowColor = UIColor(white: 0, alpha: 0.6)
            shadow.shadowBlurRadius = 6
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white, .paragraphStyle: paragraph, .shadow: shadow]
            NSAttributedString(string: scene.title, attributes: attributes)
                .draw(in: CGRect(x: frame.minX + 8, y: discRect.maxY + side * 0.05, width: frame.width - 16, height: font.lineHeight * 1.2))
        }
        context.restoreGState()
    }
}
