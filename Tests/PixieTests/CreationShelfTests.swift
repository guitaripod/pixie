import Testing
import UIKit
@testable import Pixie

struct CreationShelfTests {
    private func emptyShelf() -> (shelf: CreationShelf, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)", isDirectory: true)
        return (CreationShelf(folder: folder), folder)
    }

    private func picture(width: CGFloat = 320, height: CGFloat = 240) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemPurple.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func day(_ number: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(1_800_000_000 + number * 86_400))
    }

    @Test func theNewestPictureComesFirst() {
        let (shelf, folder) = emptyShelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        shelf.keep(picture(), from: "https://example.test/a.png", madeAt: day(1))
        shelf.keep(picture(), from: "https://example.test/c.png", madeAt: day(3))
        shelf.keep(picture(), from: "https://example.test/b.png", madeAt: day(2))
        shelf.settle()
        let ids = shelf.newest().map(\.id)
        #expect(ids.count == 3)
        #expect(Set(ids).count == 3)
        shelf.keep(picture(), from: "https://example.test/d.png", madeAt: day(4))
        shelf.settle()
        #expect(Array(shelf.newest().map(\.id).dropFirst()) == ids)
    }

    @Test func aFullShelfDropsItsOldestAndRefusesAnythingOlder() {
        let (shelf, folder) = emptyShelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        for number in 1...CreationShelf.most {
            shelf.keep(picture(), from: "https://example.test/\(number).png", madeAt: day(number))
        }
        shelf.settle()
        let full = shelf.newest().map(\.id)
        #expect(full.count == CreationShelf.most)

        shelf.keep(picture(), from: "https://example.test/older.png", madeAt: day(0))
        shelf.settle()
        #expect(shelf.newest().map(\.id) == full)

        shelf.keep(picture(), from: "https://example.test/newer.png", madeAt: day(40))
        shelf.settle()
        let after = shelf.newest().map(\.id)
        #expect(after.count == CreationShelf.most)
        #expect(Array(after.dropFirst()) == Array(full.dropLast()))
    }

    @Test func aPictureIsShelvedOnceAndSmall() throws {
        let (shelf, folder) = emptyShelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        shelf.keep(picture(width: 2048, height: 1536), from: "https://example.test/big.png", madeAt: day(1))
        shelf.keep(picture(width: 2048, height: 1536), from: "https://example.test/big.png", madeAt: day(2))
        shelf.settle()
        let kept = shelf.newest()
        #expect(kept.count == 1)
        let image = try #require(kept.first?.image)
        #expect(image.width == 640 && image.height == 480)
        #expect(kept.first?.id.contains("big") == false)
    }

    @Test func anEmptiedShelfHasNothingAndFillsAgain() {
        let (shelf, folder) = emptyShelf()
        defer { try? FileManager.default.removeItem(at: folder) }
        shelf.keep(picture(), from: "https://example.test/a.png", madeAt: day(1))
        shelf.removeAll()
        shelf.settle()
        #expect(shelf.newest().isEmpty)
        shelf.keep(picture(), from: "https://example.test/a.png", madeAt: day(1))
        shelf.settle()
        #expect(shelf.newest().count == 1)
    }
}
