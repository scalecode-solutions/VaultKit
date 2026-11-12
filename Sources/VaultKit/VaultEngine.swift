import Foundation
import Observation

/// The kit's state, for the host and the kit's views. `@MainActor @Observable`.
/// It stays inert until `start()`; the host calls `stop()` when the vault
/// screen goes away and `wipeLocalStore()` on sign-out.
@MainActor
@Observable
public final class VaultEngine {
    public enum Status: Equatable, Sendable {
        case idle
        case loading
        case ready
        case signedOut
        case failed(String)
    }

    public private(set) var status: Status = .idle
    public private(set) var serverInfo: VaultServerInfo?
    /// Newest first.
    public private(set) var notifications: [VaultNotification] = []
    /// The notification a link asked for; the notifications view shows it.
    public var openNotificationID: UUID?

    public var unreadCount: Int { notifications.filter { !$0.isRead }.count }

    public let config: VaultConfig
    private let transport: any VaultTransport
    private var refreshTask: Task<Void, Never>?
    /// Bumped by stop(): work that started before it must not write after it.
    private var generation = 0

    /// How often notifications refresh while started.
    var refreshInterval: Duration = .seconds(60)

    public init(config: VaultConfig, transport: (any VaultTransport)? = nil) {
        self.config = config
        self.transport = transport ?? config.transport
    }

    // MARK: lifecycle

    /// Begin keeping state fresh. Idempotent.
    public func start() {
        guard refreshTask == nil else { return }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                guard let interval = self?.refreshInterval else { return }
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// Stop refreshing. Anything in flight is dropped when it lands.
    public func stop() {
        refreshTask?.cancel()
        refreshTask = nil
        generation += 1
    }

    /// Forget everything this user's session loaded (sign-out).
    public func wipeLocalStore() {
        stop()
        serverInfo = nil
        notifications = []
        openNotificationID = nil
        status = .idle
    }

    // MARK: actions

    public func refresh() async {
        let gen = generation
        if status != .ready { status = .loading }
        do {
            async let info = transport.serverInfo()
            async let list = transport.listNotifications(unreadOnly: false)
            let (i, l) = try await (info, list)
            guard gen == generation else { return }
            serverInfo = i
            notifications = l
            status = .ready
        } catch {
            guard gen == generation else { return }
            apply(error)
        }
    }

    /// Handle a link the host received. Returns false when it isn't one of
    /// the kit's, so the host can route it elsewhere.
    @discardableResult
    public func open(_ url: URL) -> Bool {
        guard let link = VaultLink(url: url, appURL: config.appURL ?? config.baseURL) else { return false }
        switch link {
        case .notification(let id):
            openNotificationID = id
            Task { await self.markRead(id) }
        }
        return true
    }

    /// Mark one notification read (the target of a link, say).
    public func markRead(_ id: UUID) async { await setRead(id, true) }

    /// Mark one notification read or unread.
    public func setRead(_ id: UUID, _ read: Bool) async {
        let gen = generation
        do {
            let n = try await transport.setNotificationRead(id: id, read: read)
            guard gen == generation else { return }
            upsert(n)
        } catch {
            guard gen == generation else { return }
            apply(error)
        }
    }

    public func markAllRead() async {
        let gen = generation
        do {
            _ = try await transport.markAllNotificationsRead()
            guard gen == generation else { return }
            await refresh()
        } catch {
            guard gen == generation else { return }
            apply(error)
        }
    }

    // MARK: internals

    private func upsert(_ n: VaultNotification) {
        if let i = notifications.firstIndex(where: { $0.id == n.id }) {
            notifications[i] = n
        } else {
            notifications.insert(n, at: 0)
            notifications.sort { $0.createdAt > $1.createdAt }
        }
    }

    private func apply(_ error: Error) {
        switch error as? VaultTransportError {
        case .notAuthenticated?:
            status = .signedOut
        case .rpc(_, let reason, let message)?:
            status = .failed(reason.map { "\($0): \(message)" } ?? message)
        case .badResponse(let s)?:
            status = .failed(s)
        case nil:
            status = .failed(error.localizedDescription)
        }
    }
}
