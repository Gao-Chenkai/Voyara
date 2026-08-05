import Foundation

/// URLSession-based BYOK client. Domain requests are encoded as the user
/// message, while the provider receives a small system prompt describing the
/// exact JSON contract expected by the decoder below.
struct OpenAICompatibleTravelPlanningService: TravelPlanningService {
    // Settings and key are captured when the service is created. A new service
    // is built after BYOK changes, so requests cannot silently use stale config.
    let settings: BYOKProviderSettings
    let apiKey: String
    let session: URLSession

    init(settings: BYOKProviderSettings, apiKey: String, session: URLSession = .shared) {
        self.settings = settings
        self.apiKey = apiKey
        self.session = session
    }

    func generatePlan(request: TravelPlanningRequest) async throws -> ItineraryDraft {
        // Snake-case encoding matches the provider contract (`day_count`,
        // `existing_items`) without changing Swift's domain naming.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let requestData = try encoder.encode(request)
        // Sending the encoded domain request as user content makes the system
        // prompt stable and leaves provider-specific transport outside Domain.
        let content = try await complete(
            system: Self.generationSystemPrompt,
            user: String(decoding: requestData, as: UTF8.self)
        )
        return try Self.decodePlan(content)
    }

    func optimizeDay(request: DayOptimizationRequest) async throws -> DayOptimizationDraft {
        // The full-trip snapshot is encoded here so a day optimizer can avoid
        // creating duplicates on another day.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let requestData = try encoder.encode(request)
        // The all-trip context is intentionally included in the serialized user
        // message; selecting one day must not weaken duplicate protection.
        let content = try await complete(
            system: Self.optimizationSystemPrompt,
            user: String(decoding: requestData, as: UTF8.self)
        )
        return try Self.decodeOptimization(content)
    }

    func estimateBudget(request: BudgetEstimateRequest) async throws -> BudgetEstimateDraft {
        // Budget requests omit no persisted costs; the prompt tells the model
        // to estimate only values that are still nil.
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        let requestData = try encoder.encode(request)
        // Budget values remain integer minor units across the network boundary.
        let content = try await complete(
            system: Self.budgetSystemPrompt,
            user: String(decoding: requestData, as: UTF8.self)
        )
        return try Self.decodeBudget(content)
    }

    func testConnection() async throws {
        // Use the same chat endpoint and auth path as real operations, but keep
        // the payload free of trip data.
        _ = try await complete(
            system: "You are a connectivity check. Reply with the single word OK.",
            user: "OK"
        )
    }

    private func complete(system: String, user: String) async throws -> String {
        // Some OpenAI-compatible servers do not implement response_format.
        // Retry only for the specific 400 shape that indicates that limitation.
        let endpoint = try Self.chatCompletionsURL(baseURL: settings.baseURL)
        let messages = [
            OpenAIChatMessage(role: "system", content: system),
            OpenAIChatMessage(role: "user", content: user)
        ]
        do {
            // Prefer structured output when supported because it reduces JSON
            // repair ambiguity in the decoder.
            return try await send(endpoint: endpoint, messages: messages, includeJSONFormat: true)
        } catch let error as OpenAICompatibleError where error.isResponseFormatRejected {
            return try await send(endpoint: endpoint, messages: messages, includeJSONFormat: false)
        }
    }

    private func send(endpoint: URL, messages: [OpenAIChatMessage], includeJSONFormat: Bool) async throws -> String {
        // Keep the request construction in one place so all three operations
        // share authentication, temperature, and response validation.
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
        // Read only a bounded error prefix; provider responses can contain
        // arbitrary content and must never echo the Authorization header.
        guard let httpResponse = response as? HTTPURLResponse else { throw OpenAICompatibleError.invalidResponse }
        guard (200..<300).contains(httpResponse.statusCode) else {
            // Bound diagnostics to avoid placing an entire provider response in
            // app state or logs.
            let message = String(decoding: data.prefix(600), as: UTF8.self)
            throw OpenAICompatibleError.httpStatus(httpResponse.statusCode, message: message, responseFormatRequested: includeJSONFormat)
        }
        let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
        // A successful HTTP status is not enough; the assistant content is the
        // actual contract consumed by the planning decoders.
        guard let content = decoded.choices.first?.message.content, !content.isEmpty else {
            throw OpenAICompatibleError.emptyContent
        }
        return content
    }

    private static func chatCompletionsURL(baseURL: String) throws -> URL {
        // The settings value is the provider root (`.../v1`); append the one
        // endpoint used by OpenAI-compatible chat APIs.
        guard let base = URL(string: baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))) else {
            throw BYOKConfigurationError.invalidBaseURL
        }
        return base.appendingPathComponent("chat/completions")
    }

    private static func decodePlan(_ content: String) throws -> ItineraryDraft {
        // Resolve/duplicate-checking happens later in AIDraftViewModel; this
        // stage only converts syntactically valid provider JSON.
        let payload: OpenAIPlanPayload = try decodeJSON(content)
        let suggestions = payload.suggestions.compactMap { $0.toSuggestion() }
        // An empty suggestion list is not actionable, even if the JSON shape is
        // technically valid.
        guard !suggestions.isEmpty else { throw OpenAICompatibleError.invalidStructuredResponse }
        return ItineraryDraft(id: UUID(), summary: payload.summary ?? String(localized: "Generated by your BYOK provider."), suggestions: suggestions)
    }

    private static func decodeOptimization(_ content: String) throws -> DayOptimizationDraft {
        // A response may contain zero valid changes, which still yields a
        // reviewable summary rather than mutating the trip.
        let payload: OpenAIOptimizationPayload = try decodeJSON(content)
        let changes = payload.changes.compactMap { $0.toChange() }
        return DayOptimizationDraft(id: UUID(), summary: payload.summary ?? String(localized: "The provider suggested a small adjustment."), changes: changes)
    }

    private static func decodeBudget(_ content: String) throws -> BudgetEstimateDraft {
        // Invalid IDs, negative amounts, and blank titles are dropped so only
        // safe estimates reach the confirmation sheet.
        let payload: OpenAIBudgetPayload = try decodeJSON(content)
        let activityEstimates = payload.activityEstimates.compactMap { estimate -> ActivityBudgetEstimate? in
            // IDs must map to local records and amounts are capped to prevent a
            // malformed response from overflowing the budget UI.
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
        // Be tolerant of providers that wrap JSON in Markdown fences or a short
        // explanatory sentence, while still decoding one bounded JSON object.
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
        // Decode only the extracted object; prose before/after it is ignored,
        // but malformed or non-UTF8 content still fails closed.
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
