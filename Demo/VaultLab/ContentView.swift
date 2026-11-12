import SwiftUI
import VaultKit

struct ContentView: View {
    @State private var auth = AuthModel()

    var body: some View {
        #if DEBUG
        // Automation: `VAULTLAB_USER` + `VAULTLAB_TOKEN` (a minted dev token)
        // skip the login screen, so a script can drive simulators without
        // anyone's password. The token is bound to the device it was minted
        // for, so `VAULTLAB_DEVICE` must name it. Debug builds only.
        if let dev = DevSession.fromEnvironment {
            VaultLabHost(userID: dev.userID, deviceID: dev.deviceID, baseURL: dev.baseURL, serverName: "Local (dev token)",
                         tokenProvider: { dev.token }, signOut: {})
        } else {
            signedIn
        }
        #else
        signedIn
        #endif
    }

    @ViewBuilder private var signedIn: some View {
        switch auth.state {
        case .loggedIn(let identity):
            VaultLabHost(userID: identity.userID, deviceID: LabServer.deviceID, baseURL: auth.server.vaultBaseURL, serverName: auth.server.rawValue,
                         tokenProvider: { [auth] in await auth.accessToken() }, signOut: { [auth] in auth.logOut() })
                .id(identity.userID) // a fresh engine per identity
        default:
            LoginView(auth: auth)
        }
    }
}

#if DEBUG
struct DevSession: Sendable {
    let userID: UUID
    let deviceID: UUID
    let token: String
    let baseURL: URL

    static var fromEnvironment: DevSession? {
        let env = ProcessInfo.processInfo.environment
        guard let user = env["VAULTLAB_USER"].flatMap(UUID.init(uuidString:)),
              let device = env["VAULTLAB_DEVICE"].flatMap(UUID.init(uuidString:)),
              let token = env["VAULTLAB_TOKEN"], !token.isEmpty else { return nil }
        let base = env["VAULTLAB_URL"].flatMap(URL.init(string:)) ?? LabServer.local.vaultBaseURL
        return DevSession(userID: user, deviceID: device, token: token, baseURL: base)
    }
}
#endif

/// The dev host, shaped like a production one: the engine is built inert with
/// the Lab's token provider, runs only while this screen is up, and is wiped
/// on sign-out. Links (from a notification email, or `xcrun simctl openurl`)
/// go to the kit first.
struct VaultLabHost: View {
    let userID: UUID
    let serverName: String
    let signOut: @MainActor () -> Void
    @State private var engine: VaultEngine

    init(userID: UUID, deviceID: UUID, baseURL: URL, serverName: String,
         tokenProvider: @escaping @Sendable () async -> String?, signOut: @escaping @MainActor () -> Void) {
        self.userID = userID
        self.serverName = serverName
        self.signOut = signOut
        let config = VaultConfig(baseURL: baseURL, currentUserID: userID, deviceID: deviceID,
                                 tokenProvider: tokenProvider)
        _engine = State(initialValue: VaultEngine(config: config))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Library") {
                    NavigationLink {
                        VaultNotificationsView(engine: engine)
                    } label: {
                        LabeledContent("Notifications") {
                            if engine.unreadCount > 0 { Text("\(engine.unreadCount) new") }
                        }
                    }
                }
                serverSection
                accountSection
            }
            .navigationTitle("VaultLab")
            .navigationDestination(item: $engine.openNotificationID) { _ in
                VaultNotificationsView(engine: engine)
            }
            .refreshable { await engine.refresh() }
        }
        .onOpenURL { url in engine.open(Self.labLink(url, base: engine.config.baseURL)) }
        .task {
            engine.start()
            #if DEBUG
            // Automation: `VAULTLAB_OPEN` opens a link at launch, as if tapped
            // (`simctl openurl` stops at a system prompt).
            if let s = ProcessInfo.processInfo.environment["VAULTLAB_OPEN"], let url = URL(string: s) {
                engine.open(Self.labLink(url, base: engine.config.baseURL))
            }
            #endif
        }
        .onDisappear { engine.stop() }
    }

    /// `vaultlab://notifications/<id>` stands in for the email's
    /// `<APP_URL>/notifications/<id>` (the Lab has no universal links):
    /// `xcrun simctl openurl booted vaultlab://notifications/<id>`.
    static func labLink(_ url: URL, base: URL) -> URL {
        guard url.scheme == "vaultlab", let host = url.host() else { return url }
        return base.appending(path: host).appending(path: url.path())
    }

    private var serverSection: some View {
        Section("Server") {
            switch engine.status {
            case .idle, .loading:
                ProgressView()
            case .signedOut:
                Text("The server refused the token.").foregroundStyle(.secondary)
            case .failed(let message):
                Text(message).foregroundStyle(.red)
            case .ready:
                EmptyView()
            }
            if let info = engine.serverInfo {
                LabeledContent("Version", value: info.version)
                LabeledContent("Upload limit", value: info.maxUploadBytes.formatted(.byteCount(style: .file)))
                LabeledContent("Chunk size", value: info.uploadChunkBytes.formatted(.byteCount(style: .file)))
                LabeledContent("Signed URLs", value: "\(info.signedURLSeconds) s")
                ForEach(info.features.keys.sorted(), id: \.self) { key in
                    LabeledContent(key) {
                        Image(systemName: info.features[key] == true ? "checkmark.circle.fill" : "minus.circle")
                            .foregroundStyle(info.features[key] == true ? .green : .secondary)
                    }
                }
            }
        }
    }

    private var accountSection: some View {
        Section("Account") {
            LabeledContent("User ID") {
                Text(userID.uuidString.lowercased()).font(.caption.monospaced()).textSelection(.enabled)
            }
            LabeledContent("Server", value: serverName)
            // Sign-out wipes this account's local state (production hosts do the same).
            Button("Sign out", role: .destructive) {
                engine.wipeLocalStore()
                signOut()
            }
        }
    }
}
