import UIKit
import Vision

/// Finds faces on the device with Vision, to check a cast photo before any edit is spent on it and to keep faces in
/// frame when a panel is cut to its slot. Nothing leaves the device.
nonisolated enum PosterFaces {
    /// Face rectangles in the image's own pixels, origin top left, largest first.
    static func faces(in image: UIImage) async -> [CGRect] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let request = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation)
            do {
                try handler.perform([request])
            } catch {
                return []
            }
            let upright = orientation.isQuarterTurn ? CGSize(width: cgImage.height, height: cgImage.width) : CGSize(width: cgImage.width, height: cgImage.height)
            let rects = (request.results ?? []).map { observation -> CGRect in
                let box = observation.boundingBox
                return CGRect(x: box.minX * upright.width, y: (1 - box.maxY) * upright.height, width: box.width * upright.width, height: box.height * upright.height)
            }
            return rects.sorted { $0.width * $0.height > $1.width * $1.height }
        }.value
    }
}

private extension CGImagePropertyOrientation {
    nonisolated init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }

    nonisolated var isQuarterTurn: Bool {
        switch self {
        case .left, .right, .leftMirrored, .rightMirrored: return true
        default: return false
        }
    }
}
