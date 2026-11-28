import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Pixie

struct PickedPhotoTests {
    /// A JPEG of `width` by `height` stored pixels carrying an EXIF orientation, as a camera writes it.
    private func photoFile(width: Int, height: Int, orientation: CGImagePropertyOrientation) throws -> URL {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("picked-\(UUID().uuidString).jpg")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(image.cgImage), [kCGImagePropertyOrientation: orientation.rawValue] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    @Test func aCameraFileIsReadDownToWorkingSizeAndUpright() throws {
        let url = try photoFile(width: 4032, height: 3024, orientation: .right)
        defer { try? FileManager.default.removeItem(at: url) }
        let photo = try #require(PickedPhoto.downsampled(url))
        let pixels = CGSize(width: photo.size.width * photo.scale, height: photo.size.height * photo.scale)
        #expect(pixels.height == PickedPhoto.maxLongEdge)
        #expect(pixels.width == 1536)
        #expect(photo.imageOrientation == .up)
    }

    @Test func aSmallFileKeepsItsSize() throws {
        let url = try photoFile(width: 800, height: 600, orientation: .up)
        defer { try? FileManager.default.removeItem(at: url) }
        let photo = try #require(PickedPhoto.downsampled(url))
        #expect(photo.size.width * photo.scale == 800 && photo.size.height * photo.scale == 600)
    }

    @Test func aLargeImageIsRedrawnOnceAndAFittingOneIsLeftAlone() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let large = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 4000), format: format).image { _ in }
        let fitted = PickedPhoto.fitted(large)
        #expect(fitted.size.height * fitted.scale == PickedPhoto.maxLongEdge)
        #expect(fitted.size.width * fitted.scale == 1536)
        let small = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 900), format: format).image { _ in }
        #expect(PickedPhoto.fitted(small) === small)
    }

    @Test func aFileThatIsNoImageGivesNothing() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("picked-\(UUID().uuidString).jpg")
        try Data("not a picture".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(PickedPhoto.downsampled(url) == nil)
    }
}
