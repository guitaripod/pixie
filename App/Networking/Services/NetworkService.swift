import Foundation
import MidgarCore
import PixiepocketCore

enum NetworkError: LocalizedError {
    case invalidURL
    case noData
    case decodingError(Error)
    case serverError(String)
    case httpError(Int, String)
    case unauthorized
    case insufficientCredits
    case forbidden
    case tooManyRequests
    case noConnection
    case invalidResponse
    case modelDeclined
    case notFound
    case unavailableInRegion
    var errorDescription: String? {
        switch self {
        case .unavailableInRegion:
            return MidgarModelRegion.unavailableMessage
        case .invalidURL:
            return String(localized: "Invalid URL")
        case .noData:
            return String(localized: "No data received")
        case .decodingError(let error):
            return String(localized: "Decoding error: \(error.localizedDescription)")
        case .serverError(let message):
            return message
        case .httpError(let statusCode, let message):
            return String(localized: "HTTP \(statusCode): \(message)")
        case .unauthorized:
            return String(localized: "Authentication failed: Your API key may be invalid")
        case .insufficientCredits:
            return String(localized: "Not enough edits")
        case .forbidden:
            return String(localized: "Access forbidden")
        case .tooManyRequests:
            return String(localized: "Too many requests")
        case .noConnection:
            return String(localized: "No internet connection")
        case .invalidResponse:
            return String(localized: "Invalid response from server")
        case .modelDeclined:
            return String(localized: "The model declined to make this image.")
        case .notFound:
            return HTTPURLResponse.localizedString(forStatusCode: 404)
        }
    }
}

protocol NetworkServiceProtocol {
    func get<T: Decodable>(_ endpoint: String, type: T.Type) async throws -> T
    func post<T: Decodable, U: Encodable>(_ endpoint: String, body: U, type: T.Type) async throws -> T
    func put<T: Decodable, U: Encodable>(_ endpoint: String, body: U, type: T.Type) async throws -> T
    func delete(_ endpoint: String) async throws
    func downloadData(from url: URL) async throws -> Data
}

class NetworkService: NetworkServiceProtocol {
    private let session: URLSession
    private let baseURL: String
    private let gatewayHeaders: @Sendable () async -> [String: String]
    private var apiKey: String?
    private let urlCache: URLCache

    /// - Parameters:
    ///   - baseURL: mako behind the Midgar gateway, which is where every route of this client lives.
    ///   - gatewayHeaders: Extra headers asked for again on each request, such as the Midgar ID's `X-Midgar-Token`.
    ///     A call never waits on or fails for them.
    init(
        baseURL: String = PixieMidgar.intelligenceURL.absoluteString,
        gatewayHeaders: @escaping @Sendable () async -> [String: String] = { [:] }
    ) {
        self.gatewayHeaders = gatewayHeaders
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 300
        
        let memoryCapacity = 100 * 1024 * 1024
        let diskCapacity = 500 * 1024 * 1024
        self.urlCache = URLCache(memoryCapacity: memoryCapacity, diskCapacity: diskCapacity, diskPath: nil)
        
        configuration.urlCache = urlCache
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        
        URLCache.shared.memoryCapacity = memoryCapacity
        URLCache.shared.diskCapacity = diskCapacity
        
        self.session = URLSession(configuration: configuration)
        self.baseURL = baseURL
    }
    func setAPIKey(_ key: String?) {
        self.apiKey = key
    }
    
    func clearCache() async {
        urlCache.removeAllCachedResponses()
        urlCache.diskCapacity = 0
        urlCache.memoryCapacity = 0
        try? await Task.sleep(for: .milliseconds(100))
        urlCache.diskCapacity = 500 * 1024 * 1024 // 500 MB
        urlCache.memoryCapacity = 100 * 1024 * 1024 // 100 MB
    }
    private func createRequest(for endpoint: String, method: String = "GET") async throws -> URLRequest {
        guard let url = URL(string: "\(baseURL)\(endpoint)") else {
            throw NetworkError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(PixieMidgar.appID, forHTTPHeaderField: "X-App-ID")
        for (name, value) in await gatewayHeaders() {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let apiKey = apiKey {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
    func get<T: Decodable>(_ endpoint: String, type: T.Type) async throws -> T {
        let request = try await createRequest(for: endpoint, method: "GET")
        return try await performRequest(request, type: type)
    }
    func post<T: Decodable, U: Encodable>(_ endpoint: String, body: U, type: T.Type) async throws -> T {
        var request = try await createRequest(for: endpoint, method: "POST")
        request.httpBody = try JSONEncoder().encode(body)
        return try await performRequest(request, type: type)
    }
    func put<T: Decodable, U: Encodable>(_ endpoint: String, body: U, type: T.Type) async throws -> T {
        var request = try await createRequest(for: endpoint, method: "PUT")
        request.httpBody = try JSONEncoder().encode(body)
        return try await performRequest(request, type: type)
    }
    func delete(_ endpoint: String) async throws {
        let request = try await createRequest(for: endpoint, method: "DELETE")
        _ = try await performRequest(request, type: EmptyResponse.self)
    }
    func downloadData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.noData
        }
        
        guard httpResponse.statusCode == 200 else {
            throw NetworkError.httpError(httpResponse.statusCode, String(localized: "Failed to download image"))
        }
        
        return data
    }
    /// Writes a refused request to `pixie.log` with mako's own words, so a failure the person sees can be traced to
    /// the server's reason (a 429 here was once two requests sharing a lock, and the log said nothing).
    private func logRefusal(of request: URLRequest, response: HTTPURLResponse, body: Data) {
        guard !(200...299).contains(response.statusCode) else { return }
        let path = request.url?.path ?? "?"
        let reason = String(decoding: body.prefix(300), as: UTF8.self)
        MidgarLog.notice("HTTP \(response.statusCode) on \(request.httpMethod ?? "GET") \(path): \(reason)", category: .generation)
    }

    private func performRequest<T: Decodable>(_ request: URLRequest, type: T.Type) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw NetworkError.noData
        }
        if MidgarModelRegion.shared.note(statusCode: httpResponse.statusCode) {
            throw NetworkError.unavailableInRegion
        }
        logRefusal(of: request, response: httpResponse, body: data)
        if httpResponse.statusCode == 401 {
            throw NetworkError.unauthorized
        }
        if httpResponse.statusCode == 402 {
            throw NetworkError.insufficientCredits
        }
        if httpResponse.statusCode == 403 {
            throw NetworkError.forbidden
        }
        if httpResponse.statusCode == 404 {
            throw NetworkError.notFound
        }
        if httpResponse.statusCode == 429 {
            throw NetworkError.tooManyRequests
        }
        guard 200...299 ~= httpResponse.statusCode else {
            if let errorResponse = try? JSONDecoder().decode(ErrorResponse.self, from: data) {
                switch errorResponse.error.code {
                case "insufficient_credits": throw NetworkError.insufficientCredits
                case "no_image": throw NetworkError.modelDeclined
                case "moderation_blocked": throw NetworkError.forbidden
                default: break
                }
                throw NetworkError.serverError(errorResponse.error.message)
            }
            throw NetworkError.httpError(httpResponse.statusCode, HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode))
        }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw NetworkError.decodingError(error)
        }
    }
}

private struct EmptyResponse: Codable {}