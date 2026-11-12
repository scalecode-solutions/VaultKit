# VaultKit

Swift client for **mvVault**: Connect transport, `VaultEngine`, and the UI,
starting with notifications and the links mvVault's emails carry. The host
supplies identity and a token provider, and never logs in through the kit.
Swift 6, iOS 26.

## Using it

- **`VaultConfig(baseURL:currentUserID:deviceID:tokenProvider:appURL:)`** is
  the injection seam. `deviceID` is a UUID the host makes once per install;
  it goes on every call as `X-Vault-Device-Id`, which ties the calls to one
  device session on the server. `appURL` is the server's `APP_URL` (defaults
  to `baseURL`).
- **`VaultEngine`** is `@MainActor @Observable`. The host calls `start()` when
  the vault screen is shown, `stop()` when it goes away, and
  `wipeLocalStore()` on sign-out.
- **`engine.open(_ url:)`** takes any incoming URL. It handles
  `<APP_URL>/notifications/<id>` (the link in a notification email) and
  returns false for anything else, so the host can route it on.
  `VaultLink(url:appURL:)` is the parser on its own.
- **`VaultNotificationsView(engine:)`** lists notifications, newest first, with
  read/unread swipes and "Read all". Push it inside the host's navigation
  stack. A link the engine opened is scrolled to and highlighted.
- `VaultTransport` is a protocol, so tests and previews can fake the server.
  Refusals come back as `VaultTransportError.rpc(code:reason:message:)`, where
  `reason` is mvVault's machine reason (`NOTIFICATION_NOT_FOUND`, …); a
  refused token is `.notAuthenticated`.
- `VaultDevAuth` signs a dev user in against a **standalone** mvVault
  (`AUTH_MODE=standalone`, `DEV_AUTH=1`). It is for labs and tests; a
  production host signs in through mvServer.
- Every generated client and message is public (`Vault_V1_…`), for calls the
  kit doesn't wrap yet.

## Demo app

`Demo/VaultLab` (xcodegen: `cd Demo && xcodegen generate`) is a standalone
harness. **Local** signs a dev user in through mvVault's own compose stack
(`docker compose up -d --build` in mvVault, with `DEV_AUTH=1`) at
`http://localhost:6093`; on a real phone, enter the Mac's address on the login
screen. **Production** signs in with an mvchat account through MvAuth and talks
to `https://vault.mvchat.app`.

It hosts the kit the way a production host does. Links:
`xcrun simctl openurl booted vaultlab://notifications/<id>` stands in for the
email's link. Debug builds skip the login screen when `VAULTLAB_USER`,
`VAULTLAB_DEVICE` (the device the token was minted for) and `VAULTLAB_TOKEN`
are set (`VAULTLAB_URL` optionally), and `VAULTLAB_OPEN` opens a link at
launch.

## Development

- Tests: `xcodebuild test -scheme VaultKit -destination 'platform=iOS Simulator,name=…'`.
- Generated code in `Sources/VaultKit/Generated` comes from mvVault:
  `buf generate --template buf.gen.swift.yaml` (run in `../mvVault`). The
  plugin versions there are pinned; this package's minimum runtime versions
  match them.
- Versions are tags (`0.1.0`); hosts pin "Up to Next Major".
