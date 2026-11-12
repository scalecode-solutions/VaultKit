import Foundation

/// Which backend VaultLab talks to. Develop against **Local**: mvVault's own
/// compose stack (`docker compose up` in mvVault), which runs in standalone
/// auth mode, so Local signs in with a dev user through mvVault itself.
/// **Production** signs in through mvServer (WebSocket via MvAuth), and the
/// same token is what mvVault validates.
enum LabServer: String, CaseIterable, Identifiable, Sendable {
    case local = "Local"
    case production = "Production"

    var id: String { rawValue }

    /// Where the local stack lives. "localhost" on a simulator; on a real phone,
    /// the Mac's name on the network (e.g. "My-Mac.local"), set on the login
    /// screen. The Mac must publish the port on the network for that.
    static var localHost: String {
        get {
            let h = UserDefaults.standard.string(forKey: "VaultLab.localHost")?.trimmingCharacters(in: .whitespaces) ?? ""
            return h.isEmpty ? "localhost" : h
        }
        set { UserDefaults.standard.set(newValue, forKey: "VaultLab.localHost") }
    }

    /// mvServer WebSocket endpoint MvAuth logs in against (Production only).
    var authWS: URL { URL(string: "wss://api.mvchat.app/v0/ws")! }

    /// mvVault base URL VaultKit talks to.
    var vaultBaseURL: URL {
        switch self {
        case .production: URL(string: "https://vault.mvchat.app")!
        case .local:      URL(string: "http://\(Self.localHost):6093") ?? URL(string: "http://localhost:6093")!
        }
    }

    /// This install's device id, made once and kept.
    static var deviceID: UUID {
        if let s = UserDefaults.standard.string(forKey: "VaultLab.deviceID"), let id = UUID(uuidString: s) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: "VaultLab.deviceID")
        return id
    }
}
