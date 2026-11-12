import Foundation

/// What a notification tells of.
public enum VaultNotificationKind: Sendable, Equatable {
    /// An album was shared with the signed-in user.
    case albumInvite
    /// Assets were added to an album the signed-in user is in.
    case albumUpdate
    case unknown
}

/// How a notification may be styled.
public enum VaultNotificationLevel: Sendable, Equatable {
    case info, success, warning, error
}

/// One notification as the signed-in user reads it. It never carries user
/// text: the title is a fixed notice, and the album's name comes from the album.
public struct VaultNotification: Sendable, Identifiable, Equatable {
    public let id: UUID
    public let kind: VaultNotificationKind
    public let level: VaultNotificationLevel
    public let title: String
    public let albumID: UUID?
    /// Who shared the album (an invite); nil for an update.
    public let actorUserID: UUID?
    /// What an update announced that the user still sees; empty for an invite.
    public let assetIDs: [UUID]
    public let readAt: Date?
    public let createdAt: Date

    public var isRead: Bool { readAt != nil }

    public init(id: UUID, kind: VaultNotificationKind, level: VaultNotificationLevel, title: String,
                albumID: UUID?, actorUserID: UUID?, assetIDs: [UUID], readAt: Date?, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.level = level
        self.title = title
        self.albumID = albumID
        self.actorUserID = actorUserID
        self.assetIDs = assetIDs
        self.readAt = readAt
        self.createdAt = createdAt
    }
}

/// What the server does and its limits (`ServerService.GetServerInfo`).
public struct VaultServerInfo: Sendable, Equatable {
    public let version: String
    public let imageTypes: [String]
    public let videoTypes: [String]
    public let features: [String: Bool]
    public let maxUploadBytes: Int64
    public let uploadChunkBytes: Int64
    public let signedURLSeconds: Int64

    public init(version: String, imageTypes: [String], videoTypes: [String], features: [String: Bool],
                maxUploadBytes: Int64, uploadChunkBytes: Int64, signedURLSeconds: Int64) {
        self.version = version
        self.imageTypes = imageTypes
        self.videoTypes = videoTypes
        self.features = features
        self.maxUploadBytes = maxUploadBytes
        self.uploadChunkBytes = uploadChunkBytes
        self.signedURLSeconds = signedURLSeconds
    }
}
