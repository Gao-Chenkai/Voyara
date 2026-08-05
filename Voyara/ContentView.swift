import SwiftData
import SwiftUI

/// Root navigation adapts to the horizontal size class while keeping the same
/// trip list and detail flow on iPhone and iPad.
struct ContentView: View {
    // Query ownership stays at the root so list/detail screens observe one
    // source of truth and deleted trips disappear without manual callbacks.
    @Query(sort: [SortDescriptor(\Trip.startDate)]) private var trips: [Trip]
    @Environment(\.voyaraServices) private var services
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var selectedTripID: UUID?
    @State private var showingCreateTrip = false
    @State private var showingSettings = false

    private var selectedTrip: Trip? {
        // SwiftData can remove the selected row; derive the detail safely from
        // the latest query instead of retaining a deleted object.
        guard let selectedTripID else { return nil }
        return trips.first { $0.id == selectedTripID }
    }

    var body: some View {
        // The split layout exposes selection; the stack layout pushes detail
        // from each row. Sheets remain owned by this app shell.
        Group {
            // Size-class branching changes navigation chrome, not the domain
            // flow or the services used by child screens.
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    TripListView(
                        trips: trips,
                        selection: $selectedTripID,
                        isSplitView: true,
                        onCreate: { showingCreateTrip = true },
                        onSettings: { showingSettings = true }
                    )
                } detail: {
                    if let selectedTrip {
                        TripDetailView(trip: selectedTrip)
                    } else {
                        ContentUnavailableView(
                            String(localized: "Choose a trip"),
                            systemImage: "map",
                            description: Text(String(localized: "Your itinerary and map will appear here."))
                        )
                    }
                }
            } else {
                NavigationStack {
                    TripListView(
                        trips: trips,
                        selection: .constant(nil),
                        isSplitView: false,
                        onCreate: { showingCreateTrip = true },
                        onSettings: { showingSettings = true }
                    )
                }
            }
        }
        .tint(.indigo)
        // Creation and settings are sibling sheets so each modal has one clear
        // dismissal path and does not nest inside trip detail.
        .sheet(isPresented: $showingCreateTrip) {
            CreateTripView(placeSearch: services.placeSearch)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView(manager: services.byokManager)
        }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [Trip.self, ItineraryDay.self, ItineraryItem.self, HotelStay.self], inMemory: true)
        .environment(\.voyaraServices, VoyaraServices())
}
