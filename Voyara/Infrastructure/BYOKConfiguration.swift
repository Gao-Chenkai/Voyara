import Combine
import Foundation

/// Non-secret provider settings. The API key itself never enters UserDefaults
/// and is kept behind the SecretStore abstraction.
struct BYOKProviderSettings: Codable, Hashable, Sendable {
    var baseURL: String
    var model: String

    static let `default` = BYOKProviderSettings(
        baseURL: "https://api.openai.com/v1",
        model: "gpt-4o-mini"
    )
}

/// User-facing configuration failures are kept separate from transport errors
/// so the settings form can correct input before making a network request.
enum BYOKConfigurationError: LocalizedError, Equatable {
    case missingAPIKey
    case missingModel
    case invalidBaseURL
    case insecureBaseURL

    var errorDescription: String? {
        switch self {
        case .missingAPIKey: return String(localized: "Enter an API key to activate BYOK.")
        case .missingModel: return String(localized: "Enter a model name.")
        case .invalidBaseURL: return String(localized: "Enter a valid OpenAI-compatible base URL.")
        case .insecureBaseURL: return String(localized: "Use HTTPS, or HTTP only for localhost providers.")
        }
    }
}

/// Owns the provider lifecycle: validate input, persist non-secret settings,
/// write the key to Keychain, and create a client only while configured.
final class BYOKManager: ObservableObject {
    static let keychainAccount = "voyara.openai-compatible.api-key"
    private static let settingsKey = "voyara.byok.provider-settings"

    @Published private(set) var settings: BYOKProviderSettings
    @Published private(set) var isConfigured = false

    private let defaults: UserDefaults
    private let secretStore: any SecretStore

    init(
        defaults: UserDefaults = .standard,
        secretStore: any SecretStore = KeychainSecretStore()
    ) {
        // Injected UserDefaults and SecretStore make the lifecycle testable
        // without reading or writing the user's real credentials.
        self.defaults = defaults
        self.secretStore = secretStore
        if let data = defaults.data(forKey: Self.settingsKey),
           let stored = try? JSONDecoder().decode(BYOKProviderSettings.self, from: data) {
            settings = stored
        } else {
            settings = .default
        }
        isConfigured = (try? secretStore.read(account: Self.keychainAccount))??.isEmpty == false
    }

    var apiKey: String? {
        // A read failure is treated as unavailable to the UI; the write path
        // still surfaces errors so configuration is never reported falsely.
        try? secretStore.read(account: Self.keychainAccount)
    }

    func save(baseURL: String, model: String, apiKey: String) throws {
        // Normalize and validate all fields before changing either storage
        // layer, preventing a partial provider configuration.
        let normalizedURL = try Self.validatedBaseURL(baseURL)
        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else { throw BYOKConfigurationError.missingModel }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw BYOKConfigurationError.missingAPIKey }

        let nextSettings = BYOKProviderSettings(baseURL: normalizedURL, model: trimmedModel)
        try secretStore.write(trimmedKey, account: Self.keychainAccount)
        if let data = try? JSONEncoder().encode(nextSettings) {
            defaults.set(data, forKey: Self.settingsKey)
        }
        settings = nextSettings
        isConfigured = true
    }

    func disconnect() throws {
        // Provider settings remain harmless metadata; removing the secret is
        // what makes subsequent requests fall back to the local mock service.
        try secretStore.delete(account: Self.keychainAccount)
        isConfigured = false
    }

    func makeService(session: URLSession = .shared) -> OpenAICompatibleTravelPlanningService? {
        // The caller receives nil instead of a half-configured network client.
        guard let apiKey, !apiKey.isEmpty, isConfigured else { return nil }
        return OpenAICompatibleTravelPlanningService(
            settings: settings,
            apiKey: apiKey,
            session: session
        )
    }

    private static func validatedBaseURL(_ value: String) throws -> String {
        // Only HTTPS is accepted remotely. Plain HTTP is limited to loopback so
        // a developer can use a local proxy without exposing an API key.
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host != nil,
              url.query == nil,
              url.fragment == nil else {
            throw BYOKConfigurationError.invalidBaseURL
        }
        if scheme == "http" {
            let host = url.host?.lowercased() ?? ""
            guard host == "localhost" || host == "127.0.0.1" || host == "::1" else {
                throw BYOKConfigurationError.insecureBaseURL
            }
        }
        return trimmed
    }
}
