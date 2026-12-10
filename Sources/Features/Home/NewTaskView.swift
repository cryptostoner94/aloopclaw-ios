import SwiftUI

struct NewTaskView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    let template: Template?
    let teammate: Teammate?
    var initialTitle: String = ""
    var initialInstructions: String = ""
    let onCreated: (Run) -> Void

    @State private var teammates: [Teammate] = []
    @State private var selectedAgentID: String?
    @State private var title = ""
    @State private var instructions = ""
    @State private var recipient = ""
    @State private var runImmediately = true
    @State private var isLoading = true
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var selectedAgent: Teammate? {
        teammates.first { $0.id == selectedAgentID }
    }

    private var needsRecipient: Bool {
        guard let template else { return false }
        let haystack = [template.name, template.blurb ?? "", template.instructions ?? ""]
            .joined(separator: " ")
            .lowercased()
        return template.category == "INBOX" || haystack.contains("email") || haystack.contains("mail") || haystack.contains("send")
    }

    private var canSubmit: Bool {
        selectedAgent != nil && title.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let template {
                            templateBanner(template)
                        }

                        if isLoading {
                            LoadingList(rows: 2)
                        } else if teammates.isEmpty {
                            EmptyStateView(
                                icon: "person.2.badge.plus",
                                title: "No teammate to run",
                                message: "Create a teammate in the Teammates tab first, then start a task."
                            )
                        } else {
                            if let errorMessage {
                                ErrorBanner(message: errorMessage)
                            }

                            fieldLabel("Teammate")
                            teammatePicker

                            fieldLabel("Task title")
                            textField("What should ship?", text: $title)

                            fieldLabel("Instructions")
                            instructionsEditor

                            if needsRecipient {
                                fieldLabel("Recipient email")
                                textField("name@company.com", text: $recipient, keyboard: .emailAddress)
                                Text("This address is passed to the send tool. The run title is never used as a recipient.")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.tertiary)
                            }

                            Toggle(isOn: $runImmediately) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Run immediately")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                    Text("Off means the run waits in your Inbox for a decision.")
                                        .font(.caption2)
                                        .foregroundStyle(Theme.secondary)
                                }
                            }
                            .tint(Theme.accent)
                            .padding(14)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))

                            Button {
                                submit()
                            } label: {
                                if isSubmitting {
                                    ProgressView().tint(.white)
                                } else {
                                    Text(runImmediately ? "Run task" : "Queue for approval")
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                            .disabled(!canSubmit)
                            .accessibilityIdentifier("runTaskSubmit")
                            .padding(.top, 4)
                        }
                    }
                    .padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.secondary)
                }
            }
            .toolbarBackground(Theme.bg, for: .navigationBar)
        }
        .task { await loadTeammates() }
        .presentationDragIndicator(.visible)
    }

    private func templateBanner(_ template: Template) -> some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(Theme.categoryColor(template.category).opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: Theme.icon(for: template.icon))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.categoryColor(template.category))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(template.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text("Template · \(template.permission.capitalized)")
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
        }
        .cardStyle(padding: 12)
    }

    private var teammatePicker: some View {
        Menu {
            ForEach(teammates) { mate in
                Button {
                    selectedAgentID = mate.id
                } label: {
                    Label(mate.name, systemImage: selectedAgentID == mate.id ? "checkmark.circle.fill" : "circle")
                }
            }
        } label: {
            HStack(spacing: 11) {
                if let selectedAgent {
                    AvatarView(name: selectedAgent.name, hue: selectedAgent.avatarHue, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(selectedAgent.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Text("\(selectedAgent.category.capitalized) · \(selectedAgent.permission.capitalized)")
                            .font(.caption2)
                            .foregroundStyle(Theme.secondary)
                    }
                } else {
                    Text("Choose a teammate")
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            .padding(13)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        }
    }

    private var instructionsEditor: some View {
        ZStack(alignment: .topLeading) {
            if instructions.isEmpty {
                Text("What should the teammate do, and what does good look like?")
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
                .frame(minHeight: 130)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }

    private func textField(_ placeholder: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress ? .never : .sentences)
            .autocorrectionDisabled(keyboard == .emailAddress)
            .font(.system(size: 15))
            .foregroundStyle(Theme.text)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }

    private func fieldLabel(_ value: String) -> some View {
        Text(value.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(Theme.tertiary)
            .padding(.bottom, -8)
    }

    private func loadTeammates() async {
        isLoading = true
        do {
            let envelope: TeammatesEnvelope = try await state.api.get("/api/teammates")
            teammates = envelope.teammates
            if let teammate {
                selectedAgentID = teammate.id
            } else {
                selectedAgentID = teammates.first?.id
            }
            if title.isEmpty, !initialTitle.isEmpty { title = initialTitle }
            if instructions.isEmpty, !initialInstructions.isEmpty { instructions = initialInstructions }
            if let template {
                if title.isEmpty { title = template.name }
                if instructions.isEmpty { instructions = template.instructions ?? template.blurb ?? "" }
            }
        } catch {
            errorMessage = APIError.describe(error)
        }
        isLoading = false
    }

    private func submit() {
        guard canSubmit, let agent = selectedAgent else { return }
        if needsRecipient && !Self.isValidEmail(recipient) {
            errorMessage = "Enter the real recipient's email address before running."
            return
        }

        errorMessage = nil
        isSubmitting = true

        var finalInstructions = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        if needsRecipient {
            finalInstructions += "\n\nDeliver the email to \(recipient.trimmingCharacters(in: .whitespacesAndNewlines))."
        }

        let request = CreateTaskRequest(
            agentId: agent.id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            instructions: finalInstructions,
            bulkContext: "",
            requireApproval: !runImmediately
        )

        Task {
            do {
                let envelope: RunEnvelope = try await state.api.post("/api/tasks", body: request)
                isSubmitting = false
                onCreated(envelope.run)
                dismiss()
            } catch {
                isSubmitting = false
                errorMessage = APIError.describe(error)
            }
        }
    }

    private static func isValidEmail(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = trimmed.firstIndex(of: "@"), at != trimmed.startIndex else { return false }
        let domain = trimmed[trimmed.index(after: at)...]
        return domain.contains(".") && !domain.hasPrefix(".") && !domain.hasSuffix(".") && !trimmed.contains(" ")
    }
}
