import AVFoundation
import CoreImage
import UIKit

/// Turns a finished poster into a vertical video for Reels, TikTok and Stories: each panel cuts in over a blurred
/// copy of itself with a slow push, then the whole poster lands with a flash, then a short end card. Made on the
/// device; nothing is sent anywhere.
nonisolated enum PosterReel {
    static let size = CGSize(width: 1080, height: 1920)
    static let fps: Int32 = 30
    static let panelSeconds = 1.15
    static let posterSeconds = 2.8
    static let endSeconds = 1.3

    enum ReelError: LocalizedError {
        case writerFailed(String)

        var errorDescription: String? {
            String(localized: "The video could not be made. Please try again.")
        }
    }

    private struct Scene {
        let backdrop: UIImage
        let card: UIImage
        let seconds: Double
        let flash: Bool
        let fromLeft: Bool
    }

    static func duration(panels: Int) -> Double {
        Double(panels) * panelSeconds + posterSeconds + endSeconds
    }

    /// Writes the video and returns its file, reporting progress from 0 to 1 along the way.
    static func export(poster: UIImage, panels: [UIImage], faces: [[CGRect]], progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            try write(poster: poster, panels: panels, faces: faces, progress: progress)
        }.value
    }

    private static func write(poster: UIImage, panels: [UIImage], faces: [[CGRect]], progress: @Sendable (Double) -> Void) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("PosterReels", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("PixiePocket-Poster.mp4")

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height)
        ])
        writer.add(input)
        guard writer.startWriting() else { throw ReelError.writerFailed(writer.error?.localizedDescription ?? "start") }
        writer.startSession(atSourceTime: .zero)

        let scenes = makeScenes(poster: poster, panels: panels, faces: faces)
        let endCard = makeEndCard()
        let totalFrames = Int((scenes.reduce(0) { $0 + $1.seconds } + endSeconds) * Double(fps))
        var frame = 0
        for (index, scene) in scenes.enumerated() {
            let count = Int(scene.seconds * Double(fps))
            for local in 0..<count {
                let t = Double(local) / Double(max(1, count - 1))
                try append(frame: frame, adaptor: adaptor, input: input) { context in
                    draw(scene, t: t, seconds: scene.seconds, isLast: index == scenes.count - 1, in: context)
                }
                frame += 1
                progress(Double(frame) / Double(totalFrames))
            }
        }
        let endCount = Int(endSeconds * Double(fps))
        for local in 0..<endCount {
            let t = Double(local) / Double(max(1, endCount - 1))
            try append(frame: frame, adaptor: adaptor, input: input) { context in
                context.setFillColor(UIColor.black.cgColor)
                context.fill(CGRect(origin: .zero, size: size))
                endCard.draw(at: .zero, blendMode: .normal, alpha: CGFloat(min(1, t * 3)))
            }
            frame += 1
            progress(Double(frame) / Double(totalFrames))
        }
        input.markAsFinished()
        let semaphore = DispatchSemaphore(value: 0)
        writer.finishWriting { semaphore.signal() }
        semaphore.wait()
        guard writer.status == .completed else { throw ReelError.writerFailed(writer.error?.localizedDescription ?? "finish") }
        return url
    }

    private static func makeScenes(poster: UIImage, panels: [UIImage], faces: [[CGRect]]) -> [Scene] {
        var scenes: [Scene] = []
        for (index, panel) in panels.enumerated() {
            let panelFaces = faces.indices.contains(index) ? faces[index] : []
            let cardWidth = size.width * 0.9
            let aspect = panel.size.width / max(1, panel.size.height)
            let cardHeight = min(size.height * 0.78, cardWidth / max(aspect, 0.6))
            let card = PosterRenderer.renderPanel(panel, faces: panelFaces, size: CGSize(width: cardWidth, height: cardHeight.rounded()))
            scenes.append(Scene(backdrop: blurredBackdrop(panel), card: card, seconds: panelSeconds, flash: false, fromLeft: index % 2 == 0))
        }
        let posterWidth = size.width * 0.94
        let posterHeight = posterWidth * poster.size.height / max(1, poster.size.width)
        let fittedHeight = min(posterHeight, size.height * 0.94)
        let fittedWidth = fittedHeight * poster.size.width / max(1, poster.size.height)
        let card = UIGraphicsImageRenderer(size: CGSize(width: fittedWidth.rounded(), height: fittedHeight.rounded()), format: opaqueFormat()).image { _ in
            poster.draw(in: CGRect(x: 0, y: 0, width: fittedWidth.rounded(), height: fittedHeight.rounded()))
        }
        scenes.append(Scene(backdrop: blurredBackdrop(poster), card: card, seconds: posterSeconds, flash: true, fromLeft: false))
        return scenes
    }

    private static func draw(_ scene: Scene, t: Double, seconds: Double, isLast: Bool, in context: CGContext) {
        scene.backdrop.draw(in: CGRect(origin: .zero, size: size))
        let entrance = min(1, t * seconds / 0.28)
        let eased = 1 - pow(1 - entrance, 3)
        let push = scene.flash ? 1.12 - 0.12 * eased : 1.0 + 0.07 * t
        let slide = scene.flash ? 0 : (1 - eased) * size.width * (scene.fromLeft ? -0.35 : 0.35)
        let cardSize = CGSize(width: scene.card.size.width * push, height: scene.card.size.height * push)
        let rect = CGRect(x: (size.width - cardSize.width) / 2 + slide, y: (size.height - cardSize.height) / 2, width: cardSize.width, height: cardSize.height)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 18), blur: 40, color: UIColor(white: 0, alpha: 0.6).cgColor)
        scene.card.draw(in: rect, blendMode: .normal, alpha: CGFloat(min(1, eased * 1.4)))
        context.restoreGState()
        if scene.flash {
            let flash = max(0, 1 - t * seconds / 0.22)
            if flash > 0 {
                context.setFillColor(UIColor(white: 1, alpha: CGFloat(flash * 0.85)).cgColor)
                context.fill(CGRect(origin: .zero, size: size))
            }
        }
        if !scene.flash, t > 0.9 {
            context.setFillColor(UIColor(white: 0, alpha: CGFloat((t - 0.9) * 4)).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    private static func append(frame: Int, adaptor: AVAssetWriterInputPixelBufferAdaptor, input: AVAssetWriterInput, draw: (CGContext) -> Void) throws {
        while !input.isReadyForMoreMediaData {
            Thread.sleep(forTimeInterval: 0.005)
        }
        guard let pool = adaptor.pixelBufferPool else { throw ReelError.writerFailed("pool") }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        guard let buffer else { throw ReelError.writerFailed("buffer") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            throw ReelError.writerFailed("context")
        }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        draw(context)
        UIGraphicsPopContext()
        let time = CMTime(value: CMTimeValue(frame), timescale: fps)
        guard adaptor.append(buffer, withPresentationTime: time) else { throw ReelError.writerFailed("append \(frame)") }
    }

    /// The image blurred and darkened to fill the frame behind its card.
    private static func blurredBackdrop(_ image: UIImage) -> UIImage {
        let small = UIGraphicsImageRenderer(size: CGSize(width: 270, height: 480), format: opaqueFormat()).image { _ in
            let aspect = image.size.width / max(1, image.size.height)
            let height: CGFloat = 480
            let width = max(270, height * aspect)
            image.draw(in: CGRect(x: (270 - width) / 2, y: 0, width: width, height: height))
        }
        let context = CIContext()
        guard let input = CIImage(image: small),
              let blurred = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputImageKey: input.clampedToExtent(), kCIInputRadiusKey: 18])?.outputImage,
              let cgImage = context.createCGImage(blurred.cropped(to: input.extent), from: input.extent) else { return small }
        return UIGraphicsImageRenderer(size: size, format: opaqueFormat()).image { renderer in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: size))
            renderer.cgContext.setFillColor(UIColor(white: 0, alpha: 0.45).cgColor)
            renderer.cgContext.fill(CGRect(origin: .zero, size: size))
        }
    }

    private static func makeEndCard() -> UIImage {
        UIGraphicsImageRenderer(size: size, format: opaqueFormat()).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.black.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .center
            let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 40, weight: .semibold), .foregroundColor: UIColor(white: 1, alpha: 0.7), .paragraphStyle: paragraph, .kern: 6]
            let big: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 96, weight: .heavy), .foregroundColor: UIColor.white, .paragraphStyle: paragraph]
            NSAttributedString(string: String(localized: "Made with").uppercased(), attributes: small).draw(in: CGRect(x: 0, y: size.height / 2 - 120, width: size.width, height: 60))
            NSAttributedString(string: "PixiePocket", attributes: big).draw(in: CGRect(x: 0, y: size.height / 2 - 50, width: size.width, height: 120))
            let colors = [UIColor(hex: 0x6C47FF), UIColor(hex: 0xB04BFF), UIColor(hex: 0xFF6FA3)].map(\.cgColor) as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                context.saveGState()
                context.clip(to: CGRect(x: size.width / 2 - 160, y: size.height / 2 + 100, width: 320, height: 10))
                context.drawLinearGradient(gradient, start: CGPoint(x: size.width / 2 - 160, y: 0), end: CGPoint(x: size.width / 2 + 160, y: 0), options: [])
                context.restoreGState()
            }
        }
    }

    private static func opaqueFormat() -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return format
    }
}
