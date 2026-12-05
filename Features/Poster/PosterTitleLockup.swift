import UIKit

/// Sets a poster's names, title and billing block in the band under the panels, the way a film's one-sheet does.
/// Lettering is drawn on the device, never by the model, so it is always spelled exactly as typed and stays sharp at
/// any size.
nonisolated enum PosterTitleLockup {
    private struct Look {
        let titleFont: String
        let namesFont: String
        let uppercase: Bool
        let fill: [UIColor]
        let outline: UIColor?
        let outlineWidth: CGFloat
        let glow: UIColor?
        let namesColor: UIColor
        let titleKern: CGFloat
    }

    private static func look(_ style: PosterTitleStyle) -> Look {
        switch style {
        case .sunset:
            return Look(titleFont: "Optima-ExtraBlack", namesFont: "Optima-Bold", uppercase: true,
                        fill: [UIColor(hex: 0xFBF8F1), UIColor(hex: 0xDCD5C6), UIColor(hex: 0xA39A89)],
                        outline: UIColor(hex: 0x050508), outlineWidth: 5, glow: nil, namesColor: UIColor(hex: 0xEDE7DA), titleKern: 0.08)
        case .neon:
            return Look(titleFont: "AvenirNextCondensed-Heavy", namesFont: "AvenirNextCondensed-DemiBold", uppercase: true,
                        fill: [UIColor.white, UIColor(hex: 0xFFE4EA)],
                        outline: nil, outlineWidth: 0, glow: UIColor(hex: 0xFF2E5F), namesColor: UIColor(hex: 0xFFC2CF), titleKern: 0.02)
        case .script:
            return Look(titleFont: "SnellRoundhand-Black", namesFont: "Didot", uppercase: false,
                        fill: [UIColor(hex: 0xFFF1B8), UIColor(hex: 0xF7B733), UIColor(hex: 0xD9781F)],
                        outline: UIColor(hex: 0x1A0E05), outlineWidth: 16, glow: nil, namesColor: UIColor(hex: 0xF7D488), titleKern: 0)
        case .wanted:
            return Look(titleFont: "Rockwell-Bold", namesFont: "Rockwell", uppercase: true,
                        fill: [UIColor(hex: 0xF7E9CD), UIColor(hex: 0xE6C795), UIColor(hex: 0xC79A5C)],
                        outline: UIColor(hex: 0x1B1108), outlineWidth: 16, glow: nil, namesColor: UIColor(hex: 0xE9D5AC), titleKern: 0.02)
        }
    }

    /// Draws the lockup centred in `rect` of the current context, in the context's own units: the names on top,
    /// the title, and the billing block with its release line at the foot.
    static func draw(title: String, names: String, style: PosterTitleStyle, in rect: CGRect, context: CGContext) {
        let look = look(style)
        let titleText = look.uppercase ? title.uppercased() : title
        let namesText = names.uppercased()
        let hasNames = !namesText.isEmpty
        let namesHeight = hasNames ? rect.height * 0.15 : 0
        let billingHeight = rect.height * 0.21
        let titleBox = CGRect(x: rect.minX, y: rect.minY + namesHeight, width: rect.width, height: rect.height - namesHeight - billingHeight)

        if hasNames {
            drawNames(namesText, look: look, in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: namesHeight))
        }
        drawBilling(names: names, look: look, in: CGRect(x: rect.minX, y: rect.maxY - billingHeight, width: rect.width, height: billingHeight))
        guard !titleText.isEmpty else { return }
        let size = fittedSize(titleText, look: look, box: titleBox.insetBy(dx: titleBox.width * 0.04, dy: 0))
        let font = UIFont(name: look.titleFont, size: size) ?? .systemFont(ofSize: size, weight: .black)
        let kern = size * look.titleKern
        let measured = (titleText as NSString).size(withAttributes: [.font: font, .kern: kern])
        let origin = CGPoint(x: titleBox.midX - measured.width / 2 + kern / 2, y: titleBox.midY - measured.height / 2)

        context.saveGState()
        if let outline = look.outline {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: size * 0.05), blur: size * 0.1, color: UIColor(white: 0, alpha: 0.85).cgColor)
            NSAttributedString(string: titleText, attributes: [.font: font, .kern: kern, .strokeColor: outline, .strokeWidth: look.outlineWidth]).draw(at: origin)
            context.restoreGState()
        }
        if let glow = look.glow {
            for (blur, alpha) in [(size * 0.45, 0.9), (size * 0.18, 1.0)] {
                context.saveGState()
                context.setShadow(offset: .zero, blur: blur, color: glow.withAlphaComponent(alpha).cgColor)
                NSAttributedString(string: titleText, attributes: [.font: font, .kern: kern, .foregroundColor: glow]).draw(at: origin)
                context.restoreGState()
            }
        }
        drawGradientText(titleText, font: font, kern: kern, at: origin, size: measured, colors: look.fill, context: context)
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

    /// The credits a one-sheet carries under its title, in tall narrow capitals: who presents it, who stars and who
    /// directs, then the release line in heavier letters. It is shrunk to one line each so long names never wrap.
    private static func drawBilling(names: String, look: Look, in box: CGRect) {
        let credits = billingCredits(names: names).uppercased()
        let release = String(localized: "Coming soon").uppercased()
        let creditsBox = CGRect(x: box.minX + box.width * 0.06, y: box.minY + box.height * 0.08, width: box.width * 0.88, height: box.height * 0.4)
        let releaseBox = CGRect(x: box.minX, y: creditsBox.maxY + box.height * 0.06, width: box.width, height: box.height * 0.4)
        drawCentredLine(credits, fontName: "AvenirNextCondensed-Medium", kernRatio: 0.06, color: look.namesColor.withAlphaComponent(0.72), in: creditsBox)
        drawCentredLine(release, fontName: "AvenirNextCondensed-Bold", kernRatio: 0.3, color: look.namesColor.withAlphaComponent(0.92), in: releaseBox)
    }

    /// "PixiePocket presents · Starring Ana & Leo · A film by Pixie", leaving the starring credit out when the poster
    /// names no one.
    static func billingCredits(names: String) -> String {
        let cleaned = names.trimmingCharacters(in: .whitespacesAndNewlines)
        var parts = [String(localized: "PixiePocket presents")]
        if !cleaned.isEmpty {
            parts.append(String(localized: "Starring \(cleaned)"))
        }
        parts.append(String(localized: "A film by Pixie"))
        return parts.joined(separator: "  ·  ")
    }

    private static func drawCentredLine(_ text: String, fontName: String, kernRatio: CGFloat, color: UIColor, in box: CGRect) {
        let probe: CGFloat = 100
        let probeFont = UIFont(name: fontName, size: probe) ?? .systemFont(ofSize: probe, weight: .medium)
        let probeWidth = (text as NSString).size(withAttributes: [.font: probeFont, .kern: probe * kernRatio]).width
        guard probeWidth > 0 else { return }
        let size = max(6, min(box.height * 0.82, probe * box.width / probeWidth))
        let font = UIFont(name: fontName, size: size) ?? .systemFont(ofSize: size, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: size * kernRatio]
        let measured = (text as NSString).size(withAttributes: attributes)
        let origin = CGPoint(x: box.midX - measured.width / 2 + size * kernRatio / 2, y: box.midY - measured.height / 2)
        NSAttributedString(string: text, attributes: attributes).draw(at: origin)
    }

    /// Fills the glyphs with a top-to-bottom gradient: the glyphs are drawn into a transparency layer and the gradient
    /// is painted over them with source-in, so it lands only where they are.
    private static func drawGradientText(_ text: String, font: UIFont, kern: CGFloat, at origin: CGPoint, size: CGSize, colors: [UIColor], context: CGContext) {
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        NSAttributedString(string: text, attributes: [.font: font, .kern: kern, .foregroundColor: UIColor.white]).draw(at: origin)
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

    /// The largest point size at which `text` fits the box on one line, letter spacing included.
    private static func fittedSize(_ text: String, look: Look, box: CGRect) -> CGFloat {
        let probe: CGFloat = 100
        let font = UIFont(name: look.titleFont, size: probe) ?? .systemFont(ofSize: probe, weight: .black)
        let measured = (text as NSString).size(withAttributes: [.font: font, .kern: probe * look.titleKern])
        guard measured.width > 0, measured.height > 0 else { return probe }
        let byWidth = probe * box.width / measured.width
        let byHeight = probe * box.height / measured.height * 0.92
        return max(12, min(byWidth, byHeight))
    }
}
