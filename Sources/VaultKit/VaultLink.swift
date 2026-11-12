import Foundation

/// A link into the library that the host hands to the kit (a universal link,
/// or a URL from a notification email). mvVault's emails link to
/// `<APP_URL>/notifications/<id>`.
public enum VaultLink: Sendable, Equatable {
    case notification(UUID)

    /// Parses `url` against the server's `APP_URL`. The scheme and host must
    /// match (case-insensitively), and the path must be `APP_URL`'s own path
    /// followed by `notifications/<uuid>`, with an optional trailing slash.
    /// Anything else is nil, so a host can pass every incoming URL through.
    public init?(url: URL, appURL: URL) {
        guard let u = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let base = URLComponents(url: appURL, resolvingAgainstBaseURL: false),
              u.scheme?.lowercased() == base.scheme?.lowercased(),
              u.host?.lowercased() == base.host?.lowercased(),
              u.port == base.port
        else { return nil }

        let segments = { (path: String) in path.split(separator: "/", omittingEmptySubsequences: true).map(String.init) }
        let prefix = segments(base.percentEncodedPath)
        let parts = segments(u.percentEncodedPath)
        guard parts.count == prefix.count + 2,
              Array(parts.prefix(prefix.count)) == prefix,
              parts[prefix.count] == "notifications",
              let id = UUID(uuidString: parts[prefix.count + 1])
        else { return nil }
        self = .notification(id)
    }
}
