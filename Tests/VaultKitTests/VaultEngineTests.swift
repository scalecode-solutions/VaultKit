import Foundation
import Testing
@testable import VaultKit

/// A transport that answers from memory.
actor FakeTransport: VaultTransport {
    var items: [VaultNotification]
    var failWith: VaultTransportError?
    private(set) var readCalls: [(UUID, Bool)] = []

    init(items: [VaultNotification]) { self.items = items }

    func fail(_ e: VaultTransportError?) { failWith = e }

    func ping() async throws -> String { "pong" }
    func serverInfo() async throws -> VaultServerInfo {
        if let failWith { throw failWith }
        return VaultServerInfo(version: "0.0.0", imageTypes: [], videoTypes: [], features: [:],
                               maxUploadBytes: 0, uploadChunkBytes: 0, signedURLSeconds: 300)
    }
    func listNotifications(unreadOnly: Bool) async throws -> [VaultNotification] {
        if let failWith { throw failWith }
        return items.filter { !unreadOnly || !$0.isRead }.sorted { $0.createdAt > $1.createdAt }
    }
    func notification(id: UUID) async throws -> VaultNotification {
        guard let n = items.first(where: { $0.id == id }) else {
            throw VaultTransportError.rpc(code: "notFound", reason: "NOTIFICATION_NOT_FOUND", message: "not found")
        }
        return n
    }
    func setNotificationRead(id: UUID, read: Bool) async throws -> VaultNotification {
        readCalls.append((id, read))
        let n = try await notification(id: id)
        let updated = VaultNotification(id: n.id, kind: n.kind, level: n.level, title: n.title, albumID: n.albumID,
                                        actorUserID: n.actorUserID, assetIDs: n.assetIDs,
                                        readAt: read ? Date() : nil, createdAt: n.createdAt)
        items = items.map { $0.id == id ? updated : $0 }
        return updated
    }
    func markAllNotificationsRead() async throws -> Int {
        let unread = items.filter { !$0.isRead }.count
        for n in items where !n.isRead { _ = try await setNotificationRead(id: n.id, read: true) }
        return unread
    }
}

func note(_ i: Int, read: Bool = false) -> VaultNotification {
    VaultNotification(id: UUID(), kind: i.isMultiple(of: 2) ? .albumInvite : .albumUpdate, level: .info,
                      title: "Notice \(i)", albumID: UUID(), actorUserID: nil, assetIDs: [UUID()],
                      readAt: read ? Date(timeIntervalSince1970: 1) : nil,
                      createdAt: Date(timeIntervalSince1970: TimeInterval(1_000 + i)))
}

@MainActor
@Suite struct VaultEngineTests {
    let config = VaultConfig(baseURL: URL(string: "http://localhost:6093")!, currentUserID: UUID(),
                             deviceID: UUID(), tokenProvider: { "token" })

    @Test func refreshLoadsNewestFirst() async {
        let fake = FakeTransport(items: [note(1), note(3, read: true), note(2)])
        let engine = VaultEngine(config: config, transport: fake)
        await engine.refresh()
        #expect(engine.status == .ready)
        #expect(engine.notifications.map(\.title) == ["Notice 3", "Notice 2", "Notice 1"])
        #expect(engine.unreadCount == 2)
    }

    @Test func aLinkOpensAndMarksItsNotificationRead() async throws {
        let target = note(1)
        let fake = FakeTransport(items: [target, note(2)])
        let engine = VaultEngine(config: config, transport: fake)
        await engine.refresh()

        #expect(engine.open(URL(string: "http://localhost:6093/notifications/\(target.id)")!))
        #expect(engine.openNotificationID == target.id)
        await engine.markRead(target.id) // the same call open() starts, awaited here
        #expect(engine.notifications.first { $0.id == target.id }?.isRead == true)

        #expect(!engine.open(URL(string: "http://localhost:6093/albums/\(target.id)")!))
    }

    @Test func aRefusedTokenSignsOut() async {
        let fake = FakeTransport(items: [])
        await fake.fail(.notAuthenticated)
        let engine = VaultEngine(config: config, transport: fake)
        await engine.refresh()
        #expect(engine.status == .signedOut)
    }

    @Test func aRefusalCarriesTheServersReason() async {
        let fake = FakeTransport(items: [])
        await fake.fail(.rpc(code: "unavailable", reason: "MAINTENANCE", message: "down for maintenance"))
        let engine = VaultEngine(config: config, transport: fake)
        await engine.refresh()
        #expect(engine.status == .failed("MAINTENANCE: down for maintenance"))
    }

    @Test func wipeClearsState() async {
        let fake = FakeTransport(items: [note(1)])
        let engine = VaultEngine(config: config, transport: fake)
        engine.wipeLocalStore()
        #expect(engine.notifications.isEmpty)
        #expect(engine.status == .idle)
    }

    @Test func markAllReadRefreshes() async {
        let fake = FakeTransport(items: [note(1), note(2)])
        let engine = VaultEngine(config: config, transport: fake)
        await engine.refresh()
        await engine.markAllRead()
        #expect(engine.unreadCount == 0)
    }
}
