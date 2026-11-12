import SwiftUI

/// VaultLab — the harness app for VaultKit. Signs in (a dev user on a local
/// standalone mvVault, or an mvchat account against Production), then hosts
/// the kit exactly the way a production host does: engine built with an
/// injected token provider, started on sign-in, stopped on sign-out. All vault
/// UI development happens here, not inside a production host.
@main
struct VaultLabApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(.indigo)
        }
    }
}
