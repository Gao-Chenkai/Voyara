import Foundation
import Combine
import Security

protocol SecretStore {
    func read(account: String) throws -> String?
    func write(_ value: String, account: String) throws
    func delete(account: String) throws
}

enum SecretStoreError: LocalizedError, Equatable {
    case unexpectedStatus(OSStatus)
    case invalidValue

    var errorDescription: String? {
        switch self {
        case let .unexpectedStatus(status):
            return String(localized: "Secure storage failed (status \(status)).")
        case .invalidValue:
            return String(localized: "The stored secret is invalid.")
        }
    }
}

struct KeychainSecretStore: SecretStore {
    let service: String

    init(service: String = Bundle.main.bundleIdentifier ?? "space.chenkai.Voyara") {
        self.service = service
    }

    func read(account: String) throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SecretStoreError.unexpectedStatus(status) }
        guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            throw SecretStoreError.invalidValue
        }
        return value
    }

    func write(_ value: String, account: String) throws {
        guard !value.isEmpty else { throw SecretStoreError.invalidValue }
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var insertQuery = query
            insertQuery[kSecValueData as String] = data
            let insertStatus = SecItemAdd(insertQuery as CFDictionary, nil)
            guard insertStatus == errSecSuccess else { throw SecretStoreError.unexpectedStatus(insertStatus) }
        } else if updateStatus != errSecSuccess {
            throw SecretStoreError.unexpectedStatus(updateStatus)
        }
    }

    func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SecretStoreError.unexpectedStatus(status)
        }
    }
}

struct InMemorySecretStore: SecretStore {
    private let storage: Storage

    init() {
        storage = Storage()
    }

    func read(account: String) throws -> String? {
        storage.values[account]
    }

    func write(_ value: String, account: String) throws {
        storage.values[account] = value
    }

    func delete(account: String) throws {
        storage.values[account] = nil
    }

    private final class Storage {
        var values: [String: String] = [:]
    }
}

struct BYOKProviderSettings: Codable, Hashable, Sendable {
    var baseURL: String
    var model: String

    static let `default` = BYOKProviderSettings(
        baseURL: "https://api.openai.com/v1",
        model: "gpt-4o-mini"
    )
}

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
        try? secretStore.read(account: Self.keychainAccount)
    }

    func save(baseURL: String, model: String, apiKey: String) throws {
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
        try secretStore.delete(account: Self.keychainAccount)
        isConfigured = false
    }

    func makeService(session: URLSession = .shared) -> OpenAICompatibleTravelPlanningService? {
        guard let apiKey, !apiKey.isEmpty, isConfigured else { return nil }
        return OpenAICompatibleTravelPlanningService(
            settings: settings,
            apiKey: apiKey,
            session: session
        )
    }

    private static func validatedBaseURL(_ value: String) throws -> String {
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

struct OpenAICompatibleTravelPlanningService: TravelPlanningService {
    let settings: BYOKProviderSettings
    let apiKey: String
    let session: URLSession

    init(settings: BYOKProviderSettings, apiKey: String, session: URLSession = .shared) {
        self.settings = settings
        self.apiKey = apiKey
        self.session = session
    }

    func generatePlan(request: TravelPlanningRequest) async throws -> ItineraryDraft {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let requestData = try encoder.encode(request)
        let content = try await complete(
            system: Self.generationSystemPrompt,
            user: String(decoding: requestData, as: UTF8.self)
        )
        return try Self.decodePlan(content)
    }

    func optimizeDay(request: DayOptimizationRequest) async throws -> DayOptimizationDraft {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let requestData = try encoder.encode(request)
        let content = try await complete(
            system: Self.optimizationSystemPrompt,
            user: String(decoding: requestData, as: UTF8.self)
        )
        return try Self.decodeOptimization(content)
    }

    func estimateBudget(request: BudgetEstimateRequest) async throws -> BudgetEstimateDraft {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let requestData = try encoder.encode(request)
        let content = try await complete(
            system: Self.budgetSystemPrompt,
            user: String(decoding: requestData, as: UTF8.self)
        )
        return try Self.decodeBudget(content)
    }

    func testConnection() async throws {
        _ = try await complete(
            system: "You are a connectivity check. Reply with the single word OK.",
            user: "OK"
        )
    }

    private func complete(system: String, user: String) async throws -> String {
        let endpoint = try Self.chatCompletionsURL(baseURL: settings.baseURL)
        let messages = [
            OpenAIChatMessage(role: "system", content: system),
            OpenAIChatMessage(role: "user", content: user)
        ]
        do {
            return try await send(endpoint: endpoint, messages: messages, includeJSONFormat: true)
        } catch let error as OpenAICompatibleError where error.isResponseFormatRejected {
            return try await send(endpoint: endpoint, messages: messages, includeJSONFormat: false)
        }
    }

    private func send(endpoint: URL, messages: [OpenAIChatMessage], includeJSONFormat: Bool) async throws -> String {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(
            OpenAIChatRequest(
                model: settings.model,
                messages: messages,
                temperature: 0.2,
                responseFormat: includeJSONFormat ? OpenAIResponseFormat(type: "json_object") : nil
            )
        )

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw OpenAICompatibleError.invalidResponse }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(decoding: data.prefix(600), as: UTF8.self)
            throw OpenAICompatibleError.httpStatus(httpResponse.statusCode, message: message, responseFormatRequested: includeJSONFormat)
        }
        let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content, !content.isEmpty else {
            throw OpenAICompatibleError.emptyContent
        }
        return content
    }

    private static func chatCompletionsURL(baseURL: String) throws -> URL {
        guard let base = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) else {
            throw BYOKConfigurationError.invalidBaseURL
        }
        return base.appendingPathComponent("chat/completions")
    }

    private static func decodePlan(_ content: String) throws -> ItineraryDraft {
        let payload: OpenAIPlanPayload = try decodeJSON(content)
        let suggestions = payload.suggestions.compactMap { $0.toSuggestion() }
        guard !suggestions.isEmpty else { throw OpenAICompatibleError.invalidStructuredResponse }
        return ItineraryDraft(id: UUID(), summary: payload.summary ?? String(localized: "Generated by your BYOK provider."), suggestions: suggestions)
    }

    private static func decodeOptimization(_ content: String) throws -> DayOptimizationDraft {
        let payload: OpenAIOptimizationPayload = try decodeJSON(content)
        let changes = payload.changes.compactMap { $0.toChange() }
        return DayOptimizationDraft(id: UUID(), summary: payload.summary ?? String(localized: "The provider suggested a small adjustment."), changes: changes)
    }

    private static func decodeBudget(_ content: String) throws -> BudgetEstimateDraft {
        let payload: OpenAIBudgetPayload = try decodeJSON(content)
        let activityEstimates = payload.activityEstimates.compactMap { estimate -> ActivityBudgetEstimate? in
            guard let itemID = UUID(uuidString: estimate.itemId), estimate.amountMinorUnits >= 0 else { return nil }
            return ActivityBudgetEstimate(
                id: UUID(),
                itemID: itemID,
                amountMinorUnits: min(100_000_000, estimate.amountMinorUnits),
                rationale: estimate.rationale ?? String(localized: "AI estimate for this activity.")
            )
        }
        let hotelEstimates = payload.hotelEstimates.compactMap { estimate -> HotelBudgetEstimate? in
            guard let hotelID = UUID(uuidString: estimate.hotelId), estimate.amountMinorUnits >= 0 else { return nil }
            return HotelBudgetEstimate(
                id: UUID(),
                hotelID: hotelID,
                amountMinorUnits: min(100_000_000, estimate.amountMinorUnits),
                rationale: estimate.rationale ?? String(localized: "AI estimate for this hotel stay.")
            )
        }
        let dailyEstimates = payload.dailyEstimates.compactMap { estimate -> DailyBudgetEstimate? in
            let title = estimate.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, estimate.amountMinorUnits >= 0 else { return nil }
            return DailyBudgetEstimate(
                id: UUID(),
                dayIndex: max(0, estimate.dayIndex),
                category: BudgetCategory(rawValue: estimate.category ?? "other") ?? .other,
                title: title,
                amountMinorUnits: min(100_000_000, estimate.amountMinorUnits),
                rationale: estimate.rationale ?? String(localized: "AI estimate for this day.")
            )
        }
        guard !activityEstimates.isEmpty || !hotelEstimates.isEmpty || !dailyEstimates.isEmpty else {
            throw OpenAICompatibleError.invalidStructuredResponse
        }
        return BudgetEstimateDraft(
            id: UUID(),
            summary: payload.summary ?? String(localized: "The provider estimated the unpriced parts of this trip."),
            activityEstimates: activityEstimates,
            hotelEstimates: hotelEstimates,
            dailyEstimates: dailyEstimates
        )
    }

    private static func decodeJSON<T: Decodable>(_ content: String) throws -> T {
        let cleaned = content
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate: String
        if let first = cleaned.firstIndex(of: "{"), let last = cleaned.lastIndex(of: "}"), first <= last {
            candidate = String(cleaned[first...last])
        } else {
            candidate = cleaned
        }
        guard let data = candidate.data(using: .utf8) else { throw OpenAICompatibleError.invalidStructuredResponse }
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            return try decoder.decode(T.self, from: data)
        } catch {
            throw OpenAICompatibleError.invalidStructuredResponse
        }
    }

    private static let generationSystemPrompt = """
    You are Voyara's travel planning engine. Return only a JSON object, never Markdown.
    The JSON shape is {"summary": string, "suggestions": [{"day_index": integer, "title": string, "search_query": string, "scheduled_minute": integer|null, "duration_minutes": integer, "category": "landmark"|"food"|"culture"|"nature"|"shopping"|"stay"|"other", "estimated_cost_minor_units": integer|null, "transport_mode": "walking"|"automobile"|"transit", "notes": string}]}.
    Cover every requested local day (day_index is zero-based and must be within day_count). Make every suggested place unique across the entire response and do not reuse a place listed in existing_items. Make search_query specific enough for Apple MapKit. Never invent coordinates or map identifiers. Keep the plan realistic and concise.
    """

    private static let optimizationSystemPrompt = """
    You are Voyara's travel itinerary optimizer. Return only a JSON object, never Markdown.
    The JSON shape is {"summary": string, "changes": [{"kind": "add"|"update"|"move"|"remove", "target_item_id": string|null, "day_index": integer, "detail": string, "suggestion": object|null}]}.
    A suggestion object uses day_index, title, search_query, scheduled_minute, duration_minutes, category, estimated_cost_minor_units, transport_mode and notes. Suggest only changes that improve pacing. Consider all_trip_items and never add or move an activity to a place already used on another day. Keep target_item_id unchanged for update, move and remove operations. Never invent coordinates or map identifiers.
    """

    private static let budgetSystemPrompt = """
    You are Voyara's travel budget engine. Return only a JSON object, never Markdown.
    The JSON shape is {"summary": string, "activity_estimates": [{"item_id": string, "amount_minor_units": integer, "rationale": string}], "hotel_estimates": [{"hotel_id": string, "amount_minor_units": integer, "rationale": string}], "daily_estimates": [{"day_index": integer, "category": "food"|"transport"|"tickets"|"other", "title": string, "amount_minor_units": integer, "rationale": string}]}.
    Amounts are integer minor currency units. Estimate only activities and hotels whose current cost is null; never overwrite a user-entered cost. Add realistic daily allowances for food, transport, tickets or other costs not represented by saved activities. Hotel estimates are for the entire stay, not per night. Keep day_index within the supplied days and keep all amounts non-negative.
    """
}

private struct OpenAIChatRequest: Encodable {
    var model: String
    var messages: [OpenAIChatMessage]
    var temperature: Double
    var responseFormat: OpenAIResponseFormat?

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature
        case responseFormat = "response_format"
    }
}

private struct OpenAIChatMessage: Codable {
    var role: String
    var content: String
}

private struct OpenAIResponseFormat: Encodable {
    var type: String
}

private struct OpenAIChatResponse: Decodable {
    struct Choice: Decodable {
        var message: OpenAIChatMessage
    }
    var choices: [Choice]
}

private struct OpenAIPlanPayload: Decodable {
    var summary: String?
    var suggestions: [OpenAIActivitySuggestion]
}

private struct OpenAIActivitySuggestion: Decodable {
    var dayIndex: Int
    var title: String
    var searchQuery: String
    var scheduledMinute: Int?
    var durationMinutes: Int?
    var category: String?
    var estimatedCostMinorUnits: Int64?
    var transportMode: String?
    var notes: String?

    func toSuggestion() -> ActivitySuggestion? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, !trimmedQuery.isEmpty else { return nil }
        return ActivitySuggestion(
            dayIndex: max(0, dayIndex),
            title: trimmedTitle,
            searchQuery: trimmedQuery,
            scheduledMinute: scheduledMinute.map { min(1439, max(0, $0)) },
            durationMinutes: min(720, max(15, durationMinutes ?? 60)),
            category: ActivityCategory(rawValue: category ?? "other") ?? .other,
            estimatedCostMinorUnits: estimatedCostMinorUnits.map { max(0, $0) },
            transportMode: TransportMode(rawValue: transportMode ?? "walking") ?? .walking,
            notes: notes ?? ""
        )
    }
}

private struct OpenAIOptimizationPayload: Decodable {
    var summary: String?
    var changes: [OpenAIChange]
}

private struct OpenAIBudgetPayload: Decodable {
    var summary: String?
    var activityEstimates: [OpenAIActivityBudgetEstimate]
    var hotelEstimates: [OpenAIHotelBudgetEstimate]
    var dailyEstimates: [OpenAIDailyBudgetEstimate]

    enum CodingKeys: String, CodingKey {
        case summary
        case activityEstimates
        case hotelEstimates
        case dailyEstimates
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        activityEstimates = try container.decodeIfPresent([OpenAIActivityBudgetEstimate].self, forKey: .activityEstimates) ?? []
        hotelEstimates = try container.decodeIfPresent([OpenAIHotelBudgetEstimate].self, forKey: .hotelEstimates) ?? []
        dailyEstimates = try container.decodeIfPresent([OpenAIDailyBudgetEstimate].self, forKey: .dailyEstimates) ?? []
    }
}

private struct OpenAIActivityBudgetEstimate: Decodable {
    var itemId: String
    var amountMinorUnits: Int64
    var rationale: String?
}

private struct OpenAIHotelBudgetEstimate: Decodable {
    var hotelId: String
    var amountMinorUnits: Int64
    var rationale: String?
}

private struct OpenAIDailyBudgetEstimate: Decodable {
    var dayIndex: Int
    var category: String?
    var title: String
    var amountMinorUnits: Int64
    var rationale: String?
}

private struct OpenAIChange: Decodable {
    var kind: DraftChangeKind
    var targetItemId: String?
    var dayIndex: Int
    var detail: String?
    var suggestion: OpenAIActivitySuggestion?

    func toChange() -> DraftChange? {
        return DraftChange(
            id: UUID(),
            kind: kind,
            targetItemID: targetItemId.flatMap(UUID.init(uuidString:)),
            dayIndex: max(0, dayIndex),
            suggestion: suggestion?.toSuggestion(),
            detail: detail ?? String(localized: "Suggested itinerary change.")
        )
    }
}

enum OpenAICompatibleError: LocalizedError, Equatable {
    case invalidResponse
    case emptyContent
    case invalidStructuredResponse
    case httpStatus(Int, message: String, responseFormatRequested: Bool)

    var isResponseFormatRejected: Bool {
        if case let .httpStatus(status, message, responseFormatRequested) = self {
            let lowercased = message.lowercased()
            return responseFormatRequested && status == 400 && (lowercased.contains("response_format") || lowercased.contains("json_object"))
        }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return String(localized: "The AI provider returned an invalid response.")
        case .emptyContent: return String(localized: "The AI provider returned no content.")
        case .invalidStructuredResponse: return String(localized: "The AI provider response was not valid Voyara JSON.")
        case let .httpStatus(status, _, _): return String(localized: "The AI provider returned HTTP status \(status). Check your endpoint, model and key.")
        }
    }
}
