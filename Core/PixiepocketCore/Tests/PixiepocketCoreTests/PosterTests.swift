import CoreGraphics
import Foundation
import PixiepocketCore
import Testing

struct PosterTests {

    @Test func everyLayoutKeepsItsPanelsInsideTheCanvasAboveTheTitleWithoutOverlapping() {
        for layout in PosterLayout.allCases {
            let canvas = CGRect(origin: .zero, size: layout.canvasSize)
            let slots = layout.slots
            for slot in slots {
                #expect(canvas.contains(slot), "\(layout) \(slot)")
                #expect(slot.maxY < layout.titleFrame.minY, "\(layout) \(slot)")
            }
            for (index, slot) in slots.enumerated() {
                for other in slots[(index + 1)...] {
                    #expect(slot.intersection(other).width * slot.intersection(other).height < 0.5, "\(layout)")
                }
            }
            #expect(canvas.contains(layout.titleFrame))
        }
    }

    @Test func layoutsAskForTheShapesTheirSlotsNeed() {
        #expect(PosterLayout.classic.shapes == [.portrait, .square, .square, .square])
        #expect(PosterLayout.hero.shapes == [.landscape, .square, .square])
        #expect(PosterLayout.six.shapes == Array(repeating: .portrait, count: 6))
        #expect(PosterLayout.story.shapes == [.landscape, .landscape, .landscape])
        let story = PosterLayout.story.canvasSize
        #expect(abs(story.width / story.height - 9.0 / 16.0) < 0.0001, "\(story)")
        for layout in PosterLayout.allCases {
            for slot in layout.slots {
                let aspect = slot.width / slot.height
                let shape = PanelShape.nearest(toAspect: aspect)
                let margin = PanelShape.allCases.filter { $0 != shape }.map { abs(log($0.aspect / aspect)) - abs(log(shape.aspect / aspect)) }.min() ?? 1
                #expect(margin > 0.04, "\(layout) slot \(slot) sits between two shapes")
            }
        }
    }

    @Test func shapesMapToTheSizesMakoTurnsIntoAspectRatios() {
        #expect(PanelShape.portrait.requestSize == "1024x1536")
        #expect(PanelShape.landscape.requestSize == "1536x1024")
        #expect(PanelShape.square.requestSize == "1024x1024")
        #expect(PanelShape.nearest(toAspect: 0.5) == .portrait)
        #expect(PanelShape.nearest(toAspect: 2) == .landscape)
        #expect(PanelShape.nearest(toAspect: 1.1) == .square)
        #expect(PanelShape.nearest(toAspect: 0) == .square)
    }

    @Test func aPromptCarriesTheStyleTheCastTheSceneAndTheGuardrails() {
        let solo = PosterPrompt.compose(scene: "on a yacht", cast: .solo, shape: .landscape)
        #expect(solo.contains("cinematic still from a big-budget feature film"))
        #expect(solo.contains("never in the look of an existing film, game or franchise"))
        #expect(!solo.lowercased().contains("video game"))
        #expect(solo.contains("The person from the reference photo"))
        #expect(solo.contains("Scene: on a yacht"))
        #expect(solo.contains("Wide cinematic composition"))
        #expect(solo.contains("No text, letters"))
        #expect(solo.contains("weapons"))
        let duo = PosterPrompt.compose(scene: "in a diner", cast: .duo, shape: .portrait)
        #expect(duo.contains("two reference photos"))
        #expect(duo.contains("Tall vertical composition"))
    }

    private func summary(premium: Allowance? = nil, runway: Runway? = nil, balanceEdits: Int = 0) -> EditsSummary {
        EditsSummary(creditsPerEdit: 21, balanceEdits: balanceEdits, tiers: [TierCost(tier: "standard", edits: 1), TierCost(tier: "max", edits: 5)], premium: premium, runway: runway)
    }

    private func runway(_ state: Runway.State, today: Int) -> Runway {
        Runway(state: state, days: 7, dailyLimit: 5, todayRemaining: today, resetsAt: "2026-11-28T00:00:00Z", endsAt: nil)
    }

    @Test func thePixieWeekAlonePaintsOnlyTheOpeningSceneAndSealsTheRest() {
        for state in [Runway.State.available, .active] {
            let taste = PosterCost(panels: 4, summary: summary(runway: runway(state, today: 5)), balanceEdits: 0)
            #expect(taste.paintable == [0] && taste.sealed == [1, 2, 3])
            #expect(taste.isTaste && !taste.isCovered && !taste.isFree)
            #expect(taste.free == 1 && taste.paid == 0 && taste.missing == 3)
        }
        let rest = PosterCost(slots: [1, 2, 3], summary: summary(runway: runway(.active, today: 4)), balanceEdits: 0)
        #expect(rest.paintable.isEmpty && rest.sealed == [1, 2, 3] && rest.missing == 3 && !rest.isTaste)
        let reshoot = PosterCost(slots: [0], summary: summary(runway: runway(.active, today: 2)), balanceEdits: 0)
        #expect(reshoot.paintable == [0] && reshoot.sealed.isEmpty && reshoot.isFree && !reshoot.isTaste)
        let spentToday = PosterCost(panels: 4, summary: summary(runway: runway(.active, today: 0)), balanceEdits: 0)
        #expect(spentToday.paintable.isEmpty && spentToday.sealed == [0, 1, 2, 3] && spentToday.missing == 4)
        let ended = PosterCost(panels: 3, summary: summary(runway: runway(.ended, today: 5)), balanceEdits: 0)
        #expect(ended.paintable.isEmpty && ended.missing == 3 && !ended.isTaste)
        let six = PosterCost(panels: 6, summary: summary(runway: runway(.active, today: 5)), balanceEdits: 0)
        #expect(six.paintable == [0] && six.sealed.count == 5)
    }

    @Test func boughtEditsOpenTheWholePosterAndThePixieWeekStillPaysFirst() {
        let bought = PosterCost(panels: 4, summary: summary(runway: runway(.active, today: 5)), balanceEdits: 1)
        #expect(bought.paintable == [0, 1, 2, 3] && bought.sealed.isEmpty && bought.isFree && !bought.isTaste)
        let mixed = PosterCost(panels: 6, summary: summary(runway: runway(.active, today: 2)), balanceEdits: 10)
        #expect(mixed.free == 2 && mixed.paid == 4 && mixed.missing == 0 && !mixed.isFree)
        let short = PosterCost(panels: 4, summary: summary(runway: runway(.active, today: 1)), balanceEdits: 1)
        #expect(short.missing == 2 && !short.isCovered && short.paintable.isEmpty && short.sealed == [0, 1, 2, 3])
        let finishing = PosterCost(slots: [1, 2, 3], summary: summary(runway: runway(.active, today: 4)), balanceEdits: 10)
        #expect(finishing.paintable == [1, 2, 3] && finishing.isFree)
    }

    @Test func plusPaysBeforeTheBalanceAndAnEndedWeekPaysNothing() {
        let plus = PosterCost(panels: 6, summary: summary(premium: Allowance(limit: 60, remaining: 4, resetsAt: "x")), balanceEdits: 1)
        #expect(plus.free == 4 && plus.paid == 1 && plus.missing == 1)
        let ended = PosterCost(panels: 3, summary: summary(runway: runway(.ended, today: 5)), balanceEdits: 3)
        #expect(ended.free == 0 && ended.paid == 3 && ended.isCovered)
        let plusCovers = PosterCost(panels: 4, summary: summary(premium: Allowance(limit: 60, remaining: 60, resetsAt: "x")), balanceEdits: 0)
        #expect(plusCovers.paintable == [0, 1, 2, 3] && plusCovers.isFree && plusCovers.sealed.isEmpty)
        let plusSpent = PosterCost(panels: 4, summary: summary(premium: Allowance(limit: 60, remaining: 0, resetsAt: "x"), runway: runway(.active, today: 5)), balanceEdits: 0)
        #expect(plusSpent.paintable.isEmpty && plusSpent.missing == 4)
        let unknown = PosterCost(panels: 3, summary: nil, balanceEdits: 0)
        #expect(unknown.total == 3 && unknown.missing == 3 && unknown.paintable.isEmpty)
    }

    @Test func aCropKeepsTheTargetShapeAndTheFacesInside() {
        let image = CGSize(width: 1000, height: 1500)
        let face = CGRect(x: 700, y: 200, width: 150, height: 150)
        let crop = PosterCrop.rect(imageSize: image, faces: [face], targetAspect: 1)
        #expect(crop.width == 1000 && crop.height == 1000)
        #expect(crop.contains(face))
        let wide = PosterCrop.rect(imageSize: image, faces: [face], targetAspect: 2)
        #expect(abs(wide.width / wide.height - 2) < 0.01)
        #expect(wide.contains(face))
        let lowFace = CGRect(x: 100, y: 1300, width: 120, height: 120)
        #expect(PosterCrop.rect(imageSize: image, faces: [lowFace], targetAspect: 1).contains(lowFace))
    }

    @Test func aCropWithoutFacesSitsOnTheUpperMiddleAndStaysInTheImage() {
        let image = CGSize(width: 1536, height: 1024)
        let crop = PosterCrop.rect(imageSize: image, faces: [], targetAspect: 0.5)
        #expect(crop.height == 1024 && crop.width == 512)
        #expect(abs(crop.midX - 768) <= 1)
        #expect(CGRect(origin: .zero, size: image).contains(crop))
    }

    @Test func titlesAreOneTrimmedLineWithinTheLimit() {
        #expect(PosterTitle.clean("  Sunset\n  Getaway  ") == "Sunset Getaway")
        #expect(PosterTitle.clean(String(repeating: "A", count: 40)).count == PosterTitle.maxLength)
        #expect(PosterTitle.clean("   ") == "")
    }

    @Test func aNewLayoutKeepsTheMadePanelsInOrderAndOnlyNeedsTheRest() {
        var project = PosterProject(layout: .hero, cast: .duo, sceneIDs: ["a", "b", "c"], title: "T", names: "", titleStyle: "sunset", panels: [
            PosterPanel(slot: 2, sceneID: "c", file: "c.png", shape: .square),
            PosterPanel(slot: 0, sceneID: "a", file: "a.png", shape: .landscape),
            PosterPanel(slot: 1, sceneID: "b", file: "b.png", shape: .square)
        ])
        #expect(project.missingSlots.isEmpty)
        project.relayout(to: .six, fillingScenesFrom: ["a", "d", "e", "f", "g"])
        #expect(project.panels.map(\.slot) == [0, 1, 2])
        #expect(project.panels.map(\.sceneID) == ["a", "b", "c"])
        #expect(project.sceneIDs == ["a", "b", "c", "d", "e", "f"])
        #expect(project.missingSlots == [3, 4, 5])
        project.relayout(to: .hero, fillingScenesFrom: [])
        #expect(project.missingSlots.isEmpty)
        #expect(project.sceneIDs == ["a", "b", "c"])
    }

    @Test func aProjectSurvivesARoundTripThroughJSON() throws {
        let project = PosterProject(layout: .story, cast: .solo, sceneIDs: ["x"], title: "Heat", names: "Ana", titleStyle: "neon", panels: [PosterPanel(slot: 0, sceneID: "x", file: "x.png", shape: .landscape)])
        let data = try JSONEncoder().encode(project)
        #expect(try JSONDecoder().decode(PosterProject.self, from: data) == project)
    }
}
