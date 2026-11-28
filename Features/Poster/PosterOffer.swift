import PixiepocketCore
import UIKit

/// The poster a person is finishing when the store opens from Heist Poster: the store then leads with it instead of
/// the generic header.
struct PosterOffer {
    /// The poster as it stands, with its sealed scenes locked.
    let preview: UIImage?

    /// Whole Classic posters a week of Plus paints.
    static var postersPerPlusWeek: Int { PixiePacks.plusWeeklyEdits / PosterLayout.classic.panelCount }
}
