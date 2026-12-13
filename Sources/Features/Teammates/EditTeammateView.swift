import SwiftUI

struct EditTeammateView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    let teammate: Teammate
    let onUpdated: (Teammate) -> Void

    @State private var name: String
    @State private var category: String
    @State private var permission: String
    @State private var instructions: String
    @State private var monthlyCap: Double
    @State private var browserTool: Bool
    @State private var sshTool: Bool
    @State private var skills: String
    @State private var isWorking = false
    @State private var errorMessage: String?

    private let categories = ["RESEARCH", "INBOX", "CODE", "OPS", "CONTENT", "FINANCE"]
    private let permissions = ["READ", "DRAFT", "WRITE", "SEND", "ADMIN"]

    init(teammate: Teammate, onUpdated: @escaping (Teammate) -> Void) {
        self.teammate = teammate
        self.onUpdated = onUpdated
        _name = State(initialValue: teammate.name)
        _category = State(initialValue: teammate.category)
        _permission = State(initialValue: teammate.permission)
        _instructions = State(initialValue: teammate.instructions)
        _monthlyCap = State(initialValue: Double(teammate.monthlyCapMicro) / 1_000_000)
        _browserTool = State(initialValue: teammate.browserTool)
        _sshTool = State(initialValue: teammate.sshTool)
        _skills = State(initialValue: teammate.skillsList.map { $0.name }.joined(separator: ", "))
    }

    private var canSubmit: Bool {
        name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
            && instructions.trimmingCharacters(in: .whitespacesAndNewlines).count >= 10
            && !isWorking
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Group {
                            if let errorMessage {
                                ErrorBanner(message: errorMessage)
                            }

                            fieldLabel("Name")
                            input("e.g. Inbox Triage", text: $name, icon: "person")

                            fieldLabel("Category")
                            categoryPicker

                            fieldLabel("Permission")
                            permissionPicker
                            Text(permissionNote)
                                .font(.caption2)
                                .foregroundStyle(Theme.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Group {
                            fieldLabel("Standing instructions")
                            instructionsEditor
                            Text("\(instructions.count) characters · at least 10")
                                .font(.caption2)
                                .foregroundStyle(instructions.count >= 10 ? Theme.tertiary : Theme.warning)

                            fieldLabel("Monthly budget cap")
                            capControl
                        }

                        fieldLabel("Tools")
                        VStack(spacing: 0) {
                            toggleRow(
                                icon: "safari",
                                title: "Browser",
                                detail: "Research and read pages on the web.",
                                isOn: $browserTool
                            )
                            DividerLine().padding(.leading, 42)
                            toggleRow(
                                icon: "terminal",
                                title: "SSH",
                                detail: "Reach servers you have already connected.",
                                isOn: $sshTool
                            )
                        }
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )

                        fieldLabel("Skills")
                        input("web-search, docs, email — comma separated", text: $skills, icon: "sparkles")

                        Button {
                            submit()
                        } label: {
                            if isWorking {
                                ProgressView().tint(.white)
                            } else {
                                Text("Save changes")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!canSubmit)
                        .padding(.top, 4)

                        Text("Changes are saved to the backend immediately. The budget cap stops a teammate before it can overspend.")
                            .font(.caption2)
                            .foregroundStyle(Theme.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Edit teammate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var permissionNote: String {
        switch permission {
        case "READ": return "Can look things up. Cannot change or send anything."
        case "DRAFT": return "Can prepare work for you to review. Nothing ships on its own."
        case "WRITE": return "Can make changes inside tools you've connected."
        case "SEND": return "Can send messages and email from your connected accounts."
        case "ADMIN": return "Full control, including destructive actions. Use sparingly."
        default: return ""
        }
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { value in
                    Button {
                        category = value
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Theme.categoryColor(value))
                                .frame(width: 6, height: 6)
                            Text(value.capitalized)
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(category == value ? Theme.text : Theme.secondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(
                            category == value ? Theme.categoryColor(value).opacity(0.18) : Theme.card,
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(category == value ? Theme.categoryColor(value).opacity(0.5) : Theme.stroke, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var permissionPicker: some View {
        HStack(spacing: 6) {
            ForEach(permissions, id: \.self) { value in
                Button {
                    permission = value
                } label: {
                    Text(value.capitalized)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(permission == value ? .white : Theme.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(permission == value ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var capControl: some View {
        VStack(spacing: 10) {
            HStack {
                Text(String(format: "$%.0f", monthlyCap))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("per month")
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                Spacer()
            }
            Slider(value: $monthlyCap, in: 0...50, step: 1)
                .tint(Theme.accent)
            HStack {
                Text("$0").font(.caption2).foregroundStyle(Theme.tertiary)
                Spacer()
                Text("$50").font(.caption2).foregroundStyle(Theme.tertiary)
            }
        }
        .cardStyle(padding: 14)
    }

    private var instructionsEditor: some View {
        ZStack(alignment: .topLeading) {
            if instructions.isEmpty {
                Text("What is this teammate responsible for? What does good output look like? What should it never do?")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 15)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $instructions)
                .font(.system(size: 14))
                .foregroundStyle(Theme.text)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 140)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
    }

    private func toggleRow(icon: String, title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accentBright)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.text)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .tint(Theme.accent)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func input(_ placeholder: String, text: Binding<String>, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Theme.tertiary)
                .frame(width: 18)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .foregroundStyle(Theme.text)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
    }

    private func fieldLabel(_ value: String) -> some View {
        Text(value.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(Theme.tertiary)
            .padding(.bottom, -8)
    }

    private func submit() {
        guard canSubmit else { return }
        isWorking = true
        errorMessage = nil

        let skillList = skills
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let request = APIClient.PatchTeammateRequest(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            category: category,
            permission: permission,
            instructions: instructions.trimmingCharacters(in: .whitespacesAndNewlines),
            monthlyCapUsd: monthlyCap,
            browserTool: browserTool,
            sshTool: sshTool,
            skills: skillList.isEmpty ? nil : skillList
        )

        Task {
            do {
                let updated: Teammate = try await state.api.patchTeammate(teammate.id, body: request)
                isWorking = false
                onUpdated(updated)
                dismiss()
            } catch {
                if let apiError = error as? APIError, apiError == .unauthorized {
                    await state.bootstrap()
                }
                errorMessage = APIError.describe(error)
                isWorking = false
            }
        }
    }
}
