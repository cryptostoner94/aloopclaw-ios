import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var state: AppState
    @State private var selection: Tab = .home
    @State private var pendingApprovals = 0

    enum Tab: Hashable {
        case home, chat, teammates, inbox, usage
    }

    var body: some View {
        TabView(selection: $selection) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(Tab.home)

            ChatView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(Tab.chat)

            TeammatesView()
                .tabItem { Label("Teammates", systemImage: "person.2.fill") }
                .tag(Tab.teammates)

            InboxView()
                .tabItem { Label("Inbox", systemImage: "tray.full.fill") }
                .badge(pendingApprovals)
                .tag(Tab.inbox)

            UsageView()
                .tabItem { Label("Usage", systemImage: "chart.bar.fill") }
                .tag(Tab.usage)
        }
        .tint(Theme.accent)
        .task {
            // Keeps the Inbox badge current while the app is open.
            while !Task.isCancelled {
                await refreshPendingApprovals()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
        .onChange(of: selection) { _, _ in
            Task { await refreshPendingApprovals() }
        }
    }

    private func refreshPendingApprovals() async {
        do {
            let envelope: ApprovalsEnvelope = try await state.api.get("/api/approvals")
            pendingApprovals = envelope.approvals.filter { $0.expiresInSeconds > 0 }.count
        } catch {
            // Leave the last known count; the Inbox tab shows its own error state.
        }
    }
}

// Shared navigation chrome for the five tabs.
struct TabScaffold<Content: View>: View {
    let title: String
    let displayMode: NavigationBarItem.TitleDisplayMode
    let content: Content
    @EnvironmentObject private var state: AppState

    init(title: String, displayMode: NavigationBarItem.TitleDisplayMode = .large, @ViewBuilder content: () -> Content) {
        self.title = title
        self.displayMode = displayMode
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()
                content
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(displayMode)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        if let actor = state.actor {
                            Section("\(actor.name)\n\(actor.email)") {
                                Text(actor.workspaceSlug)
                            }
                        }
                        Button {
                            Task { await state.signOut() }
                        } label: {
                            Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        AvatarView(name: state.actor?.name ?? "A", hue: 258, size: 30)
                    }
                    .accessibilityLabel("Account menu")
                }
            }
        }
    }
}
