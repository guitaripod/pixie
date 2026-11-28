import CoreGraphics
import Foundation

/// The shape one poster panel is drawn in, sent to mako as the OpenAI size it maps to a Gemini aspect ratio
/// (portrait 2:3, landscape 3:2, square 1:1), so the model composes for the slot instead of being cropped hard.
public enum PanelShape: String, Codable, Sendable, CaseIterable {
    case portrait
    case landscape
    case square

    public var requestSize: String {
        switch self {
        case .portrait: return "1024x1536"
        case .landscape: return "1536x1024"
        case .square: return "1024x1024"
        }
    }

    /// Width over height.
    public var aspect: CGFloat {
        switch self {
        case .portrait: return 2.0 / 3.0
        case .landscape: return 3.0 / 2.0
        case .square: return 1
        }
    }

    /// The shape whose aspect is closest to `aspect` on a logarithmic scale, where 2:3 and 3:2 are equally far
    /// from square.
    public static func nearest(toAspect aspect: CGFloat) -> PanelShape {
        guard aspect > 0 else { return .square }
        return allCases.min { abs(log($0.aspect / aspect)) < abs(log($1.aspect / aspect)) } ?? .square
    }

    /// How the panel is framed, so a tall slot gets a tall composition and a wide one a wide shot.
    var framing: String {
        switch self {
        case .portrait: return "Tall vertical composition, three-quarter or full-body shot."
        case .landscape: return "Wide cinematic composition with the scene around them."
        case .square: return "Medium shot, the people filling the frame."
        }
    }
}

/// Who the poster stars: one person from one photo, or two people from two photos.
public enum PosterCast: String, Codable, Sendable, CaseIterable {
    case solo
    case duo

    public var photoCount: Int {
        switch self {
        case .solo: return 1
        case .duo: return 2
        }
    }

    var subject: String {
        switch self {
        case .solo:
            return "The person from the reference photo is the star."
        case .duo:
            return "The two people from the two reference photos are partners in crime, both in the scene together: the first photo shows one of them and the second photo the other."
        }
    }
}

/// How the panels and the title sit on the poster, in design points on a canvas 1080 points wide. The renderer
/// scales them to the export size, so every layout keeps the same gutters and title band.
public enum PosterLayout: String, Codable, Sendable, CaseIterable {
    case classic
    case hero
    case six
    case story

    public static let designWidth: CGFloat = 1080
    static let margin: CGFloat = 24
    static let gutter: CGFloat = 14

    public var canvasSize: CGSize {
        switch self {
        case .classic, .hero, .six: return CGSize(width: 1080, height: 1350)
        case .story: return CGSize(width: 1080, height: 1920)
        }
    }

    /// The height of the band under the panels that holds the title.
    var titleBandHeight: CGFloat {
        switch self {
        case .classic, .hero, .six: return 236
        case .story: return 330
        }
    }

    public var titleFrame: CGRect {
        let size = canvasSize
        let top = size.height - titleBandHeight
        return CGRect(x: Self.margin, y: top, width: size.width - Self.margin * 2, height: titleBandHeight - Self.margin)
    }

    /// The area the panels share, inside the outer margin and above the title band.
    var panelArea: CGRect {
        let size = canvasSize
        return CGRect(x: Self.margin, y: Self.margin, width: size.width - Self.margin * 2, height: size.height - titleBandHeight - Self.margin - Self.gutter)
    }

    public var slots: [CGRect] {
        let area = panelArea
        let gap = Self.gutter
        switch self {
        case .classic:
            let leftWidth = ((area.width - gap) * 0.6).rounded()
            let rightWidth = area.width - gap - leftWidth
            let rightX = area.minX + leftWidth + gap
            let rowHeight = (area.height - gap * 2) / 3
            return [CGRect(x: area.minX, y: area.minY, width: leftWidth, height: area.height)]
                + (0..<3).map { CGRect(x: rightX, y: area.minY + CGFloat($0) * (rowHeight + gap), width: rightWidth, height: rowHeight) }
        case .hero:
            let heroHeight = ((area.height - gap) * 0.52).rounded()
            let lowerY = area.minY + heroHeight + gap
            let lowerHeight = area.maxY - lowerY
            let halfWidth = (area.width - gap) / 2
            return [
                CGRect(x: area.minX, y: area.minY, width: area.width, height: heroHeight),
                CGRect(x: area.minX, y: lowerY, width: halfWidth, height: lowerHeight),
                CGRect(x: area.minX + halfWidth + gap, y: lowerY, width: halfWidth, height: lowerHeight)
            ]
        case .six:
            let columnWidth = (area.width - gap * 2) / 3
            let rowHeight = (area.height - gap) / 2
            return (0..<2).flatMap { row in
                (0..<3).map { column in
                    CGRect(x: area.minX + CGFloat(column) * (columnWidth + gap), y: area.minY + CGFloat(row) * (rowHeight + gap), width: columnWidth, height: rowHeight)
                }
            }
        case .story:
            let rowHeight = (area.height - gap * 2) / 3
            return (0..<3).map { CGRect(x: area.minX, y: area.minY + CGFloat($0) * (rowHeight + gap), width: area.width, height: rowHeight) }
        }
    }

    public var panelCount: Int { slots.count }

    /// The shape each slot's panel is drawn in.
    public var shapes: [PanelShape] {
        slots.map { PanelShape.nearest(toAspect: $0.width / $0.height) }
    }
}

/// The instruction for one panel: the house style every panel shares, who is in it, the scene and its framing.
/// The style is what keeps four separate images reading as one poster.
public enum PosterPrompt {
    static let style = "Bold hand-painted crime-caper illustration in the style of modern open-world video game loading-screen art: confident black ink outlines, cel-shaded colour with soft painted gradients, a saturated sun-drenched palette of hot pink, teal, orange and gold, strong graphic shadows, slightly stylised proportions and dramatic cinematic lighting."
    static let identity = "Keep every face, facial feature, skin tone, hairstyle and identity clearly recognisable from the reference photos; restyle the clothes to suit the scene."
    static let guardrails = "Original characters and places only. No text, letters, numbers, logos, brand names, signs with writing, watermarks, borders, guns or other weapons."

    public static func compose(scene: String, cast: PosterCast, shape: PanelShape) -> String {
        [style, cast.subject, "Scene: \(scene)", shape.framing, identity, guardrails].joined(separator: " ")
    }
}

/// How the slots of a poster would be paid. With Plus or bought edits it mirrors mako's order per request: the Plus
/// allowance or the Pixie Week's edits for today first, then bought edits. A person who holds neither is on the
/// Pixie Week alone, and the week paints only a poster's opening scene: every other slot stays sealed until Plus or
/// a pack of edits.
public struct PosterCost: Sendable, Equatable {
    /// The slot the Pixie Week paints for a person with neither Plus nor bought edits: the layout's biggest panel.
    public static let openingSlot = 0

    public let total: Int
    public let free: Int
    public let paid: Int
    public let missing: Int
    /// The slots to paint now: all of them when they are covered, the opening scene alone as a taste, or none.
    public let paintable: [Int]
    /// The slots that wait for Plus or more edits.
    public let sealed: [Int]

    public init(slots: [Int], summary: EditsSummary?, balanceEdits: Int) {
        let perPanel = max(1, summary?.edits(forTier: EditTier.standard) ?? 1)
        let balance = max(0, balanceEdits)
        let weekToday = summary?.runway.flatMap { $0.isOpen ? max(0, $0.todayRemaining) : nil } ?? 0
        total = slots.count * perPanel
        if summary?.premium == nil, balance == 0 {
            let opens = slots.contains(Self.openingSlot) && weekToday >= perPanel
            free = opens ? perPanel : 0
            paid = 0
            paintable = opens ? [Self.openingSlot] : []
        } else {
            free = min(total, max(0, summary?.premium?.remaining ?? weekToday))
            paid = min(total - free, balance)
            paintable = free + paid == total ? slots : []
        }
        missing = total - free - paid
        let painted = paintable
        sealed = slots.filter { !painted.contains($0) }
    }

    public init(panels: Int, summary: EditsSummary?, balanceEdits: Int) {
        self.init(slots: Array(0..<max(0, panels)), summary: summary, balanceEdits: balanceEdits)
    }

    public var isCovered: Bool { missing == 0 }
    public var isFree: Bool { total > 0 && free == total }
    /// The Pixie Week paints the opening scene and the rest of these slots stay sealed.
    public var isTaste: Bool { !paintable.isEmpty && !sealed.isEmpty }
}

/// Where to cut a generated panel so it fills its slot without losing the faces in it.
public enum PosterCrop {
    /// The largest rect of `targetAspect` inside an image of `imageSize`, centred on the faces (in the image's
    /// top-left coordinates) and placing them a little above the middle, or on the upper middle when there are none.
    public static func rect(imageSize: CGSize, faces: [CGRect], targetAspect: CGFloat) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, targetAspect > 0 else { return CGRect(origin: .zero, size: imageSize) }
        let imageAspect = imageSize.width / imageSize.height
        let size: CGSize
        if imageAspect > targetAspect {
            size = CGSize(width: imageSize.height * targetAspect, height: imageSize.height)
        } else {
            size = CGSize(width: imageSize.width, height: imageSize.width / targetAspect)
        }
        let focus: CGPoint
        if let union = faces.filter({ !$0.isEmpty }).reduce(nil, { (partial: CGRect?, face: CGRect) in partial?.union(face) ?? face }) {
            focus = CGPoint(x: union.midX, y: union.midY + size.height * 0.08)
        } else {
            focus = CGPoint(x: imageSize.width / 2, y: imageSize.height * 0.45)
        }
        let x = min(max(focus.x - size.width / 2, 0), imageSize.width - size.width)
        let y = min(max(focus.y - size.height / 2, 0), imageSize.height - size.height)
        return CGRect(x: x, y: y, width: size.width, height: size.height).integral.intersection(CGRect(origin: .zero, size: imageSize))
    }
}

/// The title a person types, kept to one line the lockup can set large.
public enum PosterTitle {
    public static let maxLength = 22
    public static let maxNamesLength = 32

    public static func clean(_ text: String, limit: Int = maxLength) -> String {
        let words = text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return String(words.joined(separator: " ").prefix(limit))
    }
}

/// A poster as it is kept on the device: what was chosen and the file of each panel made so far.
public struct PosterProject: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var createdAt: Date
    public var layout: PosterLayout
    public var cast: PosterCast
    public var sceneIDs: [String]
    public var title: String
    public var names: String
    public var titleStyle: String
    public var panels: [PosterPanel]

    public init(id: UUID = UUID(), createdAt: Date = Date(), layout: PosterLayout, cast: PosterCast, sceneIDs: [String], title: String, names: String, titleStyle: String, panels: [PosterPanel] = []) {
        self.id = id
        self.createdAt = createdAt
        self.layout = layout
        self.cast = cast
        self.sceneIDs = sceneIDs
        self.title = title
        self.names = names
        self.titleStyle = titleStyle
        self.panels = panels
    }

    /// The panel made for `slot`, if any.
    public func panel(forSlot slot: Int) -> PosterPanel? {
        panels.first { $0.slot == slot }
    }

    /// Slots of the current layout that still need a panel.
    public var missingSlots: [Int] {
        (0..<layout.panelCount).filter { panel(forSlot: $0) == nil }
    }

    /// Switches to `layout`, keeping every panel already made in slot order so a smaller layout shows the first
    /// ones and a larger one only needs the slots beyond them.
    public mutating func relayout(to newLayout: PosterLayout, fillingScenesFrom pool: [String]) {
        let ordered = panels.sorted { $0.slot < $1.slot }
        panels = ordered.enumerated().map { index, panel in
            PosterPanel(slot: index, sceneID: panel.sceneID, file: panel.file, shape: panel.shape)
        }
        layout = newLayout
        var scenes = Array(panels.prefix(newLayout.panelCount).map(\.sceneID))
        for scene in sceneIDs + pool where scenes.count < newLayout.panelCount && !scenes.contains(scene) {
            scenes.append(scene)
        }
        sceneIDs = scenes
    }
}

public struct PosterPanel: Codable, Sendable, Equatable {
    public let slot: Int
    public let sceneID: String
    public let file: String
    public let shape: PanelShape

    public init(slot: Int, sceneID: String, file: String, shape: PanelShape) {
        self.slot = slot
        self.sceneID = sceneID
        self.file = file
        self.shape = shape
    }
}
