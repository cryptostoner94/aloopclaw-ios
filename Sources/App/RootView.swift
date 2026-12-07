import SwiftUI

struct RootView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ZStack {
            ScreenBackground()

            switch state.phase {
            case .booting:
                SplashView()
            case .signedOut:
                if let error = state.bootstrapError {
                    BootstrapErrorView(message: error) {
                        Task { await state.retryBootstrap() }
                    } continueOffline: {
                        state.bootstrapError = nil
                    }
                } else {
                    SignInView()
                }
            case .signedIn:
                MainTabView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: state.phase)
        .task {
            if state.phase == .booting {
                await state.bootstrap()
            }
        }
    }
}

struct SplashView: View {
    var body: some View {
        VStack(spacing: 18) {
            OrbView(size: 76)
            Text("AloopClaw")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
            ProgressView()
                .tint(Theme.secondary)
                .padding(.top, 4)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("AloopClaw is starting")
    }
}

struct BootstrapErrorView: View {
    let message: String
    let retry: () -> Void
    let continueOffline: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(Theme.warning.opacity(0.12))
                    .frame(width: 76, height: 76)
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Theme.warning)
            }

            VStack(spacing: 8) {
                Text("Can't reach AloopClaw")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.text)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 10) {
                Button("Try again", action: retry)
                    .buttonStyle(PrimaryButtonStyle())
                Button("Sign in anyway", action: continueOffline)
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .padding(26)
        .frame(maxWidth: 420)
        .screenPadding()
    }
}
