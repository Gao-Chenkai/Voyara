import SwiftData
import SwiftUI

/// The detail workspace keeps itinerary, map, and budget views over the same
/// selected day and trip aggregate.
enum WorkspaceMode: String, CaseIterable, Identifiable {
    case itinerary
    case map
    case budget

    var id: String { rawValue }

    var title: String {
        switch self {
        case .itinerary: return String(localized: "Itinerary")
        case .map: return String(localized: "Map")
        case .budget: return String(localized: "Budget")
        }
    }
}

/// Trip workspace shell. Sheets perform mutations, while the selected mode
/// determines which read/edit surface occupies the main content area.
struct TripDetailView: View {
    // Environment supplies shared persistence/services; @StateObject owns only
    // this screen's selection and sheet presentation state.
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: TripDetailViewModel

    init(trip: Trip) {
        _viewModel = StateObject(wrappedValue: TripDetailViewModel(trip: trip))
    }

    private var trip: Trip { viewModel.trip }

    private var selectedDay: ItineraryDay? {
        // Keep the view tolerant of a day being removed by date synchronization.
        viewModel.selectedDay
    }

    var body: some View {
        // Header and hotel timeline stay visible while the lower workspace mode
        // changes, preserving orientation during itinerary editing.
        VStack(spacing: 0) {
            tripHeader
            hotelTimeline
            dayPicker
            Picker(String(localized: "View"), selection: $viewModel.mode) {
                // Picker selection is presentation state only; each destination
                // receives the same model objects and injected services.
                ForEach(WorkspaceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 10)

            Group {
                // Each mode is a focused projection over the same selected day;
                // switching modes does not create or copy itinerary data.
                switch viewModel.mode {
                case .itinerary:
                    if let selectedDay {
                        ItineraryListView(day: selectedDay, selectedItemID: $viewModel.selectedItemID, onEdit: { viewModel.editingItem = $0 })
                    }
                case .map:
                    if let selectedDay {
                        ItineraryMapView(
                            trip: trip,
                            day: selectedDay,
                            selectedItemID: $viewModel.selectedItemID,
                            routeService: services.routeService,
                            locationService: services.locationService
                        )
                    }
                case .budget:
                    BudgetSummaryView(trip: trip)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(trip.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Actions remain in one menu to keep the main workspace focused on
            // the selected day's content.
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        viewModel.showingAddActivity = true
                    } label: {
                        Label(String(localized: "Add place"), systemImage: "mappin.and.ellipse")
                    }
                    Button {
                        viewModel.showingAddHotel = true
                    } label: {
                        Label(String(localized: "Add hotel"), systemImage: "bed.double.fill")
                    }
                    Button {
                        viewModel.showingAI = true
                    } label: {
                        Label(
                            trip.days.allSatisfy { $0.items.isEmpty } ? String(localized: "Generate with AI") : String(localized: "Optimize this day"),
                            systemImage: "sparkles"
                        )
                    }
                    Divider()
                    Button {
                        viewModel.showingEditTrip = true
                    } label: {
                        Label(String(localized: "Edit trip"), systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        viewModel.deleteConfirmation = true
                    } label: {
                        Label(String(localized: "Delete trip"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("tripActionsButton")
            }
        }
        .onAppear {
            // SwiftData relationships may not be populated when the view is
            // initialized, so initial selection happens on appearance.
            viewModel.selectInitialDay()
        }
        .sheet(isPresented: $viewModel.showingAddActivity) {
            if let selectedDay {
                AddActivityView(day: selectedDay, trip: trip, placeSearch: services.placeSearch)
            }
        }
        .sheet(isPresented: $viewModel.showingAddHotel) {
            AddHotelView(trip: trip, placeSearch: services.placeSearch)
        }
        .sheet(isPresented: $viewModel.showingAI) {
            // The same sheet supports full generation for an empty trip and
            // targeted optimization once activities exist.
            if let selectedDay {
                AIDraftSheet(
                    trip: trip,
                    day: selectedDay,
                    generateFullPlan: viewModel.shouldGenerateFullPlan,
                    services: services
                )
            }
        }
        .sheet(item: $viewModel.editingItem) { item in
            ActivityEditorView(item: item)
        }
        .sheet(isPresented: $viewModel.showingEditTrip) {
            EditTripView(trip: trip)
        }
        .alert(String(localized: "Delete this trip?"), isPresented: $viewModel.deleteConfirmation) {
            Button(String(localized: "Delete"), role: .destructive) {
                do {
                    try viewModel.delete(using: modelContext)
                    dismiss()
                } catch {
                    viewModel.deleteConfirmation = false
                }
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "This removes the itinerary and budget from this device."))
        }
    }

    private var tripHeader: some View {
        // Header uses destination snapshot data and a computed day count, so it
        // remains correct after the trip date range changes.
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(trip.destinationName)
                    .font(.title2.weight(.bold))
                Text(trip.destinationAddress)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                // Day count is computed from destination-local dates and avoids
                // exposing raw timestamps in the header.
                Text(String(trip.dayCount))
                    .font(.title2.weight(.bold).monospacedDigit())
                Text(trip.dayCount == 1 ? String(localized: "day") : String(localized: "days"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var dayPicker: some View {
        // Width-aware metrics let the day strip remain readable for long trips;
        // the selected index is the single source of truth in the view model.
        GeometryReader { proxy in
            let metrics = DayTimelineMetrics(containerWidth: proxy.size.width, dayCount: trip.sortedDays.count)
            // The picker scrolls only when the minimum readable column width is
            // larger than the available container.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: metrics.spacing) {
                    // Day cards are buttons rather than NavigationLinks so the
                    // selected day remains shared by all workspace modes.
                    ForEach(trip.sortedDays) { day in
                        Button {
                            viewModel.select(dayIndex: day.dayIndex)
                        } label: {
                            VStack(spacing: 3) {
                                Text("D\(day.dayIndex + 1)")
                                    .font(.caption.weight(.bold))
                                Text(trip.date(for: day.dayIndex), format: .dateTime.month(.abbreviated).day())
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .foregroundStyle(day.dayIndex == viewModel.selectedDayIndex ? .white : .primary)
                            .background(day.dayIndex == viewModel.selectedDayIndex ? Color.indigo : .clear, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .frame(width: metrics.columnWidth, height: 60)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dayChip-\(day.dayIndex)")
                    }
                }
                .frame(width: metrics.contentWidth, alignment: .leading)
            }
        }
        .frame(height: 60)
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    private var hotelTimeline: some View {
        // Hotel stays are drawn independently from activity rows because their
        // intervals can span multiple itinerary days.
        // Hotel bars span day columns and use midpoint seams for same-day
        // check-in/check-out transitions.
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(String(localized: "Hotels"), systemImage: "bed.double.fill")
                    .font(.headline)
                Spacer()
                Button {
                    viewModel.showingAddHotel = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Add hotel"))
            }

            if trip.sortedHotels.isEmpty {
                Button {
                    viewModel.showingAddHotel = true
                } label: {
                    Label(String(localized: "Add a hotel to anchor your stay"), systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 15)
                .padding(.vertical, 13)
                .voyaraGlass(cornerRadius: 18, tint: .indigo.opacity(0.09), interactive: true)
            } else {
                GeometryReader { proxy in
                    let metrics = DayTimelineMetrics(containerWidth: proxy.size.width, dayCount: trip.sortedDays.count)
                    ScrollView(.horizontal, showsIndicators: false) {
                        ZStack(alignment: .leading) {
                            ForEach(trip.sortedHotels) { hotel in
                                let placement = viewModel.hotelTimelinePlacement(for: hotel)
                                let width = metrics.width(for: placement)
                                HotelTimelineBar(hotel: hotel)
                                    .frame(width: width, height: 68)
                                    .position(
                                        x: metrics.startOffset(for: placement) + width / 2,
                                        y: 34
                                    )
                            }
                        }
                        .frame(width: metrics.contentWidth, height: 68, alignment: .leading)
                    }
                }
                .frame(height: 68)
            }
        }
        .padding(.horizontal)
        .padding(.top, 6)
        .padding(.bottom, 5)
    }

}
