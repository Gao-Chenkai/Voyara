import Foundation

/// Search dependency injected into forms and AI place resolution.
protocol PlaceSearching: Sendable {
    // `around` is optional because destination search is global while activity
    // and hotel search is intentionally destination-scoped.
    func search(query: String, around region: SearchRegion?) async throws -> [PlaceSnapshot]
}

/// Route dependency injected into the map view model.
protocol RouteCalculating: Sendable {
    // Coordinates are value types, allowing a fake route service in tests.
    func calculate(from: Coordinate, to: Coordinate, mode: TransportMode) async throws -> RouteLeg
}

/// Provider boundary shared by deterministic mock and BYOK implementations.
protocol TravelPlanningService: Sendable {
    // All provider operations return drafts and never receive ModelContext.
    func generatePlan(request: TravelPlanningRequest) async throws -> ItineraryDraft
    func optimizeDay(request: DayOptimizationRequest) async throws -> DayOptimizationDraft
    func estimateBudget(request: BudgetEstimateRequest) async throws -> BudgetEstimateDraft
}
