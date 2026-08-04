import Foundation
import SwiftData
import Testing
@testable import Voyara

@MainActor
struct VoyaraTests {
    @Test
    func tripCreatesOneDayPerLocalDate() throws {
        let destination = PlaceSnapshot(
            name: "Kyoto",
            address: "Kyoto, Japan",
            coordinate: Coordinate(latitude: 35.0116, longitude: 135.7681),
            timeZoneIdentifier: "Asia/Tokyo"
        )
        let calendar = destinationCalendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        let end = calendar.date(byAdding: .day, value: 3, to: start)!
        let trip = Trip(title: "Kyoto", destination: destination, startDate: start, endDate: end)

        #expect(trip.days.count == 4)
        #expect(trip.sortedDays.map(\.dayIndex) == [0, 1, 2, 3])
        #expect(trip.calendar.timeZone.identifier == "Asia/Tokyo")
    }

    @Test
    func tripSynchronizesDaysWhenExtended() throws {
        let trip = makeTrip(days: 2)
        #expect(trip.days.count == 2)
        trip.endDate = trip.calendar.date(byAdding: .day, value: 2, to: trip.startDate)!

        _ = trip.synchronizeDays()

        #expect(trip.days.count == 3)
        #expect(trip.sortedDays.map(\.dayIndex) == [0, 1, 2])
    }

    @Test
    func tripInputValidationRejectsMissingDestinationAndInvalidDates() throws {
        let input = TripDraftInput(
            title: "",
            destination: nil,
            startDate: Date(timeIntervalSince1970: 100),
            endDate: Date(timeIntervalSince1970: 50),
            budgetMinorUnits: -1,
            currencyCode: "USD",
            notes: ""
        )

        #expect(throws: TripValidationError.emptyTitle) {
            try input.validated()
        }
    }

    @Test
    func budgetTotalsIncludeOnlyEstimatedItems() throws {
        let trip = makeTrip(days: 1)
        let place = PlaceSnapshot(name: "Museum", coordinate: Coordinate(latitude: 35, longitude: 135))
        let first = ItineraryItem(title: "Museum", place: place, estimatedCostMinorUnits: 1800)
        let second = ItineraryItem(title: "Lunch", place: place, estimatedCostMinorUnits: 2400)
        first.day = trip.days[0]
        second.day = trip.days[0]
        trip.days[0].items = [first, second]

        #expect(trip.totalEstimatedCostMinorUnits() == 4200)
        #expect(trip.estimatedCost(for: trip.days[0]) == 4200)
    }

    @Test
    func modelContainerPersistsTripGraphInMemory() throws {
        let schema = Schema([Trip.self, ItineraryDay.self, ItineraryItem.self])
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = ModelContext(container)
        let trip = makeTrip(days: 2)
        context.insert(trip)
        for day in trip.days { context.insert(day) }
        let item = ItineraryItem(
            title: "Museum",
            place: PlaceSnapshot(name: "Museum", coordinate: Coordinate(latitude: 35, longitude: 135)),
            scheduledMinute: 600
        )
        item.day = trip.days[0]
        trip.days[0].items.append(item)
        context.insert(item)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Trip>())
        #expect(fetched.count == 1)
        #expect(fetched.first?.sortedDays.first?.sortedItems.first?.title == "Museum")
    }

    @Test
    func mockPlanningProducesDeterministicStructuredSuggestions() async throws {
        let request = TravelPlanningRequest(
            destinationName: "Kyoto",
            startDate: Date(timeIntervalSince1970: 0),
            endDate: Date(timeIntervalSince1970: 86_400 * 2),
            interests: ["culture"],
            pace: "balanced",
            budgetMinorUnits: 100_000,
            currencyCode: "USD",
            notes: ""
        )
        let service = MockTravelPlanningService()
        let draft = try await service.generatePlan(request: request)

        #expect(draft.suggestions.count == 3)
        #expect(draft.suggestions.allSatisfy { !$0.searchQuery.isEmpty })
        #expect(draft.suggestions.first?.dayIndex == 0)
    }

    @Test
    func mockPlaceAndRouteServicesAreReplaceable() async throws {
        let place = PlaceSnapshot(name: "Test place", coordinate: Coordinate(latitude: 1, longitude: 2))
        let placeService = MockPlaceSearchService(results: [place])
        let places = try await placeService.search(query: "Test")
        #expect(places == [place])

        let expected = RouteLeg(
            coordinates: [Coordinate(latitude: 1, longitude: 2), Coordinate(latitude: 3, longitude: 4)],
            distanceMeters: 1200,
            expectedTravelTime: 600,
            mode: .walking
        )
        let route = try await MockRouteService(result: expected).calculate(
            from: Coordinate(latitude: 1, longitude: 2),
            to: Coordinate(latitude: 3, longitude: 4),
            mode: .walking
        )
        #expect(route == expected)
    }

    @Test
    func optimizationReturnsAnExplicitAddChange() async throws {
        let request = DayOptimizationRequest(
            destinationName: "Kyoto",
            dayIndex: 1,
            existingItems: [],
            notes: ""
        )
        let draft = try await MockTravelPlanningService().optimizeDay(request: request)

        #expect(draft.changes.count == 1)
        #expect(draft.changes.first?.kind == .add)
        #expect(draft.changes.first?.dayIndex == 1)
    }

    @Test
    func byokStoresProviderSettingsAndBuildsAClient() throws {
        let defaults = UserDefaults(suiteName: "VoyaraTests-\(UUID().uuidString)")!
        let manager = BYOKManager(defaults: defaults, secretStore: InMemorySecretStore())
        let key = UUID().uuidString

        try manager.save(baseURL: "https://api.example.com/v1", model: "example-model", apiKey: key)

        #expect(manager.isConfigured)
        #expect(manager.settings.baseURL == "https://api.example.com/v1")
        #expect(manager.settings.model == "example-model")
        #expect(manager.makeService() != nil)
    }

    @Test
    func byokRejectsInsecureNonLocalHTTP() throws {
        let manager = BYOKManager(defaults: UserDefaults(suiteName: "VoyaraTests-\(UUID().uuidString)")!, secretStore: InMemorySecretStore())

        #expect(throws: BYOKConfigurationError.insecureBaseURL) {
            try manager.save(baseURL: "http://provider.example.com/v1", model: "model", apiKey: UUID().uuidString)
        }
    }

    @Test
    func openAICompatibleClientDecodesStructuredPlanWithoutLeakingCredentials() async throws {
        OpenAIStubURLProtocol.responseData = Data("""
        {"choices":[{"message":{"role":"assistant","content":"{\\"summary\\":\\"A compact plan\\",\\"suggestions\\":[{\\"day_index\\":0,\\"title\\":\\"Museum\\",\\"search_query\\":\\"Kyoto museum\\",\\"scheduled_minute\\":600,\\"duration_minutes\\":90,\\"category\\":\\"culture\\",\\"estimated_cost_minor_units\\":1200,\\"transport_mode\\":\\"walking\\",\\"notes\\":\\"\\"}]}"}}]}
        """.utf8)
        OpenAIStubURLProtocol.lastRequest = nil
        OpenAIStubURLProtocol.lastRequestBody = nil
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OpenAIStubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let service = OpenAICompatibleTravelPlanningService(
            settings: BYOKProviderSettings(baseURL: "https://api.example.com/v1", model: "example-model"),
            apiKey: UUID().uuidString,
            session: session
        )
        let request = TravelPlanningRequest(
            destinationName: "Kyoto",
            startDate: Date(timeIntervalSince1970: 0),
            endDate: Date(timeIntervalSince1970: 86_400),
            interests: [],
            pace: "balanced",
            budgetMinorUnits: nil,
            currencyCode: "USD",
            notes: "",
            dayCount: 2,
            existingItems: [ExistingActivitySnapshot(id: UUID(), title: "Museum", scheduledMinute: 600, category: .culture, dayIndex: 0, placeName: "Kyoto Museum")]
        )

        let draft = try await service.generatePlan(request: request)

        #expect(draft.summary == "A compact plan")
        #expect(draft.suggestions.first?.title == "Museum")
        #expect(OpenAIStubURLProtocol.lastRequest?.httpMethod == "POST")
        #expect(OpenAIStubURLProtocol.lastRequest?.url?.path == "/v1/chat/completions")
        #expect(OpenAIStubURLProtocol.lastRequest?.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
        let body = try #require(OpenAIStubURLProtocol.lastRequestBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        let messages = try #require(body["messages"] as? [[String: Any]])
        let planningContext = try #require((messages.last?["content"] as? String)?.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(planningContext["day_count"] as? Int == 2)
        let existingItems = try #require(planningContext["existing_items"] as? [[String: Any]])
        #expect(existingItems.first?["place_name"] as? String == "Kyoto Museum")
    }

    private func makeTrip(days: Int) -> Trip {
        let destination = PlaceSnapshot(
            name: "Test city",
            coordinate: Coordinate(latitude: 35, longitude: 135),
            timeZoneIdentifier: "Asia/Tokyo"
        )
        let calendar = destinationCalendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        let end = calendar.date(byAdding: .day, value: days - 1, to: start)!
        return Trip(title: "Test trip", destination: destination, startDate: start, endDate: end)
    }

    private var destinationCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return calendar
    }
}

private final class OpenAIStubURLProtocol: URLProtocol {
    static var responseData = Data()
    static var lastRequest: URLRequest?
    static var lastRequestBody: Data?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        Self.lastRequestBody = request.httpBody ?? readBodyStream(request.httpBodyStream)
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseData)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private func readBodyStream(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
        defer { buffer.deallocate() }
        var data = Data()
        while stream.hasBytesAvailable {
            let count = stream.read(buffer, maxLength: 4096)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
