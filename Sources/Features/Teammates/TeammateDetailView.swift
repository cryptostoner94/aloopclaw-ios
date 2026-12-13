import SwiftUI

struct TeammateDetailView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    let teammate: Teammate
    let runs: [Run]
    let onChanged: () -> Void

    @State private var showNewTask = false
    @State private var runRef: RunRef?
    @State private var showEdit = false
    @State private var showDeleteConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    private struct RunRef: Identifiable { let id: String }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        specs
                        instructionsCard
                        skillsCard
                        runsSection
                    }
                    .screenPadding()
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("Teammate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Theme.secondary)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            showEdit = true
                        } label: {
                            Label("Edit teammate", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete teammate", systemImage: "trash.fill")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(Theme.secondary)
                    }
                    .disabled(isDeleting)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    showNewTask = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("Run a task")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .background(Theme.bg.opacity(0.92))
            }
        }
        .sheet(isPresented: $showNewTask) {
            NewTaskView(template: nil, teammate: teammate) { run in
                onChanged()
                Task {
                    try? await Task.sleep(nanoseconds: 550_000_000)
                    runRef = RunRef(id: run.id)
                }
            }
            .environmentObject(state)
        }
        .sheet(item: $runRef) { ref in
            RunDetailView(runID: ref.id)
                .environmentObject(state)
        }
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showEdit) {
            EditTeammateView(teammate: teammate) { updated in
                onChanged()
                dismiss()
            }
            .environmentObject(state)
        }
        .confirmationDialog("Delete teammate?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task { await deleteTeammate() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Archiving \"\(teammate.name)\" removes it from your workspace. This cannot be undone.")
        }
        .alert(deleteError ?? "", isPresented: .constant(deleteError != nil), actions: {
            Button("OK") { deleteError = nil }
        }, message: { Text("") })
    }

    @MainActor
    private func deleteTeammate() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await state.api.deleteTeammate(teammate.id)
            onChanged()
            dismiss()
        } catch {
            deleteError = APIError.describe(error)
        }
    }
}

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 13) {
                AvatarView(name: teammate.name, hue: teammate.avatarHue ?? 0, size: 56)
                VStack(alignment: .leading, spacing: 5) {
                    Text(teammate.name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Theme.text)
                    HStack(spacing: 7) {
                        CategoryChip(category: teammate.category)
                        Text(teammate.permission.capitalized)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.tertiary)
                    }
                }
                Spacer()
            }
        }
        .cardStyle()
    }

    private var specs: some View {
        HStack(spacing: 10) {
            StatTile(label: "Runs", value: "\(teammate.runs)", caption: "all time")
            StatTile(label: "Budget", value: teammate.capLabel, caption: "per month")
            StatTile(
                label: "Tools",
                value: "\(toolCount)",
                caption: toolCount == 1 ? "enabled" : "enabled"
            )
        }
    }

    private var toolCount: Int {
        (teammate.browserTool ? 1 : 0) + (teammate.sshTool ? 1 : 0) + teammate.skillsList.filter(\.enabled).count
    }

    private var instructionsCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionHeader(title: "Instructions")
            Text(teammate.instructions.isEmpty ? "No standing instructions yet." : teammate.instructions)
                .font(.system(size: 13))
                .foregroundStyle(teammate.instructions.isEmpty ? Theme.secondary : Theme.text.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
        }
        .cardStyle()
    }

    private var skillsCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeader(title: "Capabilities")
            HStack(spacing: 7) {
                toolPill("safari", "Browser", on: teammate.browserTool)
                toolPill("terminal", "SSH", on: teammate.sshTool)
            }
            if !teammate.skillsList.isEmpty {
                DividerLine()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(teammate.skillsList) { skill in
                        HStack(spacing: 8) {
                            Image(systemName: skill.enabled ? "checkmark.seal.fill" : "xmark.seal")
                                .font(.system(size: 11))
                                .foregroundStyle(skill.enabled ? Theme.success : Theme.tertiary)
                            Text(skill.name)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(Theme.text.opacity(0.85))
                            Spacer()
                        }
                    }
                }
            }
        }
        .cardStyle()
    }

    private func toolPill(_ icon: String, _ label: String, on: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .medium))
            Text(label)
                .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(on ? Theme.success : Theme.tertiary)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background((on ? Theme.success : Theme.tertiary).opacity(0.12), in: Capsule())
    }

    private var runsSection: some View {
        VStack(alignment: .leading, spacing: 11) {
            SectionHeader(title: "Recent runs", subtitle: runs.isEmpty ? nil : "\(runs.count) in this session's view")

            if runs.isEmpty {
                EmptyStateView(
                    icon: "bolt.badge.clock",
                    title: "No runs yet",
                    message: "Start a task and this teammate's work will show up here.",
                    actionTitle: "Run a task"
                ) {
                    showNewTask = true
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(runs.prefix(10)) { run in
                        RunListCard(run: run) {
                            runRef = RunRef(id: run.id)
                        }
                    }
                }
            }
        }
    }
}
