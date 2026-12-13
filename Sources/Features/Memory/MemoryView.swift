import SwiftUI

struct MemoryView: View {
    @EnvironmentObject private var state: AppState

    @State private var items: [MemoryItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String? = nil
    @State private var newContent = ""
    @State private var newKind = "note"
    @State private var isCreating = false

    private let kinds = ["note", "fact", "preference", "decision"]

    var body: some View {
        TabScaffold(title: "Memory") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    // Create memory
                    Group {
                        fieldLabel("Add memory")
                        HStack(spacing: 8) {
                            TextField("What should AloopClaw remember?", text: $newContent)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text)
                                .textInputAutocapitalization(.sentences)

                            Picker("Kind", selection: $newKind) {
                                ForEach(kinds, id: \.self) { kind in
                                    Text(kind.capitalized).tag(kind)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 110)

                            Button {
                                Task { await createMemory() }
                            } label: {
                                if isCreating {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "plus")
                                        .font(.system(size: 13, weight: .bold))
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                            .disabled(newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isCreating)
                        }

                        if let errorMessage {
                            ErrorBanner(message: errorMessage)
                        }
                    }

                    // Memory list
                    if isLoading && items.isEmpty {
                        LoadingList(rows: 3)
                            .padding(.top, 6)
                    } else if let errorMessage, items.isEmpty {
                        EmptyStateView(
                            icon: "brain",
                            title: "Memory couldn't load",
                            message: errorMessage,
                            actionTitle: "Try again"
                        ) {
                            Task { await load() }
                        }
                    } else {
                        if let errorMessage {
                            ErrorBanner(message: errorMessage) {
                                Task { await load() }
                            }
                        }

                        if items.isEmpty {
                            EmptyStateView(
                                icon: "brain.head.profile",
                                title: "No memories yet",
                                message: "Add memories below. Teammates can recall them across conversations."
                            )
                            .padding(.top, 6)
                        } else {
                            SectionHeader(title: "Saved memories", subtitle: "\(items.count) item\(items.count == 1 ? "" : "s")")
                                .padding(.top, 4)

                            ForEach(items) { item in
                                MemoryRow(item: item) {
                                    Task { await deleteMemory(item.id) }
                                }
                            }
                        }
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
            .task {
                if items.isEmpty { await load() }
            }
        }
    }

    private func fieldLabel(_ value: String) -> some View {
        Text(value.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(Theme.tertiary)
            .padding(.bottom, -8)
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            items = try await state.api.getMemory(limit: 100)
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
        isLoading = false
    }

    @MainActor
    private func createMemory() async {
        guard !newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }

        do {
            let item = try await state.api.postMemory(text: newContent.trimmingCharacters(in: .whitespacesAndNewlines), kind: newKind)
            items.insert(item, at: 0)
            newContent = ""
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
    }

    @MainActor
    private func deleteMemory(_ id: String) async {
        do {
            try await state.api.deleteMemory(id: id)
            items.removeAll { $0.id == id }
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
    }
}

struct MemoryRow: View {
    let item: MemoryItem
    let onDelete: () -> Void

    @State private var showDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.accent.opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: "brain")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accentBright)
                }

                VStack(alignment: .leading, spacing: 4) {
                    if let kind = item.kind, !kind.isEmpty {
                        Text(kind.capitalized)
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(Theme.categoryColor(kind))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.categoryColor(kind).opacity(0.12), in: Capsule())
                    }

                    Text(item.content)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(nil)
                }

                Spacer(minLength: 8)

                Text(Formatters.ago(item.createdAt))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                    .multilineTextAlignment(.trailing)
            }

            HStack {
                Spacer()
                Button {
                    showDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.danger)
                }
                .buttonStyle(.plain)
                .confirmationDialog("Delete memory?", isPresented: $showDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        onDelete()
                    }
                    Button("Cancel", role: .cancel) { }
                } message: {
                    Text("This memory will be removed and teammates won't be able to recall it.")
                }
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memory: \(item.content.prefix(80))")
        .accessibilityHint("Double tap to view, swipe to delete")
    }
}
