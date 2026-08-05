import Foundation

/// Minimal OpenAI-compatible wire envelope. Keeping this separate from domain
/// requests prevents provider-specific JSON keys from leaking into the model.
struct OpenAIChatRequest: Encodable {
    // Optional responseFormat is omitted entirely on fallback requests so
    // strict compatible servers receive the smallest accepted envelope.
    var model: String
    var messages: [OpenAIChatMessage]
    var temperature: Double
    var responseFormat: OpenAIResponseFormat?

    enum CodingKeys: String, CodingKey {
        case model, messages, temperature
        case responseFormat = "response_format"
    }
}

/// Chat message used for both the system contract and serialized user JSON.
struct OpenAIChatMessage: Codable {
    var role: String
    var content: String
}

/// Optional structured-output hint; some compatible providers reject it, so the
/// transport retries without this field when the response explains that issue.
struct OpenAIResponseFormat: Encodable {
    var type: String
}

/// Only the first assistant message is needed by the planner.
struct OpenAIChatResponse: Decodable {
    struct Choice: Decodable {
        var message: OpenAIChatMessage
    }
    var choices: [Choice]
}

/// Provider payload before it is normalized into ActivitySuggestion values.
struct OpenAIPlanPayload: Decodable {
    // Summary is optional because a useful change list can still be produced
    // when a provider omits editorial prose.
    var summary: String?
    var suggestions: [OpenAIActivitySuggestion]
}

struct OpenAIActivitySuggestion: Decodable {
    // Provider fields are permissive here; toSuggestion applies the app's
    // bounds and enum fallbacks before creating a domain value.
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
        // Clamp provider-controlled values before they reach the editor. This
        // protects time, duration, and money calculations from malformed JSON.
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

/// Raw optimization response; change validation happens during normalization.
struct OpenAIOptimizationPayload: Decodable {
    var summary: String?
    var changes: [OpenAIChange]
}

/// Budget fields are optional at the wire level because compatible providers
/// frequently omit an empty estimate category.
struct OpenAIBudgetPayload: Decodable {
    // The custom decoder is intentionally tolerant of missing estimate groups.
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
        // Missing arrays become empty arrays so a partial but valid provider
        // response can still be reviewed.
        let container = try decoder.container(keyedBy: CodingKeys.self)
        summary = try container.decodeIfPresent(String.self, forKey: .summary)
        activityEstimates = try container.decodeIfPresent([OpenAIActivityBudgetEstimate].self, forKey: .activityEstimates) ?? []
        hotelEstimates = try container.decodeIfPresent([OpenAIHotelBudgetEstimate].self, forKey: .hotelEstimates) ?? []
        dailyEstimates = try container.decodeIfPresent([OpenAIDailyBudgetEstimate].self, forKey: .dailyEstimates) ?? []
    }
}

struct OpenAIActivityBudgetEstimate: Decodable {
    var itemId: String
    var amountMinorUnits: Int64
    var rationale: String?
}

struct OpenAIHotelBudgetEstimate: Decodable {
    var hotelId: String
    var amountMinorUnits: Int64
    var rationale: String?
}

struct OpenAIDailyBudgetEstimate: Decodable {
    var dayIndex: Int
    var category: String?
    var title: String
    var amountMinorUnits: Int64
    var rationale: String?
}

/// Raw change whose string IDs are converted to UUIDs at the app boundary.
struct OpenAIChange: Decodable {
    var kind: DraftChangeKind
    var targetItemId: String?
    var dayIndex: Int
    var detail: String?
    var suggestion: OpenAIActivitySuggestion?

    func toChange() -> DraftChange? {
        // Unknown target IDs remain nil and are safely skipped by apply logic.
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

/// Transport and decoding errors intentionally avoid exposing API keys or full
/// provider bodies in localized UI messages.
enum OpenAICompatibleError: LocalizedError, Equatable {
    case invalidResponse
    case emptyContent
    case invalidStructuredResponse
    case httpStatus(Int, message: String, responseFormatRequested: Bool)

    var isResponseFormatRejected: Bool {
        // Retry only when both the status and message identify the optional JSON
        // format hint, never for a general authentication/server failure.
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
