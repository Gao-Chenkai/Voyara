import SwiftData
import SwiftUI

/// New-trip form. It delegates search, parsing, validation, and persistence to
/// CreateTripViewModel so the form remains a rendering and intent layer.
struct CreateTripView: View {
    // The model is initialized with a search dependency rather than reaching
    // into the environment, which keeps this form previewable and testable.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: CreateTripViewModel

    init(placeSearch: any PlaceSearching) {
        _viewModel = StateObject(wrappedValue: CreateTripViewModel(placeSearch: placeSearch))
    }

    var body: some View {
        // The task is keyed by query to cancel stale searches as the user types.
        NavigationStack {
            Form {
                // Sections map directly to the TripDraftInput fields.
                destinationSection
                Section(String(localized: "Dates")) {
                    DatePicker(String(localized: "Starts"), selection: $viewModel.startDate, displayedComponents: .date)
                    DatePicker(String(localized: "Ends"), selection: $viewModel.endDate, displayedComponents: .date)
                }
                Section(String(localized: "Budget")) {
                    HStack {
                        TextField(String(localized: "Optional amount"), text: $viewModel.budget)
                            .keyboardType(.decimalPad)
                        Picker(String(localized: "Currency"), selection: $viewModel.currencyCode) {
                            ForEach(["USD", "CNY", "EUR", "JPY", "GBP"], id: \.self) { code in
                                Text(code).tag(code)
                            }
                        }
                        .labelsHidden()
                    }
                }
                Section(String(localized: "Notes")) {
                    TextField(String(localized: "What should you remember?"), text: $viewModel.notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(String(localized: "New trip"))
            .toolbar {
                // Save is a confirmation action; the view model owns validation
                // and the sheet closes only on success.
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Save"), action: save)
                        .voyaraProminentButtonStyle()
                        .accessibilityIdentifier("saveTripButton")
                }
            }
            .alert(String(localized: "Could not save trip"), isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button(String(localized: "OK")) { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
        .presentationDetents([.large])
        .task(id: viewModel.destinationQuery) {
            guard viewModel.selectedPlaceName != viewModel.destinationQuery,
                  viewModel.destinationQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else {
                return
            }
            try? await Task.sleep(nanoseconds: 280_000_000)
            await viewModel.searchPlaces()
        }
    }

    private var destinationSection: some View {
        // A selected result is shown separately from free text to make the
        // coordinate/timezone requirement visible before Save.
        Section {
            // The selected card confirms which MapKit result will be persisted.
            TextField(String(localized: "Trip name"), text: $viewModel.title)
                .accessibilityIdentifier("tripTitleField")
            TextField(String(localized: "Search destination"), text: $viewModel.destinationQuery)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("destinationSearchField")

            if let selectedPlace = viewModel.selectedPlace {
                HStack {
                    Image(systemName: "mappin.and.ellipse").foregroundStyle(.indigo)
                    VStack(alignment: .leading) {
                        Text(selectedPlace.name).font(.headline)
                        Text(selectedPlace.address).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                }
                .padding(.vertical, 4)
                .voyaraGlass(cornerRadius: 16, tint: .indigo.opacity(0.1), interactive: true)
            }

            if viewModel.isSearching {
                // Progress and results occupy the same section to avoid layout
                // jumps between query states.
                ProgressView().frame(maxWidth: .infinity)
            } else {
                ForEach(viewModel.searchResults) { place in
                    Button {
                        viewModel.select(place: place)
                    } label: {
                        HStack {
                            Image(systemName: "mappin")
                            VStack(alignment: .leading) {
                                Text(place.name).foregroundStyle(.primary)
                                Text(place.address).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        } header: {
            Text(String(localized: "Where are you going?"))
        } footer: {
            Text(String(localized: "Choose a result so Voyara can use its coordinate and local time zone."))
        }
    }


    private func save() {
        // Keep dismissal conditional on a successful model-context save.
        do {
            try viewModel.save(using: modelContext)
            dismiss()
        } catch {
            viewModel.errorMessage = error.localizedDescription
        }
    }
}
