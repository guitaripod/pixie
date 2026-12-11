import MidgarCore
import PixiepocketCore
import UIKit

/// Draws a poster's missing panels one after another: mako runs one edit per person at a time, and each panel is a
/// standard edit paid like any other, from Plus or the Pixie Week first and then the balance.
@MainActor
final class PosterShoot {
    enum Event {
        case started(slot: Int)
        case finished(slot: Int, panel: PosterPanel, image: UIImage, faces: [CGRect])
        case declined(slot: Int)
        case failed(GenerationError)
        case completed(declined: [Int])
    }

    var onEvent: ((Event) -> Void)?
    private(set) var isRunning = false
    private let api: any APIServiceProtocol
    private var task: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    init(api: any APIServiceProtocol = APIService.shared) {
        self.api = api
    }

    /// Draws `slots` of `project` with the cast's photos, reporting each panel as it lands.
    func start(project: PosterProject, cast: [UIImage], slots: [Int]) {
        cancel()
        let payloads = cast.compactMap(Self.payload)
        guard payloads.count == project.cast.photoCount else {
            onEvent?(.failed(.invalidImage))
            return
        }
        isRunning = true
        beginBackgroundTime()
        task = Task { [weak self] in
            var declined: [Int] = []
            for slot in slots {
                guard let self, !Task.isCancelled else { return }
                self.onEvent?(.started(slot: slot))
                switch await self.shoot(slot: slot, of: project, payloads: payloads) {
                case .success(let landed):
                    self.onEvent?(.finished(slot: slot, panel: landed.panel, image: landed.image, faces: landed.faces))
                    Task { await CreditBalanceStore.shared.refresh() }
                case .failure(.modelDeclined):
                    declined.append(slot)
                    Self.reportFailure(.modelDeclined, of: slot)
                    self.onEvent?(.declined(slot: slot))
                case .failure(let error):
                    guard !Task.isCancelled else { return }
                    self.finish()
                    Self.reportFailure(error, of: slot)
                    self.onEvent?(.failed(error))
                    Task { await CreditBalanceStore.shared.refresh() }
                    return
                }
            }
            guard let self, !Task.isCancelled else { return }
            self.finish()
            self.onEvent?(.completed(declined: declined))
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        finish()
    }

    private func finish() {
        isRunning = false
        endBackgroundTime()
    }

    /// Writes a panel that could not be painted to the log as friction, which also holds the rating prompt back for an
    /// hour. A shortfall of edits opens the store instead and is left out.
    private static func reportFailure(_ error: GenerationError, of slot: Int) {
        guard let fault = error.fault else { return }
        MidgarLog.failure(.ai, fault, "poster panel \(slot) failed: \(error.localizedDescription)", category: .poster)
    }

    private struct Landed {
        let panel: PosterPanel
        let image: UIImage
        let faces: [CGRect]
    }

    /// One panel, asked a second time when the model declines it, since its filter often lets the same request
    /// through on another try and nothing is charged for a decline.
    private func shoot(slot: Int, of project: PosterProject, payloads: [String]) async -> Result<Landed, GenerationError> {
        guard project.sceneIDs.indices.contains(slot), let scene = PosterScene.scene(id: project.sceneIDs[slot]),
              project.layout.shapes.indices.contains(slot) else { return .failure(.invalidImage) }
        let shape = project.layout.shapes[slot]
        let request = ImageEditRequest(
            image: payloads,
            prompt: PosterPrompt.compose(scene: scene.prompt, cast: project.cast, shape: shape),
            mask: nil,
            model: ImageModel.standard.value,
            n: 1,
            size: shape.requestSize,
            quality: "auto",
            background: "auto",
            inputFidelity: "high",
            outputFormat: "png",
            outputCompression: nil,
            partialImages: 0,
            stream: false,
            user: nil
        )
        MidgarLog.info("Poster panel \(slot) \(scene.id) \(shape.rawValue) for \(project.cast.rawValue)", category: .poster)
        var lastError = GenerationError.modelDeclined
        for attempt in 1...2 {
            do {
                let response = try await api.editImage(request)
                let data = try await imageData(from: response)
                guard let image = UIImage(data: data) else { throw GenerationError.invalidImage }
                let file = try PosterLibrary.shared.storePanel(data, for: project, slot: slot)
                let faces = await PosterFaces.faces(in: image)
                return .success(Landed(panel: PosterPanel(slot: slot, sceneID: scene.id, file: file, shape: shape), image: image, faces: faces))
            } catch {
                lastError = (error as? GenerationError) ?? GenerationService.mapError(error)
                MidgarLog.error("Poster panel \(slot) attempt \(attempt) failed: \(lastError.localizedDescription)", category: .poster)
                guard case .modelDeclined = lastError, !Task.isCancelled else { break }
            }
        }
        return .failure(lastError)
    }

    private func imageData(from response: ImageResponse) async throws -> Data {
        guard let first = response.data.first else { throw GenerationError.modelDeclined }
        if let url = first.url {
            return try await api.downloadImage(from: url)
        }
        if let base64 = first.b64Json, let data = Data(base64Encoded: base64) {
            return data
        }
        throw GenerationError.invalidImage
    }

    /// A cast photo as the data URL an edit carries: upright, at most 1536 pixels on its longest side, as JPEG.
    nonisolated static func payload(_ image: UIImage) -> String? {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let longEdge = max(pixels.width, pixels.height)
        guard longEdge > 0 else { return nil }
        let factor = min(1, 1536 / longEdge)
        let target = CGSize(width: (pixels.width * factor).rounded(), height: (pixels.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let upright = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        guard let jpeg = upright.jpegData(compressionQuality: 0.88) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }

    private func beginBackgroundTime() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "poster") { [weak self] in
            self?.endBackgroundTime()
        }
    }

    private func endBackgroundTime() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
