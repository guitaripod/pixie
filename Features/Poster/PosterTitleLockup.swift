import UIKit

/// Sets a poster's title and names in the band under the panels. Lettering is drawn on the device, never by the
/// model, so it is always spelled exactly as typed and stays sharp at any size.
nonisolated enum PosterTitleLockup {
    private struct Look {
        let titleFont: String
        let namesFont: String
        let uppercase: Bool
        let fill: [UIColor]
        let outline: UIColor?
        let glow: UIColor?
        let namesColor: UIColor
        let skew: CGFloat
    }

    private static func look(_ style: PosterTitleStyle) -> Look {
        switch style {
        case .sunset:
            return Look(titleFont: "Futura-CondensedExtraBold", namesFont: "Futura-Medium", uppercase: true,
                        fill: [UIColor(hex: 0xFFE07A), UIColor(hex: 0xFF8A4C), UIColor(hex: 0xFF3D8B)],
                        outline: UIColor(hex: 0x12081F), glow: nil, namesColor: .white, skew: -0.14)
        case .neon:
            return Look(titleFont: "AvenirNextCondensed-Heavy", namesFont: "AvenirNextCondensed-DemiBold", uppercase: true,
                        fill: [UIColor.white, UIColor(hex: 0xD9FBFF)],
                        outline: nil, glow: UIColor(hex: 0x19E3FF), namesColor: UIColor(hex: 0xFF5FB8), skew: 0)
        case .script:
            return Look(titleFont: "SnellRoundhand-Black", namesFont: "Futura-Medium", uppercase: false,
                        fill: [UIColor(hex: 0xFFF1B8), UIColor(hex: 0xF7B733), UIColor(hex: 0xD9781F)],
                        outline: UIColor(hex: 0x1A0E05), glow: nil, namesColor: UIColor(hex: 0xF7D488), skew: 0)
        case .wanted:
            return Look(titleFont: "Rockwell-Bold", namesFont: "Rockwell", uppercase: true,
                        fill: [UIColor(hex: 0xF7E9CD), UIColor(hex: 0xE6C795), UIColor(hex: 0xC79A5C)],
                        outline: UIColor(hex: 0x1B1108), glow: nil, namesColor: UIColor(hex: 0xE9D5AC), skew: 0)
        }
    }

    /// Draws the lockup centred in `rect` of the current context, in the context's own units.
    static func draw(title: String, names: String, style: PosterTitleStyle, in rect: CGRect, context: CGContext) {
        let look = look(style)
        let titleText = look.uppercase ? title.uppercased() : title
        let namesText = names.uppercased()
        let hasNames = !namesText.isEmpty
        let namesHeight = hasNames ? rect.height * 0.2 : 0
        let titleBox = CGRect(x: rect.minX, y: rect.minY + namesHeight, width: rect.width, height: rect.height - namesHeight)

        if hasNames {
            drawNames(namesText, look: look, in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: namesHeight))
        }
        guard !titleText.isEmpty else { return }
        let size = fittedSize(titleText, fontName: look.titleFont, box: titleBox.insetBy(dx: titleBox.width * 0.04, dy: 0))
        let font = UIFont(name: look.titleFont, size: size) ?? .systemFont(ofSize: size, weight: .black)
        let measured = (titleText as NSString).size(withAttributes: [.font: font])
        let origin = CGPoint(x: titleBox.midX - measured.width / 2, y: titleBox.midY - measured.height / 2)

        context.saveGState()
        if look.skew != 0 {
            context.translateBy(x: titleBox.midX, y: titleBox.midY)
            context.concatenate(CGAffineTransform(a: 1, b: 0, c: look.skew, d: 1, tx: 0, ty: 0))
            context.translateBy(x: -titleBox.midX, y: -titleBox.midY)
        }
        if let outline = look.outline {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: size * 0.06), blur: size * 0.08, color: UIColor(hex: 0x2B0A3D, alpha: 0.9).cgColor)
            NSAttributedString(string: titleText, attributes: [.font: font, .strokeColor: outline, .strokeWidth: 16]).draw(at: origin)
            context.restoreGState()
        }
        if let glow = look.glow {
            for (blur, alpha) in [(size * 0.45, 0.9), (size * 0.18, 1.0)] {
                context.saveGState()
                context.setShadow(offset: .zero, blur: blur, color: glow.withAlphaComponent(alpha).cgColor)
                NSAttributedString(string: titleText, attributes: [.font: font, .foregroundColor: glow]).draw(at: origin)
                context.restoreGState()
            }
        }
        drawGradientText(titleText, font: font, at: origin, size: measured, colors: look.fill, context: context)
        context.restoreGState()
    }

    private static func drawNames(_ text: String, look: Look, in box: CGRect) {
        let size = max(10, box.height * 0.62)
        let font = UIFont(name: look.namesFont, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: look.namesColor, .kern: size * 0.32, .paragraphStyle: paragraph]
        let height = (text as NSString).size(withAttributes: attributes).height
        NSAttributedString(string: text, attributes: attributes).draw(in: CGRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height))
    }

    /// Fills the glyphs with a top-to-bottom gradient: the glyphs are drawn into a transparency layer and the gradient
    /// is painted over them with source-in, so it lands only where they are.
    private static func drawGradientText(_ text: String, font: UIFont, at origin: CGPoint, size: CGSize, colors: [UIColor], context: CGContext) {
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.white]).draw(at: origin)
        context.setBlendMode(.sourceIn)
        let cgColors = colors.map(\.cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
            let top = origin.y + size.height * 0.18
            let bottom = origin.y + size.height * 0.86
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// The largest point size at which `text` fits the box on one line.
    private static func fittedSize(_ text: String, fontName: String, box: CGRect) -> CGFloat {
        let probe: CGFloat = 100
        let font = UIFont(name: fontName, size: probe) ?? .systemFont(ofSize: probe, weight: .black)
        let measured = (text as NSString).size(withAttributes: [.font: font])
        guard measured.width > 0, measured.height > 0 else { return probe }
        let byWidth = probe * box.width / measured.width
        let byHeight = probe * box.height / measured.height * 0.92
        return max(12, min(byWidth, byHeight))
    }
}
