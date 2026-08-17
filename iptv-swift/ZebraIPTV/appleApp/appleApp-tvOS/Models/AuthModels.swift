import Foundation

// S1c deleted the four unreferenced types this file used to carry (spec §5.1): `AppState` — the
// pre-KMP boot state machine, superseded by `BootPhase` in `tvOSApp.swift` — plus
// `SendMagicLinkRequest`, `TokenStatusResponse` and `AuthResponse`, none of which had a single
// reference. `SendMagicLinkResponse` and `AuthError` are kept per the spec; note that their only
// caller was `AuthManagerWrapper`, deleted in the same slice, so they are now unreferenced too and are
// candidates for the next auth slice.

struct User: Codable, Equatable {
    let id: String
    let email: String
    let createdAt: Date
    let isGuest: Bool

    init(id: String, email: String, createdAt: Date = Date(), isGuest: Bool = false) {
        self.id = id
        self.email = email
        self.createdAt = createdAt
        self.isGuest = isGuest
    }

    
    static func guest() -> User {
        User(id: UUID().uuidString, email: "", isGuest: true)
    }
}




struct SendMagicLinkResponse: Codable {
    let token: String
    let expiresAt: Date
    let message: String
}



enum AuthError: LocalizedError {
    case invalidEmail
    case networkError
    case tokenExpired
    case userNotFound
    case pollingCancelled
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .invalidEmail:
            return "Please enter a valid email address"
        case .networkError:
            return "Network connection error. Please try again."
        case .tokenExpired:
            return "Magic link has expired. Please request a new one."
        case .userNotFound:
            return "User not found"
        case .pollingCancelled:
            return "Magic link verification was cancelled"
        case .unknown(let message):
            return message
        }
    }
}
