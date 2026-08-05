import SwiftUI

/// BYOK settings surface. It explains the local Keychain boundary alongside
/// the provider controls so configuration is an informed action.
struct SettingsView: View {
    // Manager injection keeps Keychain ownership outside the view and allows a
    // test to replace storage without exposing credentials to the UI.
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: SettingsViewModel

    init(manager: BYOKManager) {
        _viewModel = StateObject(wrappedValue: SettingsViewModel(manager: manager))
    }

    var body: some View {
        NavigationStack {
            Form {
                // Status precedes controls so users know whether Save will use
                // BYOK or continue with the local provider.
                providerStatusSection
                connectionSection
                controlsSection
                privacySection
                if let message = viewModel.message {
                    Section {
                        Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    }
                }
            }
            .navigationTitle(String(localized: "Settings"))
            .toolbar {
                // Settings is a modal editor, so Done only dismisses the sheet;
                // Save/disconnect are explicit controls below.
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                }
            }
            .alert(String(localized: "BYOK settings"), isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.clearError() } }
            )) {
                Button(String(localized: "OK")) { viewModel.clearError() }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
        .presentationDetents([.large])
    }

    private var providerStatusSection: some View {
        // Status is derived from Keychain-backed manager state, not from whether
        // the current text field happens to contain characters.
        Section {
            HStack(spacing: 10) {
                Image(systemName: viewModel.isConfigured ? "checkmark.shield.fill" : "sparkles")
                    .foregroundStyle(viewModel.isConfigured ? .green : .indigo)
                VStack(alignment: .leading, spacing: 3) {
                    Text(viewModel.isConfigured ? String(localized: "BYOK is active") : String(localized: "Demo AI is active"))
                        .font(.headline)
                    Text(viewModel.isConfigured ? String(localized: "Your key is stored in Keychain.") : String(localized: "The deterministic local Mock provider is used until you connect a key."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 5)
        } header: {
            Text(String(localized: "AI provider"))
        }
    }

    private var connectionSection: some View {
        // The API key field is intentionally SecureField and is never prefilled
        // from the manager, even when a key already exists.
        Section {
            TextField(String(localized: "Base URL"), text: $viewModel.baseURL)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .accessibilityIdentifier("byokBaseURLField")
            TextField(String(localized: "Model"), text: $viewModel.model)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("byokModelField")
            SecureField(viewModel.isConfigured ? String(localized: "Replace API key (optional)") : String(localized: "API key"), text: $viewModel.apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("byokAPIKeyField")
            Button(String(localized: "Save and activate"), action: viewModel.save)
                .voyaraProminentButtonStyle()
                .disabled(viewModel.isBusy)
                .accessibilityIdentifier("saveBYOKButton")
        } header: {
            Text(String(localized: "OpenAI-compatible connection"))
        } footer: {
            Text(String(localized: "Use a provider base URL such as https://api.openai.com/v1. HTTP is accepted only for localhost providers."))
        }
    }

    private var controlsSection: some View {
        // Connection testing is disabled while busy and when no configured key
        // exists, avoiding requests that cannot succeed.
        Section {
            Button {
                Task { await viewModel.testConnection() }
            } label: {
                HStack {
                    Label(String(localized: "Test connection"), systemImage: "bolt.horizontal.circle")
                    Spacer()
                    if viewModel.isBusy { ProgressView() }
                }
            }
            .disabled(!viewModel.isConfigured || viewModel.isBusy)
            if viewModel.isConfigured {
                Button(String(localized: "Disconnect BYOK"), role: .destructive, action: viewModel.disconnect)
            }
        }
    }

    private var privacySection: some View {
        // Keep the network and confirmation boundaries visible at the point of
        // configuration rather than hiding them in a separate help screen.
        Section {
            Label(String(localized: "API keys never leave this device except in the Authorization header sent to your configured provider."), systemImage: "lock.shield")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Label(String(localized: "When BYOK is active, trip details are sent to that provider to generate a draft. Nothing is written to the itinerary until you confirm the preview."), systemImage: "arrow.up.right.square")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text(String(localized: "Privacy"))
        }
    }
}
