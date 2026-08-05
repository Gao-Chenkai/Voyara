import SwiftData
import SwiftUI

/// Day activity list. Editing and persistence are delegated to the list view
/// model; this layer maps gestures to those intents.
struct ItineraryListView: View {
    // Binding selection is shared with the map so tapping an activity can keep
    // the selected identity consistent when the mode changes.
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: ItineraryListViewModel
    @Binding var selectedItemID: UUID?
    let onEdit: (ItineraryItem) -> Void

    init(day: ItineraryDay, selectedItemID: Binding<UUID?>, onEdit: @escaping (ItineraryItem) -> Void) {
        _viewModel = StateObject(wrappedValue: ItineraryListViewModel(day: day))
        _selectedItemID = selectedItemID
        self.onEdit = onEdit
    }

    var body: some View {
        // Empty state, selection, delete, and move all operate on the same
        // sorted projection exposed by the view model.
        List {
            if viewModel.day.sortedItems.isEmpty {
                ContentUnavailableView(
                    String(localized: "No plans yet"),
                    systemImage: "calendar.badge.plus",
                    description: Text(String(localized: "Add a place or ask Voyara to draft this trip."))
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(viewModel.day.sortedItems) { item in
                    // Rows are rendered from the sorted projection, matching the
                    // offsets consumed by delete and move handlers.
                    ActivityRow(item: item, isSelected: selectedItemID == item.id)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedItemID = item.id
                            onEdit(item)
                        }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .accessibilityIdentifier("activityRow-\(item.id.uuidString)")
                }
                .onDelete { offsets in
                    viewModel.delete(at: offsets, using: modelContext)
                }
                .onMove { source, destination in
                    viewModel.move(from: source, to: destination, using: modelContext)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
    }
}

/// Readable activity summary shared by list and selection states.
struct ActivityRow: View {
    let item: ItineraryItem
    let isSelected: Bool

    var body: some View {
        // The selected tint is intentionally visual only; the model row is not
        // mutated when selection changes.
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: item.category.symbolName)
                .font(.headline)
                .foregroundStyle(isSelected ? .white : .indigo)
                .frame(width: 38, height: 38)
                .background(isSelected ? Color.indigo : Color.indigo.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(item.title).font(.headline)
                    Spacer()
                    if let timeLabel = item.timeLabel {
                        Text(timeLabel)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                Text(item.placeName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                HStack(spacing: 12) {
                    Label(item.category.title, systemImage: item.category.symbolName)
                    Label("\(item.durationMinutes) min", systemImage: "clock")
                    if let cost = item.estimatedCostMinorUnits {
                        Text(cost.formattedCurrency(code: item.day?.trip?.currencyCode ?? "USD"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(15)
        .voyaraGlass(cornerRadius: 22, tint: isSelected ? .indigo.opacity(0.18) : nil, interactive: true)
        .padding(.vertical, 4)
    }
}

/// Search-first activity form. Details are intentionally unavailable until a
/// real result has been selected.
struct AddActivityView: View {
    // StateObject is initialized with dependencies so previews/tests can use a
    // mock searcher without changing the form implementation.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: AddActivityViewModel

    init(day: ItineraryDay, trip: Trip, placeSearch: any PlaceSearching) {
        _viewModel = StateObject(wrappedValue: AddActivityViewModel(day: day, trip: trip, placeSearch: placeSearch))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Find a place")) {
                    // Details remain hidden until a place has coordinates from a
                    // search result, preventing text-only activities here.
                    TextField(String(localized: "Search this destination"), text: $viewModel.query)
                        .accessibilityIdentifier("activitySearchField")
                    if viewModel.isSearching { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(viewModel.results) { place in
                        Button { viewModel.select(place: place) } label: {
                            HStack {
                                Image(systemName: "mappin.circle.fill").foregroundStyle(.indigo)
                                VStack(alignment: .leading) {
                                    Text(place.name).foregroundStyle(.primary)
                                    Text(place.address).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let selectedPlace = viewModel.selectedPlace {
                        Label(selectedPlace.name, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                if viewModel.selectedPlace != nil {
                    Section(String(localized: "Details")) {
                        TextField(String(localized: "Activity name"), text: $viewModel.title)
                        Toggle(String(localized: "Set a start time"), isOn: $viewModel.hasTime)
                        if viewModel.hasTime {
                            DatePicker(String(localized: "Starts"), selection: timeBinding, displayedComponents: .hourAndMinute)
                        }
                        Picker(String(localized: "Category"), selection: $viewModel.category) {
                            ForEach(ActivityCategory.allCases) { Text($0.title).tag($0) }
                        }
                        Picker(String(localized: "Travel from previous stop"), selection: $viewModel.transportMode) {
                            ForEach(TransportMode.allCases) { mode in
                                Label(mode.title, systemImage: mode.symbolName).tag(mode)
                            }
                        }
                        TextField(String(localized: "Estimated cost"), text: $viewModel.cost)
                            .keyboardType(.decimalPad)
                        TextField(String(localized: "Notes"), text: $viewModel.notes, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }
            }
            .navigationTitle(String(localized: "Add place"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Add")) {
                        viewModel.add(using: modelContext)
                        dismiss()
                    }
                    .voyaraProminentButtonStyle()
                    .disabled(viewModel.selectedPlace == nil)
                    .accessibilityIdentifier("confirmAddActivityButton")
                }
            }
        }
        .presentationDetents([.large])
        .task(id: viewModel.query) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            await viewModel.search()
        }
    }

    private var timeBinding: Binding<Date> {
        // SwiftUI's DatePicker needs a Date, while the domain stores a local
        // minute-of-day integer; this binding performs the reversible adapter.
        Binding {
            // DatePicker needs a calendar date even though the stored value is a
            // minute offset; today's date is only an adapter carrier.
            Calendar.current.date(
                bySettingHour: viewModel.scheduledMinute / 60,
                minute: viewModel.scheduledMinute % 60,
                second: 0,
                of: Date()
            ) ?? Date()
        } set: { date in
            // Discard the carrier date and retain only local hour/minute.
            let components = Calendar.current.dateComponents([.hour, .minute], from: date)
            viewModel.scheduledMinute = (components.hour ?? 9) * 60 + (components.minute ?? 0)
        }
    }
}

/// Search-first hotel form whose date interval is validated by its view model.
struct AddHotelView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: AddHotelViewModel

    init(trip: Trip, placeSearch: any PlaceSearching) {
        _viewModel = StateObject(wrappedValue: AddHotelViewModel(trip: trip, placeSearch: placeSearch))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(String(localized: "Find a hotel")) {
                    // Hotel identity also starts from a resolved search result;
                    // the name field is an editable label, not a locator.
                    TextField(String(localized: "Search hotels in this destination"), text: $viewModel.query)
                        .accessibilityIdentifier("hotelSearchField")
                    if viewModel.isSearching { ProgressView().frame(maxWidth: .infinity) }
                    ForEach(viewModel.results) { place in
                        Button { viewModel.select(place: place) } label: {
                            HStack {
                                Image(systemName: "bed.double.fill").foregroundStyle(.indigo)
                                VStack(alignment: .leading) {
                                    Text(place.name).foregroundStyle(.primary)
                                    Text(place.address).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let selectedPlace = viewModel.selectedPlace {
                        Label(selectedPlace.name, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }
                Section(String(localized: "Stay dates")) {
                    // The view model validates the strict check-in/check-out
                    // interval before insertion.
                    DatePicker(String(localized: "Check-in"), selection: $viewModel.checkInDate, displayedComponents: .date)
                    DatePicker(String(localized: "Check-out"), selection: $viewModel.checkOutDate, displayedComponents: .date)
                }
                Section(String(localized: "Details")) {
                    TextField(String(localized: "Hotel name"), text: $viewModel.name)
                    HStack {
                        TextField(String(localized: "Total stay cost"), text: $viewModel.cost)
                            .keyboardType(.decimalPad)
                        Text(viewModel.trip.currencyCode).foregroundStyle(.secondary)
                    }
                    TextField(String(localized: "Notes"), text: $viewModel.notes, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .navigationTitle(String(localized: "Add hotel"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save")) {
                        do {
                            try viewModel.add(using: modelContext)
                            dismiss()
                        } catch {
                            viewModel.errorMessage = error.localizedDescription
                        }
                    }
                    .voyaraProminentButtonStyle()
                    .disabled(viewModel.selectedPlace == nil)
                    .accessibilityIdentifier("saveHotelButton")
                }
            }
            .alert(String(localized: "Could not save hotel"), isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button(String(localized: "OK")) { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
        .presentationDetents([.large])
        .task(id: viewModel.query) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            await viewModel.search()
        }
    }
}
