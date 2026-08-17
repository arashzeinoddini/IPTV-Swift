import Foundation
import SwiftUI

struct AddPlaylistSubmission {
    let title: String?
    let url: String
    let username: String
    let password: String
}

@MainActor
final class AddPlaylistPresenter: ObservableObject {
    

    @Published var isPresented: Bool = false
    @Published var playlistName: String = ""
    @Published var playlistUrl: String = ""
    @Published var manualUsername: String = ""
    @Published var manualPassword: String = ""
    @Published var parsedUsername: String?
    @Published var parsedPassword: String?
    @Published var isLoading: Bool = false
    @Published var showCredentialFields: Bool = false
    var isFirstPlaylist: Bool = false

    

    private var onSubmit: ((AddPlaylistSubmission, @escaping () -> Void) -> Void)?
    private var onCancel: (() -> Void)?
    private var onComplete: (() -> Void)?

    

    var needsUsernameField: Bool {
        resolvedUsername == nil
    }

    var needsPasswordField: Bool {
        resolvedPassword == nil
    }

    var shouldShowCredentialFields: Bool {
        showCredentialFields && (needsUsernameField || needsPasswordField || hasManualCredentialEntry)
    }

    var createButtonEnabled: Bool {
        let trimmedUrl = playlistUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        return isValidUrl(trimmedUrl) && resolvedUsername != nil && resolvedPassword != nil
    }

    var resolvedUsername: String? {
        if let parsed = parsedUsername, !parsed.isEmpty {
            return parsed
        }
        let trimmed = manualUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var resolvedPassword: String? {
        if let parsed = parsedPassword, !parsed.isEmpty {
            return parsed
        }
        let trimmed = manualPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var hasManualCredentialEntry: Bool {
        !manualUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !manualPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    

    func present(
        isFirstPlaylist: Bool,
        prefilledUrl: String? = nil,
        onSubmit: @escaping (AddPlaylistSubmission, @escaping () -> Void) -> Void,
        onCancel: (() -> Void)? = nil,
        onComplete: (() -> Void)? = nil
    ) {
        resetFields()
        self.isFirstPlaylist = isFirstPlaylist
        refreshUrlState(with: prefilledUrl ?? "")
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        self.onComplete = onComplete
        isPresented = true
    }

    func fireComplete() {
        onComplete?()
        onComplete = nil
    }

    func submit() {
        guard let onSubmit else { return }
        let trimmedUrl = playlistUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let username = resolvedUsername,
            let password = resolvedPassword,
            isValidUrl(trimmedUrl)
        else { return }

        isLoading = true
        let trimmedName = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        let submission = AddPlaylistSubmission(
            title: trimmedName.isEmpty ? nil : trimmedName,
            url: trimmedUrl,
            username: username,
            password: password
        )

        onSubmit(submission) { [weak self] in
            Task { @MainActor in
                self?.finish()
            }
        }
    }

    func cancel() {
        reset()
        onCancel?()
        onCancel = nil
    }

    func updateUrl(_ value: String) {
        refreshUrlState(with: value)
    }

    

    private func finish() {
        isLoading = false
        isPresented = false
        onSubmit = nil
        onCancel = nil
        onComplete = nil
        resetFields()
    }

    private func reset() {
        isPresented = false
        isLoading = false
        onSubmit = nil
        onComplete = nil
        resetFields()
    }

    private func resetFields() {
        playlistName = ""
        playlistUrl = ""
        manualUsername = ""
        manualPassword = ""
        parsedUsername = nil
        parsedPassword = nil
        showCredentialFields = false
    }

    private func isValidUrl(_ value: String) -> Bool {
        let normalized = normalizedUrl(from: value)
        guard let url = URL(string: normalized) else { return false }
        guard let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "http" || scheme == "https") && url.host != nil
    }

    private func normalizedUrl(from value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let lowercased = trimmed.lowercased()
        if lowercased.hasPrefix("http://") || lowercased.hasPrefix("https://") {
            return trimmed
        }
        return "http://\(trimmed)"
    }

    private func parseCredentials(from urlString: String) {
        guard let components = URLComponents(string: urlString),
              let queryItems = components.queryItems else {
            parsedUsername = nil
            parsedPassword = nil
            return
        }

        parsedUsername = sanitizedCredential(names: ["username"], in: queryItems)
        parsedPassword = sanitizedCredential(names: ["pass", "password"], in: queryItems)
    }

    private func updateCredentialVisibility(for urlString: String) {
        let isValid = isValidUrl(urlString.trimmingCharacters(in: .whitespacesAndNewlines))
        showCredentialFields = isValid && (parsedUsername == nil || parsedPassword == nil)
    }

    private func refreshUrlState(with rawValue: String) {
        let normalized = normalizedUrl(from: rawValue)
        if playlistUrl != normalized {
            playlistUrl = normalized
        }
        parseCredentials(from: normalized)
        updateCredentialVisibility(for: normalized)
    }

    private func sanitizedCredential(names: [String], in queryItems: [URLQueryItem]) -> String? {
        guard let value = queryItems.first(where: { names.contains($0.name.lowercased()) })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
