import Foundation
import Network
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    enum Phase: Equatable {
        case booting
        case signedOut
        case signedIn
    }

    @Published private(set) var phase: Phase = .booting
    @Published private(set) var actor: Actor?
    @Published private(set) var isOffline = false
    @Published var bootstrapError: String?

    let api = APIClient.shared

    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "ai.aloopclaw.network")

    init() {
        if ProcessInfo.processInfo.arguments.contains("--uitest-fresh") {
            HTTPCookieStorage.shared.removeCookies(since: .distantPast)
            for key in UserDefaults.standard.dictionaryRepresentation().keys
            where key.hasPrefix("chat.history.") || key == "lastEmail" || key == "lastName" {
                UserDefaults.standard.removeObject(forKey: key)
            }
            if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
                try? FileManager.default.removeItem(at: support.appendingPathComponent("Chats", isDirectory: true))
            }
        }

        monitor.pathUpdateHandler = { [weak self] path in
            let offline = path.status != .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isOffline != offline { self.isOffline = offline }
            }
        }
        monitor.start(queue: monitorQueue)
    }

    deinit {
        monitor.cancel()
    }

    var displayName: String {
        actor?.name ?? UserDefaults.standard.string(forKey: "lastName") ?? "there"
    }

    var lastEmail: String {
        UserDefaults.standard.string(forKey: "lastEmail") ?? ""
    }

    func bootstrap() async {
        bootstrapError = nil
        do {
            let envelope: SessionEnvelope = try await api.get("/api/auth/session")
            actor = envelope.actor
            remember(envelope.actor)
            phase = .signedIn
        } catch APIError.unauthorized {
            phase = .signedOut
        } catch {
            bootstrapError = APIError.describe(error)
            phase = .signedOut
        }
    }

    func retryBootstrap() async {
        phase = .booting
        await bootstrap()
    }

    func signIn(email: String, password: String) async throws {
        let request = SignInRequest(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        let envelope: SessionEnvelope = try await api.post("/api/auth/session", body: request)
        actor = envelope.actor
        remember(envelope.actor)
        bootstrapError = nil
        phase = .signedIn
    }

    func signUp(name: String, email: String, password: String) async throws {
        let request = SignUpRequest(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        let _: SignupEnvelope = try await api.post("/api/auth/signup", body: request)
        let envelope: SessionEnvelope = try await api.get("/api/auth/session")
        actor = envelope.actor
        remember(envelope.actor)
        bootstrapError = nil
        phase = .signedIn
    }

    func signOut() async {
        try? await api.send("DELETE", "/api/auth/session")
        HTTPCookieStorage.shared.cookies?.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        actor = nil
        phase = .signedOut
    }

    private func remember(_ actor: Actor) {
        UserDefaults.standard.set(actor.email, forKey: "lastEmail")
        UserDefaults.standard.set(actor.name, forKey: "lastName")
    }
}
