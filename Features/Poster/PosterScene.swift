import PixiepocketCore
import UIKit

/// One scene a poster panel can show: a localized name for the chip and a tuned English description for the model,
/// which follows English best whatever language the app runs in.
nonisolated struct PosterScene: Hashable, Sendable {
    let id: String
    let symbol: String
    let title: String
    let prompt: String

    /// The scene for `id`, following a retired scene to the one that took its place so a poster started before it
    /// was retired can still be finished and reshot.
    static func scene(id: String) -> PosterScene? {
        let current = retired[id] ?? id
        return catalog.first { $0.id == current }
    }

    /// Scenes from the first catalog and the genre scene each one became when the poster turned into a film poster.
    static let retired = ["swamp": "temple", "beach": "rooftop", "yacht": "spy", "motel": "neon", "mansion": "premiere", "selfie": "premiere"]

    /// The scenes a new poster starts with, in the order their slots are filled: the big first slot gets the spy
    /// thriller's terrace, then the scenes that keep it one film.
    static let opening = ["spy", "neon", "finale", "getaway", "vault", "premiere", "rooftop"]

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
        PosterScene(id: "spy", symbol: "suit.spade.fill", title: String(localized: "Spy Thriller"),
                    prompt: "in black tie on the marble terrace of a grand hotel above a glittering harbour at night, composed and watchful, a classic sports car parked on the drive below"),
        PosterScene(id: "neon", symbol: "cloud.rain.fill", title: String(localized: "Neon Rain"),
                    prompt: "in a narrow rain-soaked city alley at night under glowing neon tubes in abstract shapes, steam rising, puddles reflecting magenta and amber light, coat collars up, glancing over the shoulder"),
        PosterScene(id: "finale", symbol: "flame.fill", title: String(localized: "Big Finish"),
                    prompt: "walking calmly toward the camera along a harbour pier at dusk while a huge fireball blooms far behind them, not looking back, coats and hair lifted by the blast"),
        PosterScene(id: "getaway", symbol: "car.side.fill", title: String(localized: "Getaway"),
                    prompt: "leaning against the side of a dusty vintage muscle car parked on an empty desert highway at golden hour, heat haze over the road, red rock mesas far behind"),
        PosterScene(id: "vault", symbol: "lock.open.fill", title: String(localized: "The Vault"),
                    prompt: "walking out of a bank vault toward the viewer, one huge round steel vault door swung wide open behind them, each carrying a black duffel bag, dressed in sleek black with gloves"),
        PosterScene(id: "premiere", symbol: "star.fill", title: String(localized: "Premiere Night"),
                    prompt: "on the red carpet of a glamorous film premiere at night in evening wear, a wall of camera flashes and a cheering crowd behind a velvet rope"),
        PosterScene(id: "love", symbol: "heart.fill", title: String(localized: "Love Story"),
                    prompt: "on an old stone bridge over a river in a European city at blue hour, street lamps coming on, close together and smiling, the wind catching a scarf"),
        PosterScene(id: "western", symbol: "sun.dust.fill", title: String(localized: "Wild West"),
                    prompt: "standing in the dusty main street of a frontier town at high noon, a wooden saloon and a water tower behind, long coats and wide-brimmed hats, a tumbleweed rolling past"),
        PosterScene(id: "space", symbol: "moon.stars.fill", title: String(localized: "Deep Space"),
                    prompt: "on the bridge of a sleek spaceship in white flight suits, a vast ringed planet filling the window behind them, soft blue console light on their faces"),
        PosterScene(id: "temple", symbol: "leaf.fill", title: String(localized: "Lost Temple"),
                    prompt: "at the mossy stone entrance of a lost temple deep in the jungle, shafts of golden light falling through the canopy, explorer clothes and a worn leather satchel"),
        PosterScene(id: "woods", symbol: "flashlight.on.fill", title: String(localized: "Midnight Woods"),
                    prompt: "in a foggy forest at midnight lit by a single flashlight beam, bare twisted trees behind, wide-eyed and alert as something moves in the mist"),
        PosterScene(id: "mugshot", symbol: "person.crop.rectangle", title: String(localized: "Mugshot"),
                    prompt: "standing straight on against a scuffed concrete wall in a bare police station corridor, a harsh flash lighting them from the front, deadpan expression, hands at their sides"),
        PosterScene(id: "rooftop", symbol: "building.2.fill", title: String(localized: "Rooftop"),
                    prompt: "on a skyscraper rooftop at golden hour above a sprawling city, wind in their hair, the low sun flaring between the towers"),
        PosterScene(id: "run", symbol: "figure.run", title: String(localized: "On the Run"),
                    prompt: "running down a rain-slick downtown street at night, red and blue light glowing far behind, coats flying"),
        PosterScene(id: "diner", symbol: "fork.knife", title: String(localized: "Late-Night Diner"),
                    prompt: "in a retro chrome diner booth at two in the morning under warm light, milkshakes on the table, planning something over a hand-drawn map")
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
        case .sunset: return String(localized: "Blockbuster")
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
            String(localized: "Into the Night"),
            String(localized: "One Last Job"),
            String(localized: "Golden Hour"),
            String(localized: "Most Wanted"),
            String(localized: "Two of a Kind"),
            String(localized: "The Long Way Home")
        ]
    }

    static func random() -> String {
        all.randomElement() ?? "Into the Night"
    }
}
