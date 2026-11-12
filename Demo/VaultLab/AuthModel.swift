import Foundation
import Observation
import UIKit
import MvAuth
import VaultKit

/// VaultLab's sign-in. **Local** signs a dev user in through mvVault itself
/// (`VaultDevAuth`, standalone mode). **Production** signs in through mvServer
/// via MvAuth (WebSocket); the access token is a genuine mvServer JWT, exactly
/// what mvVault validates in shared mode. Either way VaultKit only ever sees
/// a token provider that auto-refreshes.
@MainActor
@Observable
final class AuthModel {
    struct Identity: Equatable {
        let userID: UUID
        let name: String
    }

    enum State: Equatable {
        case loggedOut
        case loggingIn
        case loggedIn(Identity)
        case failed(String)
    }

    private(set) var state: State = .loggedOut
    private(set) var server: LabServer = .local

    // Production (MvAuth).
    private var tokens: TokenSet?
    private var client: MvAuthClient?
    // Local (mvVault dev auth).
    private var devSession: VaultDevAuth.Session?
    private var devAuth: VaultDevAuth?
    /// One refresh at a time, shared by every caller: refresh tokens rotate, so
    /// two concurrent refreshes with the same token would revoke each other.
    private var refreshTask: Task<String?, Never>?
    /// Bumped by logOut(): a refresh that started before it must not apply.
    private var generation = 0

    var isLoggingIn: Bool { state == .loggingIn }

    func login(server: LabServer, username: String, password: String) async {
        logOut()
        self.server = server
        state = .loggingIn
        switch server {
        case .local: await loginLocal(username: username, password: password)
        case .production: await loginProduction(username: username, password: password)
        }
    }

    private func loginLocal(username: String, password: String) async {
        let auth = VaultDevAuth(baseURL: server.vaultBaseURL)
        do {
            let s = try await auth.login(username: username, password: password, deviceID: LabServer.deviceID)
            devAuth = auth
            devSession = s
            state = .loggedIn(Identity(userID: s.userID, name: username))
        } catch VaultTransportError.notAuthenticated {
            state = .failed("Wrong username or password.")
        } catch {
            state = .failed(Self.describe(error))
        }
    }

    private func loginProduction(username: String, password: String) async {
        let info = ClientInfo(
            protocolVersion: "0.1.0",
            userAgent: "VaultLab/1.0 iOS",
            appBuild: "1",
            language: "en",
            platform: "ios",
            timeZone: TimeZone.current.identifier,
            deviceID: UIDevice.current.identifierForVendor?.uuidString
        )
        let client = MvAuthClient(serverURL: server.authWS, clientInfo: info)
        self.client = client
        do {
            let result = try await client.login(username: username, password: password)
            guard let id = UUID(uuidString: result.profile.userID) else {
                state = .failed("Unexpected server response.")
                return
            }
            tokens = result.tokens
            state = .loggedIn(Identity(userID: id, name: username))
        } catch {
            state = .failed(Self.describe(error))
        }
    }

    func logOut() {
        generation += 1
        refreshTask?.cancel()
        refreshTask = nil
        tokens = nil
        client = nil
        devSession = nil
        devAuth = nil
        state = .loggedOut
    }

    /// The current access token for VaultKit, refreshed when near expiry.
    /// Concurrent callers share one refresh. Only a dead session logs out; a
    /// network blip keeps the session and returns the current token while it's
    /// still valid.
    func accessToken() async -> String? {
        if let running = refreshTask { return await running.value }
        let gen = generation
        if let s = devSession, let auth = devAuth {
            guard s.shouldRefresh else { return s.accessToken }
            let task = Task<String?, Never> { [weak self] in
                do {
                    let fresh = try await auth.refresh(s)
                    guard let self, self.generation == gen else { return nil }
                    self.devSession = fresh
                    return fresh.accessToken
                } catch VaultTransportError.notAuthenticated {
                    guard let self, self.generation == gen else { return nil }
                    self.logOut()
                    return nil
                } catch {
                    return s.isAccessTokenExpired ? nil : s.accessToken
                }
            }
            return await finish(task, gen)
        }
        if let tokens, let client {
            guard tokens.shouldRefreshAccessToken else { return tokens.accessToken }
            let refreshToken = tokens.refreshToken
            let task = Task<String?, Never> { [weak self] in
                do {
                    let fresh = try await client.refresh(refreshToken: refreshToken)
                    guard let self, self.generation == gen else { return nil }
                    self.tokens = fresh
                    return fresh.accessToken
                } catch {
                    guard let self, self.generation == gen else { return nil }
                    if Self.sessionIsDead(error) {
                        self.logOut()
                        return nil
                    }
                    return tokens.isAccessTokenExpired ? nil : tokens.accessToken
                }
            }
            return await finish(task, gen)
        }
        return nil
    }

    private func finish(_ task: Task<String?, Never>, _ gen: Int) async -> String? {
        refreshTask = task
        let token = await task.value
        if generation == gen { refreshTask = nil }
        return token
    }

    private static func sessionIsDead(_ error: Error) -> Bool {
        guard let e = error as? MvAuthError else { return false }
        switch e {
        case .refreshTokenExpired: return true
        case .serverError(let code, _): return code == 401 || code == 403
        default: return false
        }
    }

    private static func describe(_ error: Error) -> String {
        if let e = error as? VaultTransportError {
            switch e {
            case .notAuthenticated: return "Session expired. Please log in again."
            case .rpc(_, let reason, let message): return reason.map { "\(message) (\($0))" } ?? message
            case .badResponse: return "Unexpected server response."
            }
        }
        guard let e = error as? MvAuthError else {
            return (error as? URLError) != nil ? "Can't reach the server. Is the local stack up?" : error.localizedDescription
        }
        switch e {
        case .serverError(let code, let text):
            return text ?? "Login failed (\(code))"
        case .connectionFailed, .connectionClosed, .timeout:
            return "Can't reach the server. Check the network and try again."
        case .refreshTokenExpired:
            return "Session expired. Please log in again."
        case .handshakeFailed(let reason):
            return "Handshake failed: \(reason)"
        case .malformedResponse, .underlying:
            return "Unexpected server response."
        }
    }
}
