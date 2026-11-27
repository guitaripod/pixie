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
}

/// Draws a poster: black ground, each panel cut to its slot around the faces in it, a placeholder for a slot still
/// waiting, and the title lockup in the band underneath.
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
}
