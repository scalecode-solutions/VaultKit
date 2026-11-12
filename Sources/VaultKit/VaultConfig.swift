import Foundation

/// Everything VaultKit needs from the host. The token provider is `@Sendable` +
/// `async` so the host can hand over its current access token (auto-refreshed)
/// from its own actor. VaultKit never logs anyone in.
public struct VaultConfig: Sendable {
    /// The mvVault base URL (e.g. `http://localhost:6093`).
    public let baseURL: URL
    /// The signed-in user (a UUID).
    public let currentUserID: UUID
    /// This install's device id, sent on every call as `X-Vault-Device-Id` so
    /// the server ties the calls to one device session. Generate it once per
    /// install and keep it.
    public let deviceID: UUID
    public let tokenProvider: @Sendable () async -> String?
    /// The server's `APP_URL`, the base of the links its emails carry
    /// (`<APP_URL>/notifications/<id>`). Nil → `baseURL`.
    public let appURL: URL?

    public init(baseURL: URL,
                currentUserID: UUID,
                deviceID: UUID,
                tokenProvider: @escaping @Sendable () async -> String?,
                appURL: URL? = nil) {
        self.baseURL = baseURL
        self.currentUserID = currentUserID
        self.deviceID = deviceID
        self.tokenProvider = tokenProvider
        self.appURL = appURL
    }

    /// The live transport — Connect/protobuf against mvVault.
    public var transport: any VaultTransport {
        ConnectVaultTransport(baseURL: baseURL, deviceID: deviceID, tokenProvider: tokenProvider)
    }
}
