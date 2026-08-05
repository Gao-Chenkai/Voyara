import SwiftData
import SwiftUI

/// Budget dashboard combining persisted costs, daily totals, and optional AI
/// allowances. It never calculates a second money representation locally.
struct BudgetSummaryView: View {
    // Budget values are derived from Trip methods so the dashboard and model
    // agree on hotel allocation and AI allowance totals.
    @Environment(\.modelContext) private var modelContext
    @Environment(\.voyaraServices) private var services
    @StateObject private var viewModel: BudgetSummaryViewModel

    init(trip: Trip) {
        _viewModel = StateObject(wrappedValue: BudgetSummaryViewModel(trip: trip))
    }

    private var trip: Trip { viewModel.trip }

    var body: some View {
        // The summary card gives the aggregate total first, followed by daily
        // detail and the editable trip-level budget.
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(localized: "Estimated spend")).font(.headline)
                        Spacer()
                        Button {
                            viewModel.showingBudgetAI = true
                        } label: {
                            Label(String(localized: "Estimate with AI"), systemImage: "sparkles")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("estimateBudgetWithAIButton")
                    }
                    Text(trip.totalEstimatedCostMinorUnits().formattedCurrency(code: trip.currencyCode))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                    if let budgetMinorUnits = trip.budgetMinorUnits {
                        // Clamp the progress visual to one while the displayed
                        // amount remains the uncapped real total.
                        ProgressView(value: min(1, Double(trip.totalEstimatedCostMinorUnits()) / max(1, Double(budgetMinorUnits))))
                            .tint(.indigo)
                        Text("\(trip.totalEstimatedCostMinorUnits().formattedCurrency(code: trip.currencyCode)) / \(budgetMinorUnits.formattedCurrency(code: trip.currencyCode))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(String(localized: "Set a trip budget below to see your pace."))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .voyaraGlass(cornerRadius: 26, tint: .indigo.opacity(0.14), interactive: true)

                VStack(alignment: .leading, spacing: 10) {
                    // This card is the single headline number for the current
                    // saved estimate, not a separate cached total.
                    Text(String(localized: "By day")).font(.headline)
                    ForEach(trip.sortedDays) { day in
                        // Daily rows use the trip calendar and include hotel
                        // allocation for the corresponding night.
                        HStack {
                            Text("D\(day.dayIndex + 1)").font(.subheadline.weight(.semibold))
                            Text(trip.date(for: day.dayIndex), format: .dateTime.month(.abbreviated).day())
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(trip.estimatedCost(for: day).formattedCurrency(code: trip.currencyCode))
                                .font(.subheadline.monospacedDigit())
                        }
                        .padding(.vertical, 7)
                        if let aiCost = day.aiEstimatedAdditionalCostMinorUnits {
                            HStack(spacing: 4) {
                                Text(String(localized: "Includes AI allowance"))
                                Text(aiCost.formattedCurrency(code: trip.currencyCode))
                            }
                            .font(.caption)
                            .foregroundStyle(.indigo)
                            .padding(.leading, 35)
                        }
                    }
                }
                .padding(20)
                .voyaraGlass(cornerRadius: 26, interactive: true)

                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "Trip budget")).font(.headline)
                    HStack {
                        TextField(String(localized: "Optional amount"), text: $viewModel.budget)
                            .keyboardType(.decimalPad)
                        Text(trip.currencyCode).foregroundStyle(.secondary)
                    }
                    Button(String(localized: "Save budget")) {
                        // ViewModel parsing keeps malformed text from entering
                        // the persisted aggregate.
                        viewModel.saveBudget(using: modelContext)
                    }
                    .voyaraProminentButtonStyle()
                }
                .padding(20)
                .voyaraGlass(cornerRadius: 26, tint: .orange.opacity(0.12), interactive: true)
            }
            .padding()
        }
        .sheet(isPresented: $viewModel.showingBudgetAI) {
            AIBudgetEstimateSheet(trip: trip, services: services)
        }
    }
}

/// Review/apply surface for additive AI estimates. Existing user-entered costs
/// stay authoritative through the view model's apply guard.
struct AIBudgetEstimateSheet: View {
    // The sheet is intentionally review-first: provider output is visible before
    // the confirmation toolbar can persist anything.
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @StateObject private var viewModel: AIBudgetEstimateViewModel

    init(trip: Trip, services: VoyaraServices) {
        _viewModel = StateObject(wrappedValue: AIBudgetEstimateViewModel(trip: trip, services: services))
    }

    var body: some View {
        // Apply is available only after a draft loads successfully.
        NavigationStack {
            Group {
                if viewModel.isLoading {
                    // Keep loading distinct from an empty draft so provider
                    // failures receive a meaningful error surface.
                    VStack(spacing: 14) {
                        ProgressView()
                        Text(String(localized: "Calculating a budget draft…")).foregroundStyle(.secondary)
                    }
                } else if let errorMessage = viewModel.errorMessage {
                    ContentUnavailableView(String(localized: "AI budget unavailable"), systemImage: "chart.pie", description: Text(errorMessage))
                } else if let draft = viewModel.draft {
                    draftContent(draft)
                }
            }
            .navigationTitle(String(localized: "AI budget estimate"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(String(localized: "Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Apply estimate")) {
                        viewModel.apply(using: modelContext)
                        if viewModel.errorMessage == nil { dismiss() }
                    }
                    .voyaraProminentButtonStyle()
                    .disabled(viewModel.isApplying || viewModel.draft == nil)
                    .accessibilityIdentifier("applyAIBudgetButton")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await viewModel.loadDraft() }
    }

    @ViewBuilder
    private func draftContent(_ draft: BudgetEstimateDraft) -> some View {
        // Group estimates by source so users can distinguish item prices from
        // daily allowances before committing them.
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 7) {
                    Label(String(localized: "Review before saving"), systemImage: "checkmark.shield")
                        .font(.headline)
                    Text(draft.summary).foregroundStyle(.secondary)
                    HStack(spacing: 4) {
                        Text(String(localized: "New estimated amount"))
                        Text(draft.estimatedAdditionalCostMinorUnits.formattedCurrency(code: viewModel.trip.currencyCode))
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
                    Label(
                        viewModel.providerLabel,
                        systemImage: viewModel.isBYOKConfigured ? "key.fill" : "sparkles"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.indigo)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .voyaraGlass(cornerRadius: 24, tint: .indigo.opacity(0.15), interactive: true)

                if !draft.activityEstimates.isEmpty {
                    // Item, hotel, and daily sections preserve the provider's
                    // estimate scope for review and later auditing.
                    Text(String(localized: "Unpriced activities")).font(.headline)
                    ForEach(draft.activityEstimates) { estimate in
                        estimateRow(icon: "mappin.circle.fill", title: viewModel.itemTitle(for: estimate.itemID), detail: estimate.rationale, amount: estimate.amountMinorUnits)
                    }
                }
                if !draft.hotelEstimates.isEmpty {
                    Text(String(localized: "Unpriced hotels")).font(.headline)
                    ForEach(draft.hotelEstimates) { estimate in
                        estimateRow(icon: "bed.double.fill", title: viewModel.hotelName(for: estimate.hotelID), detail: estimate.rationale, amount: estimate.amountMinorUnits)
                    }
                }
                if !draft.dailyEstimates.isEmpty {
                    Text(String(localized: "Daily allowances")).font(.headline)
                    ForEach(draft.dailyEstimates) { estimate in
                        estimateRow(
                            icon: estimate.category.symbolName,
                            title: "D\(estimate.dayIndex + 1) · \(estimate.title)",
                            detail: estimate.rationale,
                            amount: estimate.amountMinorUnits
                        )
                    }
                }
            }
            .padding()
        }
    }

    private func estimateRow(icon: String, title: String, detail: String, amount: Int64) -> some View {
        // Rows keep the rationale beside the amount; AI estimates are review
        // information rather than opaque total-only adjustments.
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).foregroundStyle(.indigo).frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(amount.formattedCurrency(code: viewModel.trip.currencyCode))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .voyaraGlass(cornerRadius: 18, interactive: true)
    }
}
