import Combine
import Foundation

/// Presentation state for BYOK settings. The API key is cleared from the form
/// after save/disconnect so it is not retained in SwiftUI state unnecessarily.
@MainActor
final class SettingsViewModel: ObservableObject {
    // Text fields hold provider metadata; the key field is intentionally blank
    // on initialization even when the Keychain contains a credential.
    @Published var baseURL: String
    @Published var model: String
    @Published var apiKey = ""
    @Published private(set) var isBusy = false
    @Published private(set) var message: String?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isConfigured: Bool

    let manager: BYOKManager

    init(manager: BYOKManager) {
        self.manager = manager
        baseURL = manager.settings.baseURL
        model = manager.settings.model
        isConfigured = manager.isConfigured
    }

    func save() {
        // An empty replacement field means "keep the existing Keychain key";
        // the manager still validates the final value before writing.
        do {
            let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (manager.apiKey ?? "")
                : apiKey
            try manager.save(baseURL: baseURL, model: model, apiKey: key)
            apiKey = ""
            isConfigured = manager.isConfigured
            message = String(localized: "BYOK is active. New AI drafts will use this provider.")
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func disconnect() {
        // Disconnect is local state management; it does not delete trip data.
        do {
            try manager.disconnect()
            apiKey = ""
            isConfigured = manager.isConfigured
            message = String(localized: "BYOK disconnected. Voyara will use the local demo provider.")
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func testConnection() async {
        // Test the same configured client used for future drafts without saving
        // or mutating the itinerary.
        guard let service = manager.makeService() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await service.testConnection()
            message = String(localized: "Connection succeeded.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func clearError() {
        errorMessage = nil
    }
}
