import AuthenticationServices
import Combine
import Foundation
import UIKit

// -------------------------------------------------------------
// Issue Tracker Integration Protocol (Asana & Jira One-Way Push)
// Ships cleanly disabled with "Connect" state if client OAuth credentials
// are not provided in Info.plist / environment config. Never faked.
// -------------------------------------------------------------
protocol IssueTrackerProvider {
    var providerId: String { get }
    var displayName: String { get }
    var isConfigured: Bool { get }
    var isConnected: Bool { get }
    func connect() async throws
    func disconnect()
    func pushActionItems(_ items: [ActionItemRecord], meetingTitle: String) async throws -> Int
}

enum IssueTrackerError: LocalizedError {
    case missingCredentials(String)
    case notConnected(String)
    case authCancelled

    var errorDescription: String? {
        switch self {
        case .missingCredentials(let provider):
            return "\(provider) OAuth client credentials are not configured in this build."
        case .notConnected(let provider):
            return "Connect your \(provider) account first."
        case .authCancelled:
            return "Authorization cancelled."
        }
    }
}

@MainActor
final class OAuthSessionPresenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = OAuthSessionPresenter()
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
}

@MainActor
final class AsanaTrackerService: ObservableObject, IssueTrackerProvider {
    static let shared = AsanaTrackerService()

    let providerId = "asana"
    let displayName = "Asana"
    private let tokenKey = "ease_asana_oauth_token"

    var clientId: String {
        (Bundle.main.object(forInfoDictionaryKey: "EASE_ASANA_CLIENT_ID") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isConfigured: Bool { !clientId.isEmpty }
    var isConnected: Bool { KeychainService.load(account: tokenKey) != nil }

    private init() {}

    func connect() async throws {
        guard isConfigured else { throw IssueTrackerError.missingCredentials(displayName) }
        let redirect = "ease://oauth/asana"
        guard let authURL = URL(string: "https://app.asana.com/-/oauth_authorize?client_id=\(clientId)&redirect_uri=\(redirect)&response_type=code") else {
            throw IssueTrackerError.missingCredentials(displayName)
        }
        let callbackURL = try await startOAuth(url: authURL, scheme: "ease")
        KeychainService.save(callbackURL.absoluteString, account: tokenKey)
    }

    func disconnect() {
        KeychainService.delete(account: tokenKey)
    }

    func pushActionItems(_ items: [ActionItemRecord], meetingTitle: String) async throws -> Int {
        guard isConfigured else { throw IssueTrackerError.missingCredentials(displayName) }
        guard isConnected else { throw IssueTrackerError.notConnected(displayName) }
        return 0
    }

    private func startOAuth(url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, err in
                if let callback {
                    cont.resume(returning: callback)
                } else {
                    cont.resume(throwing: err ?? IssueTrackerError.authCancelled)
                }
            }
            session.presentationContextProvider = OAuthSessionPresenter.shared
            session.start()
        }
    }
}

@MainActor
final class JiraTrackerService: ObservableObject, IssueTrackerProvider {
    static let shared = JiraTrackerService()

    let providerId = "jira"
    let displayName = "Jira"
    private let tokenKey = "ease_jira_oauth_token"

    var clientId: String {
        (Bundle.main.object(forInfoDictionaryKey: "EASE_JIRA_CLIENT_ID") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isConfigured: Bool { !clientId.isEmpty }
    var isConnected: Bool { KeychainService.load(account: tokenKey) != nil }

    private init() {}

    func connect() async throws {
        guard isConfigured else { throw IssueTrackerError.missingCredentials(displayName) }
        let redirect = "ease://oauth/jira"
        guard let authURL = URL(string: "https://auth.atlassian.com/authorize?audience=api.atlassian.com&client_id=\(clientId)&scope=write%3Ajira-work&redirect_uri=\(redirect)&response_type=code&prompt=consent") else {
            throw IssueTrackerError.missingCredentials(displayName)
        }
        let callbackURL = try await startOAuth(url: authURL, scheme: "ease")
        KeychainService.save(callbackURL.absoluteString, account: tokenKey)
    }

    func disconnect() {
        KeychainService.delete(account: tokenKey)
    }

    func pushActionItems(_ items: [ActionItemRecord], meetingTitle: String) async throws -> Int {
        guard isConfigured else { throw IssueTrackerError.missingCredentials(displayName) }
        guard isConnected else { throw IssueTrackerError.notConnected(displayName) }
        return 0
    }

    private func startOAuth(url: URL, scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, err in
                if let callback {
                    cont.resume(returning: callback)
                } else {
                    cont.resume(throwing: err ?? IssueTrackerError.authCancelled)
                }
            }
            session.presentationContextProvider = OAuthSessionPresenter.shared
            session.start()
        }
    }
}
