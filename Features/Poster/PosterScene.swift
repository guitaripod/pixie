import PixiepocketCore
import UIKit

/// One scene a poster panel can show: a localized name for the chip and a tuned English description for the model,
/// which follows English best whatever language the app runs in.
nonisolated struct PosterScene: Hashable, Sendable {
    let id: String
    let symbol: String
    let title: String
    let prompt: String

    static func scene(id: String) -> PosterScene? {
        catalog.first { $0.id == id }
    }

    /// The scenes a new poster starts with, in the order their slots are filled: the big first slot gets the drive.
    static let opening = ["getaway", "mugshot", "neon", "swamp", "vault", "beach", "yacht"]

    /// Scene ids for `count` slots, keeping `current` where it can and then taking from the opening order.
    static func filled(_ current: [String], count: Int) -> [String] {
        var ids = Array(current.prefix(count))
        for id in opening + catalog.map(\.id) where ids.count < count && !ids.contains(id) {
            ids.append(id)
        }
        return ids
    }

    /// `count` different scenes in a random order, for Shuffle.
    static func shuffled(count: Int) -> [String] {
        Array(catalog.map(\.id).shuffled().prefix(count))
    }

    static let catalog: [PosterScene] = [
        PosterScene(id: "getaway", symbol: "car.side.fill", title: String(localized: "Getaway"),
                    prompt: "leaning back against the hood of a vintage pink convertible parked on an ocean causeway at sunset, palm trees and glowing water behind them, a duffel bag stuffed with cash on the hood beside them"),
        PosterScene(id: "neon", symbol: "sparkles", title: String(localized: "Neon Night"),
                    prompt: "in a packed neon-lit nightclub with pink and cyan lights and a mirror ball, dressed to impress, looking back over the shoulder with a knowing smile"),
        PosterScene(id: "mugshot", symbol: "person.crop.rectangle", title: String(localized: "Mugshot"),
                    prompt: "standing straight on against a scuffed concrete wall in a bare police station corridor, a harsh flash lighting them from the front, deadpan expression, hands at their sides"),
        PosterScene(id: "swamp", symbol: "water.waves", title: String(localized: "Swamp Run"),
                    prompt: "standing at the front of a flat-bottomed airboat gliding through a misty cypress swamp at dawn, the big caged fan behind them, an alligator watching from the water"),
        PosterScene(id: "vault", symbol: "lock.open.fill", title: String(localized: "The Vault"),
                    prompt: "walking out of a bank vault toward the viewer, one huge round steel vault door swung wide open behind them, each carrying a duffel bag of cash, dressed in sleek black with gloves"),
        PosterScene(id: "beach", symbol: "sun.max.fill", title: String(localized: "Beach Day"),
                    prompt: "on a sunny beach boardwalk by a striped lifeguard tower, palm trees and turquoise water behind, sunglasses on, a jet ski on the sand"),
        PosterScene(id: "yacht", symbol: "sailboat.fill", title: String(localized: "Yacht Party"),
                    prompt: "on the deck of a luxury yacht in a sparkling bay at sunset, champagne glasses raised, wind-swept hair, a glittering skyline behind"),
        PosterScene(id: "motel", symbol: "bed.double.fill", title: String(localized: "Motel Hideout"),
                    prompt: "on the balcony of a pastel two-storey roadside motel at dusk under glowing pink neon, watching the parking lot as if someone is coming"),
        PosterScene(id: "rooftop", symbol: "building.2.fill", title: String(localized: "Rooftop"),
                    prompt: "on a city rooftop at golden hour with art-deco hotels, palm-lined streets and the ocean behind, a phone in hand"),
        PosterScene(id: "run", symbol: "figure.run", title: String(localized: "On the Run"),
                    prompt: "running down a rain-slick downtown street at night, red and blue light glowing far behind, coats flying, a duffel bag of cash in hand"),
        PosterScene(id: "mansion", symbol: "figure.pool.swim", title: String(localized: "Mansion Pool"),
                    prompt: "lounging by a mansion's infinity pool with flamingo floats at sunset, gold jewellery and designer sunglasses"),
        PosterScene(id: "diner", symbol: "fork.knife", title: String(localized: "Late-Night Diner"),
                    prompt: "in a retro chrome diner booth at two in the morning under neon light, milkshakes on the table, planning the next score over a hand-drawn map"),
        PosterScene(id: "selfie", symbol: "camera.fill", title: String(localized: "Viral Selfie"),
                    prompt: "taking a selfie at a wild beach party at night with fireworks, a cheering crowd and a jet ski behind, grinning at the camera")
    ]
}

/// The lettering of a poster's title.
nonisolated enum PosterTitleStyle: String, CaseIterable, Sendable {
    case sunset
    case neon
    case script
    case wanted

    init(storedValue: String) {
        self = PosterTitleStyle(rawValue: storedValue) ?? .sunset
    }

    var name: String {
        switch self {
        case .sunset: return String(localized: "Sunset")
        case .neon: return String(localized: "Neon")
        case .script: return String(localized: "Script")
        case .wanted: return String(localized: "Wanted")
        }
    }
}

extension PosterLayout {
    var displayName: String {
        switch self {
        case .classic: return String(localized: "Classic")
        case .hero: return String(localized: "Hero")
        case .six: return String(localized: "Six Shots")
        case .story: return String(localized: "Story")
        }
    }
}

/// Suggested titles a new poster starts with, one picked at random.
nonisolated enum PosterTitleIdeas {
    static var all: [String] {
        [
            String(localized: "Sunset Getaway"),
            String(localized: "Partners in Crime"),
            String(localized: "Neon Heat"),
            String(localized: "Most Wanted"),
            String(localized: "The Big Score"),
            String(localized: "Palm Tree Heist")
        ]
    }

    static func random() -> String {
        all.randomElement() ?? "Sunset Getaway"
    }
}
