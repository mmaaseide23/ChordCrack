import Foundation
import AuthenticationServices
import UIKit

/// A single account mutation may span awaits; competing sign-in/sign-out/session
/// restores are rejected, not interleaved with deletion cleanup. No lock spans await.
final class AuthMutationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    func begin() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !active else { return false }
        active = true; return true
    }
    func end() { lock.lock(); active = false; lock.unlock() }
}

/// The server is idempotent. One bounded retry reuses the exact original request,
/// including its bearer, so a lost response can recover its protected receipt.
/// Tokens remain in memory only; this does not promise recovery after relaunch.
enum AccountDeletionTransport {
    static func send(_ request: URLRequest,
                     using transport: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) async throws -> (Data, URLResponse) {
        for attempt in 0...1 {
            try Task.checkCancellation()
            do {
                let result = try await transport(request)
                if attempt == 0, let http = result.1 as? HTTPURLResponse,
                   [502, 503, 504].contains(http.statusCode) { continue }
                return result
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                if attempt == 1 { throw error }
            }
        }
        throw AccountDeletionError.unconfirmed
    }
}

struct AccountDeletionServerError: Decodable { let error: String }
struct AccountDeletionReceipt: Decodable {
    let user_id: String
    let status: String
    let auth_deleted: Bool
    let data_deleted: Bool
    let apple_revoked: Revocation
    enum Revocation: Decodable {
        case revoked, notRequired
        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let bool = try? value.decode(Bool.self), bool { self = .revoked }
            else if let text = try? value.decode(String.self), text == "not_required" { self = .notRequired }
            else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unconfirmed revocation") }
        }
    }
    func confirms(userID: String, requiresAppleRevocation: Bool) -> Bool {
        guard let expected = UUID(uuidString: userID), UUID(uuidString: user_id) == expected,
              status == "deleted", auth_deleted, data_deleted else { return false }
        if requiresAppleRevocation, case .notRequired = apple_revoked { return false }
        return true
    }
}

enum AccountDeletionError: LocalizedError {
    case inProgress, accountChanged, cancelled, unconfirmed, server(String)
    var errorDescription: String? {
        switch self {
        case .inProgress: return "An account request is already in progress."
        case .accountChanged: return "The signed-in account changed. Please check your account before continuing."
        case .cancelled: return "Apple authorization was cancelled. No deletion request was sent."
        case .unconfirmed: return "We could not confirm the deletion result. Your account may already be deleted. Please check before trying again."
        case .server(let code):
            switch code {
            case "apple_reauthorization_required", "apple_identity_mismatch": return "Please authorize the Apple account linked to this ChordCrack account, then try again."
            case "unauthorized": return "We could not verify your account. If you already requested deletion, it may have completed. Check your existing account before trying again; do not create a new account to retry."
            case "deletion_in_progress", "deletion_incomplete": return "Your deletion has not been confirmed complete. Please try again later or contact support."
            default: return "Account deletion is unavailable right now. No completed deletion has been confirmed. Please try again later or contact support."
            }
        }
    }
}

@MainActor
final class AppleDeletionAuthorization: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<String, Error>?
    private var controller: ASAuthorizationController?
    private var anchor: ASPresentationAnchor?
    func authorize() async throws -> String {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .filter({ $0.activationState == .foregroundActive }).flatMap(\.windows).first(where: \.isKeyWindow) else {
            throw AccountDeletionError.server("apple_unavailable")
        }
        anchor = window
        try Task.checkCancellation()
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(throwing: CancellationError()); return }
                self.continuation = continuation
                let request = ASAuthorizationAppleIDProvider().createRequest()
                let controller = ASAuthorizationController(authorizationRequests: [request])
                self.controller = controller
                controller.delegate = self
                controller.presentationContextProvider = self
                controller.performRequests()
            }
        }, onCancel: {
            Task { @MainActor in
                self.controller?.cancel()
                self.finish(.failure(CancellationError()))
            }
        })
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor { anchor! }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let data = credential.authorizationCode, let code = String(data: data, encoding: .utf8), !code.isEmpty else {
            finish(.failure(AccountDeletionError.server("apple_unavailable"))); return
        }
        finish(.success(code))
    }
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        finish(.failure((error as? ASAuthorizationError)?.code == .canceled ? AccountDeletionError.cancelled : .server("apple_unavailable")))
    }
    private func finish(_ result: Result<String, Error>) {
        let continuation = self.continuation
        self.continuation = nil
        controller = nil
        continuation?.resume(with: result)
    }
}
