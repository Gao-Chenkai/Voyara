import SwiftData
import SwiftUI

/// Review-only AI surface. It renders provider output and resolution status but
/// delegates the final transaction to AIDraftViewModel.
struct AIDraftSheet: View {
    // The sheet owns no draft copy: all review state lives in the view model so
    // asynchronous resolution and Apply share one source of truth.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: AIDraftViewModel

    init(trip: Trip, day: ItineraryDay, generateFullPlan: Bool, services: VoyaraServices) {
        _viewModel = StateObject(wrappedValue: AIDraftViewModel(
            trip: trip,
            day: day,
            generateFullPlan: generateFullPlan,
            services: services
        ))
    }

    var body: some View {
        // Loading, failure, and review are mutually exclusive states; the Apply
        // button is disabled until every active place is resolved.
        NavigationStack {
            Group {
                if viewModel.isLoading {
                    VStack(spacing: 14) {
                        ProgressView()
                        Text(String(localized: "Preparing a draft…")).foregroundStyle(.secondary)
                    }
                } else if let errorMessage = viewModel.errorMessage {
                    ContentUnavailableView(String(localized: "AI draft unavailable"), systemImage: "sparkles", description: Text(errorMessage))
                } else {
                    draftContent
                }
            }
            .navigationTitle(viewModel.generateFullPlan ? String(localized: "AI itinerary") : String(localized: "Day optimization"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Add to trip"), action: apply)
                        .voyaraProminentButtonStyle()
                        .disabled(viewModel.isApplying || !viewModel.canApply)
                        .accessibilityIdentifier("confirmAIDraftButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await viewModel.loadDraft() }
    }

    private var draftContent: some View {
        // Keep the summary/provider badge separate from change rows so users can
        // understand provenance before accepting individual edits.
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 7) {
                    Label(String(localized: "Review before saving"), systemImage: "checkmark.shield")
                        .font(.headline)
                    Text(viewModel.summary).foregroundStyle(.secondary)
                    Label(
                        viewModel.aiProviderLabel,
                        systemImage: viewModel.isBYOKConfigured ? "key.fill" : "sparkles"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .voyaraGlass(cornerRadius: 24, tint: .indigo.opacity(0.15), interactive: true)

                ForEach(viewModel.changes) { change in
                    // Each row can be excluded independently when MapKit reports
                    // a duplicate or cannot resolve the provider query.
                    changeRow(change)
                }

                Text(String(localized: "Voyara uses MapKit to verify every suggested place before it can be added."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
    }

    private func changeRow(_ change: DraftChange) -> some View {
        // A row exposes either its resolved place, an exclusion action, or the
        // pending state while MapKit is still working.
        let isExcluded = viewModel.excluded.contains(change.id)
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: change.kind == .add ? "plus.circle.fill" : "sparkles")
                .foregroundStyle(change.kind == .add ? .green : .indigo)
            VStack(alignment: .leading, spacing: 4) {
                Text(change.suggestion?.title ?? change.detail).font(.headline)
                Text(change.detail).font(.subheadline).foregroundStyle(.secondary)
                if let place = viewModel.resolvedPlaces[change.id] {
                    Label(place.name, systemImage: "mappin.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                } else if let reason = viewModel.unresolved[change.id] {
                    HStack {
                        Label(reason, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Spacer()
                        Button(String(localized: "Exclude")) {
                            viewModel.exclude(changeID: change.id)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption.weight(.semibold))
                    }
                } else if isExcluded {
                    Text(String(localized: "Excluded"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .opacity(isExcluded ? 0.45 : 1)
        .voyaraGlass(cornerRadius: 22, interactive: true)
    }

    private func apply() {
        // Dismiss only after the context save succeeds; failed application keeps
        // the draft open for inspection/retry.
        viewModel.apply(using: modelContext)
        if viewModel.errorMessage == nil {
            dismiss()
        }
    }
}
