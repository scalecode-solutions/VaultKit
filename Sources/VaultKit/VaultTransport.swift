import Foundation
import Connect
import SwiftProtobuf

/// Transport-level failures.
public enum VaultTransportError: Error, Sendable, Equatable {
    case notAuthenticated            // no token available, or the server refused it
    /// A refused call: the Connect code, mvVault's machine reason
    /// (`NOTIFICATION_NOT_FOUND`, …) when it sent one, and the message.
    case rpc(code: String, reason: String?, message: String)
    case badResponse(String)
}

/// The kit's view of the server. A protocol so tests and previews can fake it.
public protocol VaultTransport: Sendable {
    /// "pong" whenever the server is up. Needs no token.
    func ping() async throws -> String
    func serverInfo() async throws -> VaultServerInfo
    /// Newest first.
    func listNotifications(unreadOnly: Bool) async throws -> [VaultNotification]
    func notification(id: UUID) async throws -> VaultNotification
    func setNotificationRead(id: UUID, read: Bool) async throws -> VaultNotification
    /// How many were marked read.
    func markAllNotificationsRead() async throws -> Int
}

/// `VaultTransport` over Connect/protobuf. Wraps the generated clients and
/// injects the bearer token and device id per call.
public struct ConnectVaultTransport: VaultTransport {
    private let server: Vault_V1_ServerServiceClient
    private let notifications: Vault_V1_NotificationServiceClient
    private let deviceID: UUID
    private let tokenProvider: @Sendable () async -> String?

    public init(baseURL: URL, deviceID: UUID, tokenProvider: @escaping @Sendable () async -> String?) {
        let config = ProtocolClientConfig(host: baseURL.absoluteString, networkProtocol: .connect, codec: ProtoCodec())
        let proto = ProtocolClient(httpClient: URLSessionHTTPClient(), config: config)
        self.server = Vault_V1_ServerServiceClient(client: proto)
        self.notifications = Vault_V1_NotificationServiceClient(client: proto)
        self.deviceID = deviceID
        self.tokenProvider = tokenProvider
    }

    // MARK: plumbing

    private func authHeaders() async throws -> Headers {
        // No token → fail locally rather than send a request the server can only reject.
        guard let tok = await tokenProvider() else { throw VaultTransportError.notAuthenticated }
        return ["Authorization": ["Bearer \(tok)"], "X-Vault-Device-Id": [deviceID.uuidString.lowercased()]]
    }

    private func value<T>(_ r: ResponseMessage<T>) throws -> T {
        if let m = r.message { return m }
        if let e = r.error { throw Self.error(e) }
        throw VaultTransportError.badResponse("empty rpc response")
    }

    static func error(_ e: ConnectError) -> VaultTransportError {
        // A server-side 401 is the same state as having no token: signed out.
        if e.code == .unauthenticated { return .notAuthenticated }
        let info: [Vault_V1_ErrorInfo] = e.unpackedDetails()
        return .rpc(code: "\(e.code)", reason: info.first?.reason, message: e.message ?? "rpc failed")
    }

    private static func uuid(_ s: String) throws -> UUID {
        guard let u = UUID(uuidString: s) else { throw VaultTransportError.badResponse("bad uuid \(s)") }
        return u
    }

    // MARK: server

    public func ping() async throws -> String {
        try value(await server.ping(request: .init(), headers: [:])).message
    }

    public func serverInfo() async throws -> VaultServerInfo {
        let headers = try await authHeaders()
        let version = try value(await server.getVersion(request: .init(), headers: [:]))
        let r = try value(await server.getServerInfo(request: .init(), headers: headers))
        let f = r.features
        return VaultServerInfo(
            version: version.version,
            imageTypes: r.formats.imageTypes,
            videoTypes: r.formats.videoTypes,
            features: [
                "quota": f.quota, "email": f.email, "maintenance": f.maintenance,
                "lockedFolder": f.lockedFolder, "map": f.map, "reverseGeocoding": f.reverseGeocoding,
                "search": f.search, "downloadArchive": f.downloadArchive, "streaming": f.streaming,
                "transcode": f.transcode,
            ],
            maxUploadBytes: r.limits.maxUploadBytes,
            uploadChunkBytes: r.limits.uploadChunkBytes,
            signedURLSeconds: r.limits.signedURLSeconds
        )
    }

    // MARK: notifications

    public func listNotifications(unreadOnly: Bool) async throws -> [VaultNotification] {
        var req = Vault_V1_ListNotificationsRequest()
        req.unreadOnly = unreadOnly
        let r = try value(await notifications.listNotifications(request: req, headers: try await authHeaders()))
        return try r.notifications.map(Self.notification)
    }

    public func notification(id: UUID) async throws -> VaultNotification {
        var req = Vault_V1_GetNotificationRequest()
        req.notificationID = id.uuidString.lowercased()
        let r = try value(await notifications.getNotification(request: req, headers: try await authHeaders()))
        return try Self.notification(r.notification)
    }

    public func setNotificationRead(id: UUID, read: Bool) async throws -> VaultNotification {
        var req = Vault_V1_UpdateNotificationRequest()
        req.notificationID = id.uuidString.lowercased()
        req.read = read
        let r = try value(await notifications.updateNotification(request: req, headers: try await authHeaders()))
        return try Self.notification(r.notification)
    }

    public func markAllNotificationsRead() async throws -> Int {
        let r = try value(await notifications.markAllNotificationsRead(request: .init(), headers: try await authHeaders()))
        return Int(r.count)
    }

    static func notification(_ n: Vault_V1_Notification) throws -> VaultNotification {
        let kind: VaultNotificationKind = switch n.type {
        case .albumInvite: .albumInvite
        case .albumUpdate: .albumUpdate
        default: .unknown
        }
        let level: VaultNotificationLevel = switch n.level {
        case .success: .success
        case .warning: .warning
        case .error: .error
        default: .info
        }
        return VaultNotification(
            id: try uuid(n.id),
            kind: kind,
            level: level,
            title: n.title,
            albumID: n.albumID.isEmpty ? nil : try uuid(n.albumID),
            actorUserID: n.actorUserID.isEmpty ? nil : try uuid(n.actorUserID),
            assetIDs: try n.assetIds.map(uuid),
            readAt: n.hasReadAt ? n.readAt.date : nil,
            createdAt: n.createdAt.date
        )
    }
}
