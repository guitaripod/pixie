import Foundation
import AICreditsCore
import MidgarCore
import MidgarCredits

enum AccountDeletionError: LocalizedError {
    case notSignedIn
    case offline
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notSignedIn:
            return String(localized: "There is no account on this device to delete.")
        case .offline:
            return String(localized: "You're offline. Connect to the internet and try again; nothing was deleted.")
        case .server(let message):
            return String(localized: "Pixie couldn't delete your account: \(message). Nothing was deleted.")
        }
    }
}

/// The server half of deleting an account: removes the account at mako and everything it holds for it. With the wallet,
/// the key goes through `MidgarCredits.deleteLegacyAccount()`, which also erases this app's partition of the wallet for
/// a user already linked to it. Without the wallet (a host that reaches no Midgar service) the app's own request does
/// the same. A key mako no longer accepts counts as done.
struct ServerAccountDeletion {
    let credits: MidgarCredits?
    let networkService: NetworkServiceProtocol

    func run() async throws {
        do {
            if let credits {
                try await credits.deleteLegacyAccount()
            } else {
                try await networkService.delete("/v1/identity")
            }
        } catch let error as MidgarCreditsError {
            throw Self.deletionError(for: error)
        } catch let error as NetworkError {
            if case .unauthorized = error {
                MidgarLog.notice("Account deletion: key already invalid, wiping locally", category: .auth)
                return
            }
            throw AccountDeletionError.server(error.localizedDescription)
        } catch {
            throw AccountDeletionError.server(error.localizedDescription)
        }
    }

    private static func deletionError(for error: MidgarCreditsError) -> AccountDeletionError {
        error == .offline ? .offline : .server(error.localizedDescription)
    }
}

@MainActor
final class AccountDeletionService {
    static let shared = AccountDeletionService()

    private let networkService: NetworkServiceProtocol
    private let keychain: KeychainManagerProtocol
    private let authenticationService: AuthenticationServiceProtocol

    private init(container: AppContainer = .shared) {
        networkService = container.networkService
        keychain = container.keychainManager
        authenticationService = container.authenticationService
    }

    func deleteAccount() async throws {
        guard authenticationService.isAuthenticated else { throw AccountDeletionError.notSignedIn }
        guard NetworkMonitor.shared.isConnected else { throw AccountDeletionError.offline }

        try await ServerAccountDeletion(credits: PixieMidgar.shared.credits, networkService: networkService).run()

        await wipeLocalState()
        MidgarLog.info("Account deleted", category: .auth)
    }

    /// Returns the device to a first-launch state: no keys, no identity, no cached or shared
    /// images, no stored preferences, so the next launch bootstraps a brand-new account.
    private func wipeLocalState() async {
        for key in [KeychainKeys.authToken, KeychainKeys.refreshToken, KeychainKeys.userProfile, KeychainKeys.deviceCode, KeychainKeys.apiKey, KeychainKeys.authProvider] {
            try? keychain.delete(forKey: key)
        }
        ConfigurationManager.shared.apiKey = nil
        AppContainer.shared.updateNetworkServiceAPIKey()
        await AICreditsService.shared.signOut()
        try? await authenticationService.logout()

        await CacheManager.shared.clearCache()
        CacheManager.shared.clearImageCache()
        GalleryCache.shared.clearCache()
        PosterLibrary.shared.deleteAll()
        removeSharedContainerFiles()

        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
        UserDefaults.standard.synchronize()
    }

    private func removeSharedContainerFiles() {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: GenerationActivityFiles.appGroup),
              let entries = try? FileManager.default.contentsOfDirectory(at: container, includingPropertiesForKeys: nil) else { return }
        for entry in entries where entry.lastPathComponent != "Library" {
            try? FileManager.default.removeItem(at: entry)
        }
    }
}
