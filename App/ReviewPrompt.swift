import MidgarCommerce
import MidgarCommerceUI
import UIKit

/// PixiePocket's rating ask, made by the shared ``MidgarReviewPrompter`` at the end of a good moment
/// (`docs/review-moments.md` in the monorepo).
///
/// People come for their own photo turned into something they want to keep, so the moments follow that: a generation
/// that returns images is a good creation, and the second in a sitting may ask; saving a result to Photos is a good
/// moment too, since keeping it is the act of liking it. A finished movie poster is the peak of the app's longest
/// project, and an image sent to someone through the share sheet is the peak of all: the person has just shown it off.
/// A copy only adds to the momentum. Each moment is reported from the screen it ended on, after any confirmation that
/// covers it has gone.
@MainActor
enum ReviewPrompt {
    private nonisolated static let successCountKey = "pixie.review.successfulGenerations"

    /// Results the person has had: generations that returned images and finished posters.
    nonisolated static var successfulGenerationCount: Int {
        UserDefaults.standard.integer(forKey: successCountKey)
    }

    nonisolated static let policy: MidgarReviewPolicy = {
        let storage = MidgarReviewFileStorage(appID: PixieMidgar.appID)
        LegacyReviewState.migrate(from: .standard, into: storage)
        return MidgarReviewPolicy(storage: storage)
    }()

    private static let prompter = MidgarReviewPrompter(policy: policy)

    /// The share sheet's ways out that keep the image on this side instead of sending it to anyone.
    private static let keeps: Set<UIActivity.ActivityType> = [
        .saveToCameraRoll, .print, UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles"),
    ]

    /// The share sheet's ways out that neither send nor keep the image anywhere it can be found again.
    private static let passesThrough: Set<UIActivity.ActivityType> = [
        .copyToPasteboard, .markupAsPDF, .assignToContact, .addToReadingList, .openInIBooks,
    ]

    /// Counts this launch and every return to the app as visits. Call it once at launch.
    static func start() {
        prompter.start()
    }

    /// Reports a purchase that failed, which holds the prompt back for a week.
    nonisolated static func notePurchaseFailure() {
        policy.notePurchaseFailure()
    }

    /// A generation that returned images, reported from the chat they appeared in.
    static func noteGeneration(from anchor: UIViewController) {
        countResult()
        prompter.note(.good(.creation), from: anchor)
    }

    /// A movie poster with every panel painted, reported from the board it was painted on.
    static func notePosterFinished(from anchor: UIViewController) {
        countResult()
        prompter.note(.peak(.creation), from: anchor)
    }

    /// Images saved to Photos, reported from the screen the save was made on once its confirmation is out of the way.
    static func noteSaved(from anchor: UIViewController) {
        prompter.note(.good(.keep), from: anchor)
    }

    /// A share sheet that finished, reported from the screen that opened it.
    static func noteShared(through activity: UIActivity.ActivityType?, from anchor: UIViewController) {
        prompter.note(shareMoment(activity), from: anchor)
    }

    /// What a finished share leaves for the prompt: the peak when the image went to someone, a good moment when it was
    /// kept, and momentum only for a copy or another way out that leaves nothing behind.
    static func shareMoment(_ activity: UIActivity.ActivityType?) -> MidgarReviewMoment {
        guard let activity, !passesThrough.contains(activity) else { return .minor(.keep) }
        return keeps.contains(activity) ? .good(.keep) : .peak(.advocacy)
    }

    private static func countResult() {
        UserDefaults.standard.set(successfulGenerationCount + 1, forKey: successCountKey)
    }
}

/// The ask history the app kept before `MidgarReviewPolicy`: a list of ask dates, and before that a flag with the app
/// version that had asked. A person who was asked recently must not be asked again the day the policy changes, so
/// the newest ask becomes the policy's last prompt the first time it runs.
nonisolated enum LegacyReviewState {
    static let askDatesKey = "pixie.review.askDates"
    static let legacyPromptedVersionKey = "pixie.review.promptedVersion"
    static let migratedKey = "pixie.review.migratedToMidgar"

    static func migrate(from defaults: UserDefaults, into storage: any MidgarReviewStorage, now: Date = Date()) {
        guard !defaults.bool(forKey: migratedKey) else { return }
        defaults.set(true, forKey: migratedKey)
        guard let lastAsk = lastAsk(in: defaults, now: now) else { return }
        var state = storage.load()
        guard state.lastPrompt == nil else { return }
        state.lastPrompt = lastAsk
        state.lastPromptedVersion = defaults.string(forKey: legacyPromptedVersionKey)
        storage.save(state)
    }

    /// The newest recorded ask, or `now` when only the old per-version flag survives, since its date was never kept.
    private static func lastAsk(in defaults: UserDefaults, now: Date) -> Date? {
        let seconds = defaults.array(forKey: askDatesKey) as? [Double] ?? []
        if let newest = seconds.max() { return Date(timeIntervalSince1970: newest) }
        return defaults.object(forKey: legacyPromptedVersionKey) == nil ? nil : now
    }
}
