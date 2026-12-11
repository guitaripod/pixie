import Foundation
import MidgarCommerce
import Testing
import UIKit

@testable import Pixie

struct ReviewPromptTests {
    private final class Storage: MidgarReviewStorage, @unchecked Sendable {
        var state = MidgarReviewState()
        func load() -> MidgarReviewState { state }
        func save(_ state: MidgarReviewState) -> Bool {
            self.state = state
            return true
        }
    }

    private final class ManualClock: @unchecked Sendable {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    /// A policy on the second visit of a person who installed the day before, the first visit at which an ask can come.
    private func policyOnTheSecondVisit(at clock: ManualClock) -> MidgarReviewPolicy {
        let storage = Storage()
        storage.state = MidgarReviewState(firstLaunch: clock.now.addingTimeInterval(-86_400), sessions: 1)
        let policy = MidgarReviewPolicy(storage: storage, appVersion: "9.9.9", clock: { clock.now }, center: NotificationCenter())
        policy.beginSession()
        return policy
    }

    private func makeDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "ReviewPromptTests-\(UUID().uuidString)")!
        return defaults
    }

    @Test func theNewestRecordedAskBecomesThePoliciesLastPrompt() {
        let defaults = makeDefaults()
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        let newer = Date(timeIntervalSince1970: 1_750_000_000)
        defaults.set([older.timeIntervalSince1970, newer.timeIntervalSince1970], forKey: LegacyReviewState.askDatesKey)
        let storage = Storage()

        LegacyReviewState.migrate(from: defaults, into: storage)

        #expect(storage.state.lastPrompt == newer)
    }

    @Test func theOldPerVersionFlagCountsAsAnAskMadeNow() {
        let defaults = makeDefaults()
        defaults.set("1.5.0", forKey: LegacyReviewState.legacyPromptedVersionKey)
        let storage = Storage()
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        LegacyReviewState.migrate(from: defaults, into: storage, now: now)

        #expect(storage.state.lastPrompt == now)
        #expect(storage.state.lastPromptedVersion == "1.5.0")
    }

    @Test func aPersonNeverAskedKeepsAnEmptyHistory() {
        let storage = Storage()

        LegacyReviewState.migrate(from: makeDefaults(), into: storage)

        #expect(storage.state.lastPrompt == nil)
    }

    @Test func theMigrationRunsOnce() {
        let defaults = makeDefaults()
        defaults.set([1_700_000_000.0], forKey: LegacyReviewState.askDatesKey)
        let storage = Storage()
        LegacyReviewState.migrate(from: defaults, into: storage)
        storage.state.lastPrompt = nil

        LegacyReviewState.migrate(from: defaults, into: storage)

        #expect(storage.state.lastPrompt == nil)
    }

    @MainActor @Test func aShareThatReachesSomeoneIsThePeakAndAKeptImageIsGood() {
        #expect(ReviewPrompt.shareMoment(.message) == .peak(.advocacy))
        #expect(ReviewPrompt.shareMoment(.airDrop) == .peak(.advocacy))
        #expect(ReviewPrompt.shareMoment(UIActivity.ActivityType("net.whatsapp.WhatsApp.ShareExtension")) == .peak(.advocacy))
        #expect(ReviewPrompt.shareMoment(.saveToCameraRoll) == .good(.keep))
        #expect(ReviewPrompt.shareMoment(UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles")) == .good(.keep))
        #expect(ReviewPrompt.shareMoment(.copyToPasteboard) == .minor(.keep))
        #expect(ReviewPrompt.shareMoment(nil) == .minor(.keep))
    }

    @Test func aSaveRightAfterTheGenerationItKeepsAsksOnTheSecondVisit() {
        let clock = ManualClock(Date(timeIntervalSince1970: 1_800_000_000))
        let policy = policyOnTheSecondVisit(at: clock)

        #expect(policy.noteMoment(.good(.creation)) == .hold(.momentTooSmall))

        clock.now = clock.now.addingTimeInterval(40)

        #expect(policy.noteMoment(.good(.keep)) == .prompt)
    }

    @Test func aFinishedPosterAsksOnItsOwnButNeverOnTheFirstVisit() {
        let installed = Date(timeIntervalSince1970: 1_800_000_000)
        let firstVisit = MidgarReviewPolicy(
            storage: Storage(), appVersion: "9.9.9", clock: { installed }, center: NotificationCenter())
        firstVisit.beginSession()

        #expect(firstVisit.noteMoment(.peak(.creation)) == .hold(.tooFewSessions))
        #expect(policyOnTheSecondVisit(at: ManualClock(installed)).noteMoment(.peak(.creation)) == .prompt)
    }

    @Test func aFailedGenerationHoldsBackTheResultThatFollowsIt() {
        let clock = ManualClock(Date(timeIntervalSince1970: 1_800_000_000))
        let policy = policyOnTheSecondVisit(at: clock)
        policy.noteFriction(.failure, domain: .ai)
        clock.now = clock.now.addingTimeInterval(5 * 60)

        #expect(policy.noteMoment(.peak(.creation)) == .hold(.recentFailure))
    }

    @MainActor @Test func onlyAFailureThatBlamesTheAppCountsAsFriction() {
        #expect(GenerationError.insufficientCredits(required: 2, available: 0).fault == nil)
        #expect(GenerationError.unavailableInRegion.fault == nil)
        #expect(GenerationError.modelDeclined.fault == .refused)
        #expect(GenerationError.contentPolicyViolation.fault == .refused)
        #expect(GenerationError.networkError.fault == .offline)
        #expect(GenerationError.serverError(code: 502).fault == .server)
        #expect(GenerationError.rateLimitExceeded.fault == .quota)
    }

    @Test func aPolicyThatWasPromptedRecentlyHoldsBack() {
        let storage = Storage()
        storage.state = MidgarReviewState(firstLaunch: .distantPast, sessions: 50, lastPrompt: Date())
        let policy = MidgarReviewPolicy(storage: storage, appVersion: "9.9.9", center: NotificationCenter())

        #expect(policy.noteSuccess() == false)
        #expect(policy.evaluate() == .hold(.promptedRecently))
    }
}
