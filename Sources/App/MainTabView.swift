import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var state: AppState
    @State private var selection: Tab = .home

    enum Tab: Hashable {
        case home, chat, teammates, inbox, usage, memory, connectors, templates, terminal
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
                .tag(Tab.inbox)

            UsageView()
                .tabItem { Label("Usage", systemImage: "chart.bar.fill") }
                .tag(Tab.usage)

            MemoryView()
                .tabItem { Label("Memory", systemImage: "brain.head.profile") }
                .tag(Tab.memory)

            ConnectorsView()
                .tabItem { Label("Connectors", systemImage: "link.circle") }
                .tag(Tab.connectors)

            TemplatesView()
                .tabItem { Label("Templates", systemImage: "doc.on.doc") }
                .tag(Tab.templates)

            TerminalView()
                .tabItem { Label("Terminal", systemImage: "terminal") }
                .tag(Tab.terminal)
        }
        .tint(Theme.accent)
    }
}

// Shared navigation chrome for the five tabs.
struct TabScaffold<Content: View>: View {
    let title: String
    let content: Content
    @EnvironmentObject private var state: AppState

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()
                content
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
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
