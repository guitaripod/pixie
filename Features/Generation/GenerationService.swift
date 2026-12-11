import Foundation
import Combine
import MidgarCore
import PixiepocketCore
import UIKit

protocol GenerationServiceDelegate: AnyObject {
    func generationServiceDidStartGenerating(_ service: GenerationService)
    func generationService(_ service: GenerationService, didUpdateProgress progress: Float)
    func generationService(_ service: GenerationService, didGenerateImages images: [UIImage], urls: [String])
    func generationService(_ service: GenerationService, didFailWithError error: GenerationError)
    func generationServiceDidCancel(_ service: GenerationService)
}

enum GenerationError: LocalizedError {
    case insufficientCredits(required: Int, available: Int)
    case unauthorized
    case rateLimitExceeded
    case contentPolicyViolation
    case networkError
    case serverError(code: Int)
    case invalidImage
    case fileTooLarge
    case modelDeclined
    case unavailableInRegion
    case unknown(String)

    /// True for the refusal of Midgar's servers for the country the device connects from, which blames no one.
    var isUnavailableInRegion: Bool {
        if case .unavailableInRegion = self { return true }
        return false
    }

    /// What the failure reports as friction, or nil when it blames no one: a shortfall of edits opens the store
    /// instead, and a country without the hosted models never had a generation to lose.
    var fault: MidgarSignal.FaultCode? {
        switch self {
        case .insufficientCredits, .unavailableInRegion: nil
        case .unauthorized: .denied
        case .rateLimitExceeded: .quota
        case .contentPolicyViolation, .modelDeclined: .refused
        case .networkError: .offline
        case .serverError: .server
        case .invalidImage, .fileTooLarge: .unsupported
        case .unknown: .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .unavailableInRegion:
            return MidgarModelRegion.unavailableMessage
        case .insufficientCredits(let required, let available):
            return String(localized: "Not enough edits for this. Get more in the store.")
        case .unauthorized:
            return String(localized: "Session expired. Please sign in again.")
        case .rateLimitExceeded:
            return String(localized: "Too many requests. Please wait a moment and try again.")
        case .contentPolicyViolation:
            return String(localized: "Your prompt was blocked by content policy. Please try a different prompt.")
        case .networkError:
            return String(localized: "Network error. Please check your connection.")
        case .serverError(let code):
            return String(localized: "Server error (\(code)). Please try again later.")
        case .invalidImage:
            return String(localized: "Invalid image. Please select a different image.")
        case .fileTooLarge:
            return String(localized: "Image file too large. Maximum size is 50MB.")
        case .modelDeclined:
            return String(localized: "The model couldn't make this one. Try rewording it; its safety filter sometimes blocks photos of people. You weren't charged.")
        case .unknown(let message):
            return message
        }
    }
}

class GenerationService {
    
    weak var delegate: GenerationServiceDelegate?
    
    private let apiService: APIServiceProtocol
    private let imageCache: ImageCacheProtocol
    private let hapticManager: HapticManager
    
    private var currentTask: Task<Void, Never>?
    private let progressSubject = CurrentValueSubject<Float, Never>(0)
    let stateSubject = CurrentValueSubject<GenerationState, Never>(.idle)
    
    var progressPublisher: AnyPublisher<Float, Never> {
        progressSubject.eraseToAnyPublisher()
    }
    
    var statePublisher: AnyPublisher<GenerationState, Never> {
        stateSubject.eraseToAnyPublisher()
    }
    
    enum GenerationState {
        case idle
        case generating(prompt: String)
        case completed(images: [UIImage])
        case failed(error: GenerationError)
        case cancelled
        case backgrounded(taskId: String)
    }
    
    init(apiService: APIServiceProtocol,
         imageCache: ImageCacheProtocol = ImageCache.shared,
         hapticManager: HapticManager = .shared) {
        self.apiService = apiService
        self.imageCache = imageCache
        self.hapticManager = hapticManager
    }
    
    func generateImages(
        prompt: String,
        options: GenerationOptions,
        completion: @escaping (Result<[UIImage], GenerationError>) -> Void
    ) -> String? {
        print("🚀 GenerationService: generateImages called")
        print("🚀 GenerationService: Prompt: \(prompt)")
        
        cancel()
        
        print("🚀 GenerationService: Sending state = generating")
        stateSubject.send(.generating(prompt: prompt))
        delegate?.generationServiceDidStartGenerating(self)
        progressSubject.send(0.1)
        
        let shouldIncludeCompression = options.outputFormat != "png" && options.compression != nil
        
        let request = ImageGenerationRequest(
            prompt: prompt,
            model: options.model,
            n: options.quantity,
            size: options.size,
            quality: options.quality,
            background: options.background,
            moderation: options.moderation,
            outputCompression: shouldIncludeCompression ? options.compression : nil,
            outputFormat: options.outputFormat,
            partialImages: nil,
            stream: false,
            user: nil
        )

        let taskId = UUID().uuidString

        #if DEBUG
        if let fake = FakeGeneration.current {
            currentTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(fake.seconds))
                guard let self, !Task.isCancelled else { return }
                if fake.fails {
                    self.stateSubject.send(.failed(error: .networkError))
                    completion(.failure(.networkError))
                } else {
                    let images = [DemoMode.image(fake.nextImage())]
                    self.stateSubject.send(.completed(images: images))
                    completion(.success(images))
                }
            }
            return taskId
        }
        #endif

        currentTask = Task { [weak self] in
            guard let self = self else { return }
            
            do {
                print("🚀 GenerationService: Starting API call")
                progressSubject.send(0.3)
                delegate?.generationService(self, didUpdateProgress: 0.3)
                
                let response = try await apiService.generateImages(request)
                print("🚀 GenerationService: API response received")
                
                guard !Task.isCancelled else {
                    print("🚀 GenerationService: Task cancelled after API call")
                    self.handleCancellation()
                    completion(.failure(.unknown(String(localized: "Generation cancelled"))))
                    return
                }
                
                progressSubject.send(0.6)
                delegate?.generationService(self, didUpdateProgress: 0.6)
                
                print("🚀 GenerationService: Downloading \(response.data.count) images")
                let images = try await self.downloadImages(from: response.data)
                
                guard !Task.isCancelled else {
                    print("🚀 GenerationService: Task cancelled after download")
                    self.handleCancellation()
                    completion(.failure(.unknown(String(localized: "Generation cancelled"))))
                    return
                }
                
                print("🚀 GenerationService: Success - sending completed state")
                progressSubject.send(1.0)
                stateSubject.send(.completed(images: images))
                
                let urls = response.data.compactMap { $0.url }
                delegate?.generationService(self, didGenerateImages: images, urls: urls)
                hapticManager.impact(.success)
                
                completion(.success(images))
                
            } catch {
                print("🚀 GenerationService: Error occurred: \(error)")
                let generationError = Self.mapError(error)
                print("🚀 GenerationService: Mapped error: \(generationError)")
                Self.reportFailure(generationError)
                stateSubject.send(.failed(error: generationError))
                delegate?.generationService(self, didFailWithError: generationError)
                hapticManager.impact(.error)
                completion(.failure(generationError))
            }
        }
        
        return taskId
    }
    
    func editImage(
        imageUri: URL,
        prompt: String,
        options: EditOptions,
        completion: @escaping (Result<[UIImage], GenerationError>) -> Void
    ) -> String? {
        cancel()
        
        stateSubject.send(.generating(prompt: prompt))
        delegate?.generationServiceDidStartGenerating(self)
        progressSubject.send(0.1)
        
        let taskId = UUID().uuidString
        
        #if DEBUG
        if let fake = FakeGeneration.current {
            currentTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(fake.seconds))
                guard let self, !Task.isCancelled else { return }
                if fake.fails {
                    self.stateSubject.send(.failed(error: .networkError))
                    completion(.failure(.networkError))
                } else {
                    let images = [DemoMode.image(fake.nextImage())]
                    self.stateSubject.send(.completed(images: images))
                    completion(.success(images))
                }
            }
            return taskId
        }
        #endif

        currentTask = Task { [weak self] in
            guard let self = self else { return }
            
            do {
                let imageData = try await self.loadImageData(from: imageUri)
                let mimeType = ImageUploadPreparer.mimeType(forFileExtension: imageUri.pathExtension)
                let imageDataUrl = "data:\(mimeType);base64,\(imageData.base64EncodedString())"
                
                progressSubject.send(0.3)
                delegate?.generationService(self, didUpdateProgress: 0.3)
                
                let request = ImageEditRequest(
                    image: [imageDataUrl],
                    prompt: prompt,
                    mask: nil,
                    model: options.model,
                    n: options.variations,
                    size: options.size.value,
                    quality: options.quality.value,
                    background: options.background ?? "auto",
                    inputFidelity: options.fidelity.value,
                    outputFormat: options.outputFormat,
                    outputCompression: options.compression,
                    partialImages: 0,
                    stream: false,
                    user: nil
                )

                let response = try await apiService.editImage(request)
                
                guard !Task.isCancelled else {
                    self.handleCancellation()
                    completion(.failure(.unknown(String(localized: "Edit cancelled"))))
                    return
                }
                
                progressSubject.send(0.6)
                delegate?.generationService(self, didUpdateProgress: 0.6)
                
                let images = try await self.downloadImages(from: response.data)
                
                guard !Task.isCancelled else {
                    self.handleCancellation()
                    completion(.failure(.unknown(String(localized: "Edit cancelled"))))
                    return
                }
                
                progressSubject.send(1.0)
                stateSubject.send(.completed(images: images))
                
                let urls = response.data.compactMap { $0.url }
                delegate?.generationService(self, didGenerateImages: images, urls: urls)
                hapticManager.impact(.success)
                
                completion(.success(images))
                
            } catch {
                let generationError = Self.mapError(error)
                Self.reportFailure(generationError)
                stateSubject.send(.failed(error: generationError))
                delegate?.generationService(self, didFailWithError: generationError)
                hapticManager.impact(.error)
                completion(.failure(generationError))
            }
        }
        
        return taskId
    }
    
    func cancel() {
        print("🚫 GenerationService: cancel() called")
        currentTask?.cancel()
        currentTask = nil
        progressSubject.send(0)
        stateSubject.send(.cancelled)
        delegate?.generationServiceDidCancel(self)
    }
    
    private func downloadImages(from imageData: [ImageData]) async throws -> [UIImage] {
        var images: [UIImage] = []
        
        for (index, data) in imageData.enumerated() {
            if let urlString = data.url {
                if let cachedImage = imageCache.image(for: urlString) {
                    images.append(cachedImage)
                } else {
                    let imageData = try await apiService.downloadImage(from: urlString)
                    guard let image = UIImage(data: imageData) else {
                        throw GenerationError.invalidImage
                    }
                    imageCache.setImage(image, for: urlString)
                    images.append(image)
                }
                if let made = images.last {
                    CreationShelf.shared.keep(made, from: urlString)
                }

                let progress = 0.6 + (0.4 * Float(index + 1) / Float(imageData.count))
                progressSubject.send(progress)
                delegate?.generationService(self, didUpdateProgress: progress)
            }
        }
        
        return images
    }
    
    private func loadImageData(from url: URL) async throws -> Data {
        if url.scheme?.hasPrefix("http") == true {
            return try await ImageDownloadClient.shared.data(from: url)
        } else {
            return try Data(contentsOf: url)
        }
    }
    
    private func handleCancellation() {
        stateSubject.send(.cancelled)
        delegate?.generationServiceDidCancel(self)
        progressSubject.send(0)
    }
    
    /// Writes a failed generation or edit to the log as friction, which also holds the rating prompt back for an hour.
    /// A request the person cancelled and a failure that blames no one are left out.
    private static func reportFailure(_ error: GenerationError) {
        guard !Task.isCancelled, let fault = error.fault else { return }
        MidgarLog.failure(.ai, fault, "generation failed: \(error.localizedDescription)", category: .generation)
    }

    static func mapError(_ error: Error) -> GenerationError {
        if let networkError = error as? NetworkError {
            switch networkError {
            case .unauthorized:
                return .unauthorized
            case .forbidden:
                return .contentPolicyViolation
            case .tooManyRequests:
                return .rateLimitExceeded
            case .insufficientCredits:
                return .insufficientCredits(required: 0, available: 0)
            case .serverError(let message):
                if message.contains("insufficient_credits") {
                    return .insufficientCredits(required: 0, available: 0)
                } else if message.contains("content_policy_violation") {
                    return .contentPolicyViolation
                }
                return .unknown(message)
            case .httpError(let code, _):
                return .serverError(code: code)
            case .noConnection:
                return .networkError
            case .modelDeclined:
                return .modelDeclined
            case .unavailableInRegion:
                return .unavailableInRegion
            case .invalidResponse:
                return .unknown(String(localized: "Invalid response from server"))
            default:
                return .unknown(error.localizedDescription)
            }
        }
        
        return .unknown(error.localizedDescription)
    }
}

#if DEBUG
/// `PX_FAKE_GENERATION=<seconds>[,fail][,<art>...]` answers a text generation or an edit with a demo image after
/// that long, cycling the named demo art in order (`art01` by default), or with a network error after
/// `<seconds>,fail`, so the result path can be run without a server.
struct FakeGeneration {
    let seconds: Double
    let fails: Bool
    let art: [String]
    private let served = Served()

    static var current: FakeGeneration? {
        guard let raw = ProcessInfo.processInfo.environment["PX_FAKE_GENERATION"] else { return nil }
        let parts = raw.split(separator: ",").map(String.init)
        guard let seconds = parts.first.flatMap({ Double($0) }) else { return nil }
        let rest = parts.dropFirst()
        let art = rest.filter { $0 != "fail" }
        return FakeGeneration(seconds: seconds, fails: rest.contains("fail"), art: art.isEmpty ? ["art01"] : art)
    }

    func nextImage() -> String {
        served.next(from: art)
    }

    private final class Served {
        private var index = 0

        func next(from names: [String]) -> String {
            defer { index += 1 }
            return names[index % names.count]
        }
    }
}
#endif
