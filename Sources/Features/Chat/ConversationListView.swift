import SwiftUI

struct ConversationListView: View {
    @ObservedObject var chat: ChatViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var renaming: Conversation?
    @State private var renameText = ""
    @State private var confirmClearAll = false

    private var results: [Conversation] { chat.filtered(query) }
    private var pinned: [Conversation] { results.filter(\.pinned) }
    private var recent: [Conversation] { results.filter { !$0.pinned } }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()

                if chat.conversations.isEmpty {
                    EmptyStateView(
                        icon: "bubble.left.and.bubble.right",
                        title: "No chats yet",
                        message: "Your conversations are saved on this device and show up here.",
                        actionTitle: "Start a chat"
                    ) {
                        chat.startNewConversation()
                        dismiss()
                    }
                    .padding(20)
                } else if results.isEmpty {
                    EmptyStateView(
                        icon: "magnifyingglass",
                        title: "No matches",
                        message: "No chat mentions “\(query)”."
                    )
                    .padding(20)
                } else {
                    List {
                        if !pinned.isEmpty {
                            Section("Pinned") { rows(pinned) }
                        }
                        if !recent.isEmpty {
                            Section(pinned.isEmpty ? "Recent" : "Others") { rows(recent) }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Chats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search chats")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        chat.startNewConversation()
                        dismiss()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .disabled(chat.isSending)
                    .accessibilityLabel("New chat")
                }
                ToolbarItem(placement: .bottomBar) {
                    if !chat.conversations.isEmpty {
                        Button("Delete all chats", role: .destructive) { confirmClearAll = true }
                            .font(.footnote)
                            .foregroundStyle(Theme.danger)
                    }
                }
            }
            .confirmationDialog("Delete all chats?", isPresented: $confirmClearAll, titleVisibility: .visible) {
                Button("Delete all", role: .destructive) { chat.deleteAll() }
            } message: {
                Text("Every conversation in this workspace is removed from this device.")
            }
            .alert("Rename chat", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Title", text: $renameText)
                Button("Save") {
                    if let renaming { chat.rename(renaming.id, to: renameText) }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
        }
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func rows(_ items: [Conversation]) -> some View {
        ForEach(items) { conversation in
            Button {
                chat.select(conversation.id)
                dismiss()
            } label: {
                row(conversation)
            }
            .listRowBackground(conversation.id == chat.currentID ? Theme.accent.opacity(0.14) : Theme.card)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    withAnimation { chat.delete(conversation.id) }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .swipeActions(edge: .leading) {
                Button {
                    withAnimation { chat.togglePin(conversation.id) }
                } label: {
                    Label(conversation.pinned ? "Unpin" : "Pin", systemImage: conversation.pinned ? "pin.slash" : "pin")
                }
                .tint(Theme.accent)
            }
            .contextMenu {
                Button {
                    renameText = conversation.title
                    renaming = conversation
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                Button {
                    chat.togglePin(conversation.id)
                } label: {
                    Label(conversation.pinned ? "Unpin" : "Pin", systemImage: conversation.pinned ? "pin.slash" : "pin")
                }
                ShareLink(item: conversation.transcript()) {
                    Label("Share transcript", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) {
                    chat.delete(conversation.id)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if conversation.pinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.accentBright)
                }
                Text(conversation.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(Formatters.ago(conversation.updatedAt))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.tertiary)
            }
            Text(conversation.preview)
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondary)
                .lineLimit(2)
            Text("\(conversation.messages.count) message\(conversation.messages.count == 1 ? "" : "s")")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
