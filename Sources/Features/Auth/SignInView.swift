import SwiftUI

struct SignInView: View {
    @EnvironmentObject private var state: AppState
    @State private var email = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var showSignUp = false
    @FocusState private var focused: Field?

    private enum Field { case email, password }

    private var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty && !isWorking
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                header
                form
                footer
            }
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.top, 54)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $showSignUp) {
            SignUpView()
                .environmentObject(state)
        }
        .onAppear {
            if email.isEmpty {
                let saved = state.lastEmail
                let baked = Bundle.main.object(forInfoDictionaryKey: "ALOOP_PREFILL_EMAIL") as? String ?? ""
                email = saved.isEmpty ? baked : saved
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            OrbView(size: 66)
            VStack(alignment: .leading, spacing: 8) {
                Text("AloopClaw")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("Your teammates, your accounts,\none inbox.")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var form: some View {
        VStack(spacing: 14) {
            if let errorMessage {
                ErrorBanner(message: errorMessage)
                    .transition(.opacity)
            }

            VStack(spacing: 0) {
                fieldRow(icon: "envelope") {
                    TextField("Email", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focused = .password }
                }

                DividerLine().padding(.leading, 42)

                fieldRow(icon: "lock") {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .focused($focused, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { submit() }
                }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )

            Button {
                submit()
            } label: {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Text("Sign in")
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(!canSubmit)
            .accessibilityLabel(isWorking ? "Signing in" : "Sign in")
            .accessibilityIdentifier("signInSubmit")
        }
        .animation(.easeInOut(duration: 0.2), value: errorMessage)
    }

    private var footer: some View {
        VStack(spacing: 14) {
            HStack(spacing: 5) {
                Text("New to AloopClaw?")
                    .foregroundStyle(Theme.secondary)
                Button("Create an account") { showSignUp = true }
                    .foregroundStyle(Theme.accentBright)
                    .fontWeight(.semibold)
            }
            .font(.footnote)

            Text("Teammates act on the accounts you connect. You stay in control of what ships.")
                .font(.caption)
                .foregroundStyle(Theme.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fieldRow<Content: View>(icon: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.tertiary)
                .frame(width: 20)
            content()
                .font(.system(size: 16))
                .foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 16)
    }

    private func submit() {
        guard canSubmit else { return }
        focused = nil
        errorMessage = nil
        isWorking = true
        let emailValue = email.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            do {
                try await state.signIn(email: emailValue, password: password)
                isWorking = false
            } catch APIError.unauthorized {
                errorMessage = "That email and password don't match an AloopClaw account."
                isWorking = false
            } catch {
                errorMessage = APIError.describe(error)
                isWorking = false
            }
        }
    }
}

struct SignUpView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @FocusState private var focused: Field?

    private enum Field { case name, email, password, confirm }

    private var validation: String? {
        if name.trimmingCharacters(in: .whitespaces).count < 2 { return "Tell us your name." }
        if !email.contains("@") || !email.contains(".") { return "Enter a valid email address." }
        if password.count < 10 { return "Use at least 10 characters for your password." }
        if password != confirm { return "Those passwords don't match." }
        return nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Create your workspace")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Theme.text)
                        Text("One workspace, five teammates' worth of leverage. You can invite people later.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let errorMessage {
                            ErrorBanner(message: errorMessage)
                        }

                        input("Name", text: $name, field: .name, icon: "person")
                        input("Work email", text: $email, field: .email, icon: "envelope", keyboard: .emailAddress)
                        secureInput("Password (10+ characters)", text: $password, field: .password)
                        secureInput("Confirm password", text: $confirm, field: .confirm)

                        if let validation, !name.isEmpty || !email.isEmpty || !password.isEmpty {
                            Text(validation)
                                .font(.caption)
                                .foregroundStyle(Theme.warning)
                        }

                        Button {
                            submit()
                        } label: {
                            if isWorking {
                                ProgressView().tint(.white)
                            } else {
                                Text("Create account")
                            }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isWorking || validation != nil)
                        .accessibilityIdentifier("signUpSubmit")
                        .padding(.top, 4)

                        Text("By creating an account you agree to use AloopClaw only with accounts you're allowed to connect.")
                            .font(.caption2)
                            .foregroundStyle(Theme.tertiary)
                    }
                    .padding(22)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(Theme.secondary)
                }
            }
            .toolbarBackground(Theme.bg, for: .navigationBar)
        }
        .presentationDragIndicator(.visible)
    }

    private func input(_ placeholder: String, text: Binding<String>, field: Field, icon: String, keyboard: UIKeyboardType = .default) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Theme.tertiary)
                .frame(width: 18)
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(field == .name ? .words : .never)
                .autocorrectionDisabled()
                .textContentType(field == .email ? .username : .name)
                .focused($focused, equals: field)
                .foregroundStyle(Theme.text)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }

    private func secureInput(_ placeholder: String, text: Binding<String>, field: Field) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "lock")
                .foregroundStyle(Theme.tertiary)
                .frame(width: 18)
            SecureField(placeholder, text: text)
                .textContentType(.newPassword)
                .focused($focused, equals: field)
                .foregroundStyle(Theme.text)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
    }

    private func submit() {
        guard validation == nil, !isWorking else { return }
        focused = nil
        errorMessage = nil
        isWorking = true
        Task {
            do {
                try await state.signUp(name: name, email: email, password: password)
                isWorking = false
                dismiss()
            } catch APIError.unauthorized {
                errorMessage = "The account was created but the session couldn't start. Try signing in."
                isWorking = false
            } catch {
                errorMessage = APIError.describe(error)
                isWorking = false
            }
        }
    }
}
