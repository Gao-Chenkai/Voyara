import Foundation

/// Deterministic offline provider used by default and by tests. Its short delay
/// preserves the loading-state path without making the app depend on a key.
struct MockTravelPlanningService: TravelPlanningService {
    // The mock deliberately returns ordinary domain drafts, exercising the same
    // MapKit resolution and confirmation gates as the BYOK provider.
    func generatePlan(request: TravelPlanningRequest) async throws -> ItineraryDraft {
        // Simulate provider latency and honor task cancellation like the real
        // URLSession implementation does.
        try await Task.sleep(nanoseconds: 180_000_000)
        try Task.checkCancellation()

        let destination = request.destinationName
        // Use the request's destination text only to form searchable queries;
        // the mock never invents coordinates.
        // Keep the demo compact while still exercising multiple days and
        // category/cost rendering in the review sheet.
        let suggestions = [
            ActivitySuggestion(
                dayIndex: 0,
                title: String(localized: "Historic center walk"),
                searchQuery: "\(destination) historic center",
                scheduledMinute: 9 * 60,
                durationMinutes: 120,
                category: .landmark,
                notes: String(localized: "Start gently and orient yourself in the city.")
            ),
            ActivitySuggestion(
                dayIndex: 0,
                title: String(localized: "Local lunch"),
                searchQuery: "\(destination) local restaurant",
                scheduledMinute: 12 * 60 + 30,
                durationMinutes: 90,
                category: .food,
                estimatedCostMinorUnits: 2400,
                notes: String(localized: "Leave room for a relaxed meal.")
            ),
            ActivitySuggestion(
                dayIndex: min(1, max(0, dateDayCount(start: request.startDate, end: request.endDate) - 1)),
                title: String(localized: "Museum afternoon"),
                searchQuery: "\(destination) museum",
                scheduledMinute: 14 * 60,
                durationMinutes: 150,
                category: .culture,
                estimatedCostMinorUnits: 1800
            )
        ]

        // Returning a value rather than mutating the trip makes demo behavior
        // safe to cancel or discard from the review sheet.
        return ItineraryDraft(
            id: UUID(),
            summary: String(localized: "A balanced first draft with landmarks, local food and culture."),
            suggestions: suggestions
        )
    }

    func optimizeDay(request: DayOptimizationRequest) async throws -> DayOptimizationDraft {
        // A small additive change demonstrates the same preview/apply flow as a
        // remote provider without mutating the model directly.
        try await Task.sleep(nanoseconds: 160_000_000)
        try Task.checkCancellation()

        let suggestion = ActivitySuggestion(
            dayIndex: request.dayIndex,
            title: String(localized: "A nearby coffee pause"),
            searchQuery: "\(request.destinationName) cafe",
            scheduledMinute: 16 * 60 + 30,
            durationMinutes: 45,
            category: .food,
            estimatedCostMinorUnits: 800,
            notes: String(localized: "A short reset keeps the afternoon flexible.")
        )
        let change = DraftChange(
            id: UUID(),
            kind: .add,
            targetItemID: nil,
            dayIndex: request.dayIndex,
            suggestion: suggestion,
            detail: String(localized: "Add a short break after the current afternoon activities.")
        )
        return DayOptimizationDraft(
            id: UUID(),
            summary: String(localized: "One small change keeps this day comfortable and flexible."),
            changes: [change]
        )
    }

    func estimateBudget(request: BudgetEstimateRequest) async throws -> BudgetEstimateDraft {
        // Only unpriced activities and hotels receive item estimates; daily
        // allowances intentionally remain additive suggestions.
        try await Task.sleep(nanoseconds: 180_000_000)
        try Task.checkCancellation()

        let activityEstimates = request.days
            // Existing costs are authoritative and are filtered at the source.
            .flatMap(\.activities)
            .filter { $0.estimatedCostMinorUnits == nil }
            .map { activity in
                ActivityBudgetEstimate(
                    id: UUID(),
                    itemID: activity.id,
                    amountMinorUnits: activity.category == .food ? 2400 : 1800,
                    rationale: String(localized: "A realistic allowance for this activity.")
                )
            }
        let hotelEstimates = request.hotels
            .filter { $0.estimatedCostMinorUnits == nil && $0.nights > 0 }
            .map { hotel in
                HotelBudgetEstimate(
                    id: UUID(),
                    hotelID: hotel.id,
                    amountMinorUnits: Int64(hotel.nights) * 12_000,
                    rationale: String(localized: "A mid-range nightly estimate for this stay.")
                )
            }
        let dailyEstimates = request.days.map { day in
            // A small daily allowance demonstrates additive estimates even when
            // every saved activity already has a price.
            DailyBudgetEstimate(
                id: UUID(),
                dayIndex: day.dayIndex,
                category: .transport,
                title: String(localized: "Local transport and small extras"),
                amountMinorUnits: 1_500,
                rationale: String(localized: "A flexible daily allowance outside the saved activities.")
            )
        }

        return BudgetEstimateDraft(
            id: UUID(),
            summary: String(localized: "A conservative estimate for unpriced activities, stays and everyday travel."),
            activityEstimates: activityEstimates,
            hotelEstimates: hotelEstimates,
            dailyEstimates: dailyEstimates
        )
    }

    private func dateDayCount(start: Date, end: Date) -> Int {
        max(1, Calendar.current.dateComponents([.day], from: start, to: end).day.map { $0 + 1 } ?? 1)
    }
}

/// In-memory search implementation for previews and unit tests.
struct MockPlaceSearchService: PlaceSearching {
    var results: [PlaceSnapshot]

    func search(query: String, around region: SearchRegion? = nil) async throws -> [PlaceSnapshot] {
        results.filter { result in
            query.isEmpty || result.name.localizedCaseInsensitiveContains(query) || result.address.localizedCaseInsensitiveContains(query)
        }
    }
}

/// Fixed route result for deterministic map and route-view tests.
struct MockRouteService: RouteCalculating {
    var result: RouteLeg

    func calculate(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> RouteLeg {
        result
    }
}
