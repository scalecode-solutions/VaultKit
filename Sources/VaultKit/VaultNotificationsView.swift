import SwiftUI

/// The signed-in user's notifications, newest first. Push it inside the
/// host's navigation stack. A link the engine opened (`engine.open(_:)`)
/// scrolls to and highlights its notification.
public struct VaultNotificationsView: View {
    let engine: VaultEngine

    public init(engine: VaultEngine) {
        self.engine = engine
    }

    public var body: some View {
        ScrollViewReader { proxy in
            List {
                if engine.notifications.isEmpty {
                    ContentUnavailableView("No notifications", systemImage: "bell",
                                           description: Text("Album invites and new photos in shared albums show up here."))
                }
                ForEach(engine.notifications) { n in
                    row(n)
                        .id(n.id)
                        .listRowBackground(n.id == engine.openNotificationID ? Color.accentColor.opacity(0.15) : nil)
                        .swipeActions {
                            Button(n.isRead ? "Unread" : "Read") {
                                Task { await engine.setRead(n.id, !n.isRead) }
                            }
                        }
                }
            }
            .navigationTitle("Notifications")
            .toolbar {
                if engine.unreadCount > 0 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Read all") { Task { await engine.markAllRead() } }
                    }
                }
            }
            .refreshable { await engine.refresh() }
            .onChange(of: engine.openNotificationID, initial: true) { _, id in
                guard let id else { return }
                withAnimation { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func row(_ n: VaultNotification) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: n.kind == .albumInvite ? "person.2" : "photo.on.rectangle")
                .foregroundStyle(n.isRead ? Color.secondary : Color.accentColor)
            VStack(alignment: .leading, spacing: 4) {
                Text(n.title)
                    .font(.body.weight(n.isRead ? .regular : .semibold))
                if n.kind == .albumUpdate, !n.assetIDs.isEmpty {
                    Text("^[\(n.assetIDs.count) item](inflect: true)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text(n.createdAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
