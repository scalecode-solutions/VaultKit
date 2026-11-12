import Foundation
import Connect
import SwiftProtobuf

/// Sign-in against a **standalone** mvVault (`AUTH_MODE=standalone`,
/// `DEV_AUTH=1`): the dev users a local stack is seeded with. For labs and
/// tests only. A production host signs in through mvServer and hands the kit
/// a token provider; it never uses this.
public struct VaultDevAuth: Sendable {
    /// One signed-in session's tokens.
    public struct Session: Sendable, Equatable {
        public let userID: UUID
        public let deviceID: UUID
        public let accessToken: String
        public let accessTokenExpiresAt: Date
        public let refreshToken: String
        public let refreshTokenExpiresAt: Date

        /// Refresh a minute before the access token runs out.
        public var shouldRefresh: Bool { accessTokenExpiresAt.timeIntervalSinceNow < 60 }
        public var isAccessTokenExpired: Bool { accessTokenExpiresAt.timeIntervalSinceNow <= 0 }
    }

    private let client: Vault_V1_DevAuthServiceClient

    public init(baseURL: URL) {
        let config = ProtocolClientConfig(host: baseURL.absoluteString, networkProtocol: .connect, codec: ProtoCodec())
        self.client = Vault_V1_DevAuthServiceClient(client: ProtocolClient(httpClient: URLSessionHTTPClient(), config: config))
    }

    /// Starts a new session on `deviceID` (revoking that device's previous one).
    public func login(username: String, password: String, deviceID: UUID) async throws -> Session {
        var req = Vault_V1_LoginRequest()
        req.username = username
        req.password = password
        req.deviceID = deviceID.uuidString.lowercased()
        let r = await client.login(request: req, headers: [:])
        guard let m = r.message else { throw Self.failure(r.error) }
        return try Self.session(userID: m.userID, deviceID: m.deviceID, tokens: m.tokens)
    }

    /// Spends `session`'s refresh token for a new pair.
    public func refresh(_ session: Session) async throws -> Session {
        var req = Vault_V1_RefreshRequest()
        req.refreshToken = session.refreshToken
        let r = await client.refresh(request: req, headers: [:])
        guard let m = r.message else { throw Self.failure(r.error) }
        return try Self.session(userID: m.userID, deviceID: session.deviceID.uuidString, tokens: m.tokens)
    }

    private static func failure(_ e: ConnectError?) -> VaultTransportError {
        guard let e else { return .badResponse("empty rpc response") }
        return ConnectVaultTransport.error(e)
    }

    private static func session(userID: String, deviceID: String, tokens t: Vault_V1_TokenPair) throws -> Session {
        guard let user = UUID(uuidString: userID), let device = UUID(uuidString: deviceID) else {
            throw VaultTransportError.badResponse("bad session ids")
        }
        return Session(userID: user, deviceID: device,
                       accessToken: t.accessToken, accessTokenExpiresAt: t.accessTokenExpiresAt.date,
                       refreshToken: t.refreshToken, refreshTokenExpiresAt: t.refreshTokenExpiresAt.date)
    }
}
