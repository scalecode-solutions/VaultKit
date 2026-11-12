import Foundation
import Testing
@testable import VaultKit

@Suite struct VaultLinkTests {
    let id = UUID(uuidString: "0190f0a2-6b1c-7c3e-9a4d-2f1e3c4b5a69")!

    @Test func parsesTheEmailLink() {
        let app = URL(string: "https://vault.mvchat.app")!
        #expect(VaultLink(url: URL(string: "https://vault.mvchat.app/notifications/\(id.uuidString.lowercased())")!, appURL: app) == .notification(id))
        #expect(VaultLink(url: URL(string: "https://VAULT.mvchat.app/notifications/\(id.uuidString)/")!, appURL: app) == .notification(id))
    }

    @Test func honoursAnAppURLWithAPath() {
        let app = URL(string: "https://example.com/vault/")!
        #expect(VaultLink(url: URL(string: "https://example.com/vault/notifications/\(id)")!, appURL: app) == .notification(id))
        #expect(VaultLink(url: URL(string: "https://example.com/notifications/\(id)")!, appURL: app) == nil)
    }

    @Test func refusesEverythingElse() {
        let app = URL(string: "http://localhost:6093")!
        let bad = [
            "http://localhost:6094/notifications/\(id)",        // another port
            "https://localhost:6093/notifications/\(id)",       // another scheme
            "http://elsewhere:6093/notifications/\(id)",        // another host
            "http://localhost:6093/notifications/not-a-uuid",
            "http://localhost:6093/notifications",
            "http://localhost:6093/notifications/\(id)/extra",
            "http://localhost:6093/albums/\(id)",
        ]
        for s in bad { #expect(VaultLink(url: URL(string: s)!, appURL: app) == nil, "\(s)") }
    }
}
