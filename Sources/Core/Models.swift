import Foundation

// MARK: - Auth

struct Actor: Codable, Equatable {
    let userId: String
    let email: String
    let name: String
    let isAdmin: Bool
    let workspaceId: String
    let workspaceSlug: String
    let plan: String
}

struct SessionEnvelope: Codable { let actor: Actor }

struct SignupUser: Codable { let id: String; let email: String; let name: String }
struct SignupWorkspace: Codable { let id: String; let slug: String }
struct SignupEnvelope: Codable { let user: SignupUser; let workspace: SignupWorkspace }

// MARK: - Profile

struct Profile: Codable {
    let userId: String
    let name: String
    let email: String
    let isAdmin: Bool
    let avatarInitials: String
}

struct ProfileWorkspace: Codable {
    let id: String
    let name: String
    let slug: String
    let plan: String
    let adminFree: Bool
    let capMicro: Int
    let cap: String
    let spentMicro: Int
    let spent: String
}

struct ProfileCounts: Codable {
    let teammates: Int
    let pendingApprovals: Int
    let connections: Int
}

struct Connection: Codable, Identifiable {
    let key: String
    let label: String
    let kind: String
    let requiredFor: String?
    let setup: String?
    let status: String
    var id: String { key }
    var isConnected: Bool { status == "connected" }
}

struct OnboardingState: Codable {
    let needsTeammate: Bool
    let needsConnection: Bool
    let ready: Bool
}

struct ProfileEnvelope: Codable {
    let profile: Profile
    let workspace: ProfileWorkspace
    let counts: ProfileCounts
    let connections: [Connection]
    let onboarding: OnboardingState
}

// MARK: - Templates

struct Template: Codable, Identifiable {
    let id: String
    let name: String
    let category: String
    let permission: String
    let icon: String?
    let blurb: String?
    let instructions: String?
}

struct TemplatesEnvelope: Codable { let templates: [Template] }

// MARK: - Teammates

struct Skill: Codable, Identifiable {
    let id: String
    let name: String
    let enabled: Bool
}

struct Teammate: Codable, Identifiable {
    let id: String
    let name: String
    let category: String
    let permission: String
    let instructions: String
    let browserTool: Bool
    let sshTool: Bool
    let monthlyCapMicro: Int
    let monthlyCap: String?
    let skills: [Skill]?
    let runs: Int
    let avatarHue: Int?

    var capLabel: String { monthlyCap ?? String(format: "$%.2f", Double(monthlyCapMicro) / 1_000_000) }

    var skillsList: [Skill] { skills ?? [] }
}

struct TeammatesEnvelope: Codable { let teammates: [Teammate] }

// MARK: - Runs

struct RunAgent: Codable {
    let id: String
    let name: String
    let category: String
    let permission: String
    let avatarHue: Int
}

struct RunApproval: Codable, Identifiable {
    let id: String
    let type: String
    let target: String
    let scope: String
    let diffPreview: String?
    let policyExplanation: String?
    let estimatedMicro: Int
    let estimated: String
    let status: String
    let expiresAt: Date?
    let requestedBy: String?
}

struct ToolCall: Codable, Identifiable {
    let id: String
    let kind: String
    let tool: String
    let target: String
    let resultSummary: String
    let costMicro: Int
    let cost: String
    let at: Date?
}

struct Artifact: Codable, Identifiable {
    let id: String
    let kind: String
    let name: String
    let bytes: Int
    let body: String?
    let createdAt: Date?
}

struct RunEvent: Codable, Identifiable, Equatable {
    let seq: Int
    let at: Date?
    let type: String
    let label: String
    let detail: String
    let redacted: Bool
    var id: Int { seq }
}

struct Run: Codable, Identifiable {
    let id: String
    let title: String
    let state: String
    let kind: String
    let model: String?
    let estimatedMicro: Int
    let actualMicro: Int
    let estimated: String
    let actual: String
    let createdAt: Date?
    let startedAt: Date?
    let finishedAt: Date?
    let error: String?
    let agent: RunAgent?
    let approval: RunApproval?
    let toolCalls: [ToolCall]?
    let artifacts: [Artifact]?
    let events: [RunEvent]?

    var tools: [ToolCall] { toolCalls ?? [] }
    var outputs: [Artifact] { artifacts ?? [] }
    var timeline: [RunEvent] { events ?? [] }
    var isActive: Bool { ["QUEUED", "RUNNING", "WAITING_APPROVAL"].contains(state) }
}

struct RunsEnvelope: Codable { let runs: [Run] }
struct RunEnvelope: Codable { let run: Run }

// MARK: - Approvals

struct ApprovalAgent: Codable {
    let name: String
    let avatarHue: Int?
}

struct Approval: Codable, Identifiable {
    let id: String
    let runId: String
    let type: String
    let target: String
    let scope: String
    let diffPreview: String?
    let policyExplanation: String?
    let estimatedMicro: Int
    let estimated: String
    let expiresAt: Date
    let requestedBy: String
    let runTitle: String
    let agent: ApprovalAgent?
    let expiresInSeconds: Int
}

struct ApprovalsEnvelope: Codable { let approvals: [Approval] }

// MARK: - Usage

struct UsageLine: Codable, Identifiable {
    let category: String
    let label: String
    let amount: String
    let micro: Int
    let share: Double
    let note: String?
    var id: String { category + label }
}

struct UsageBreakdown: Codable {
    let total: String
    let platform: String
    let byok: String
    let lines: [UsageLine]
}

struct UsageSummary: Codable {
    let plan: String
    let capMicro: Int
    let cap: String
    let spentMicro: Int
    let spent: String
    let modelMicro: Int
    let model: String
    let meteredMicro: Int
    let metered: String
    let estimatedMicro: Int
    let estimated: String
    let remainingMicro: Int
    let remaining: String
    let percentUsed: Double
    let varianceMicro: Int
    let breakdown: UsageBreakdown
    let periodDays: Int
    let pendingApprovals: Int
    let runsByState: [String: Int]
    let adminFree: Bool
    let ads: Bool
}

// MARK: - Chat

struct ChatTurn: Codable {
    let role: String
    let content: String
}

struct ChatRequest: Encodable {
    let message: String
    let history: [ChatTurn]
}

struct ChatReply: Codable {
    let reply: String
    let provider: String?
    let model: String?
    let inputTokens: Int?
    let outputTokens: Int?
}

// MARK: - Requests

struct SignInRequest: Encodable {
    let email: String
    let password: String
}

struct SignUpRequest: Encodable {
    let email: String
    let password: String
    let name: String
}

struct CreateTeammateRequest: Encodable {
    let name: String
    let category: String
    let permission: String
    let instructions: String
    let monthlyCapUsd: Double
    let browserTool: Bool
    let sshTool: Bool
    let skills: [String]
}

struct CreateTaskRequest: Encodable {
    let agentId: String
    let title: String
    let instructions: String
    let bulkContext: String
    let requireApproval: Bool
}

// MARK: - Health

struct HealthResponse: Codable {
    let status: String
    let db: String
    let ts: String

    var isOk: Bool { status == "ok" }
}

// MARK: - Memory

struct MemoryItem: Codable, Identifiable {
    let id: String
    let content: String
    let kind: String?
    let source: String?
    let createdAt: Date?
    var metadata: [String: String]?

    var idValue: String { id }
}

struct MemoryEnvelope: Codable { let memories: [MemoryItem] }

// MARK: - Connectors

struct Connector: Codable, Identifiable {
    let id: String
    let provider: String
    let status: String
    let label: String?
    let configured: Bool
    let lastSync: Date?

    var idValue: String { id }
    var isConnected: Bool { status == "connected" }
}

struct ConnectorsEnvelope: Codable { let connectors: [Connector] }

struct ConnectorResolveRequest: Encodable {
    let provider: String
    let externalId: String
}

struct ConnectorResolveResponse: Codable {
    let resolved: Bool
    let externalId: String
    let label: String?
}

// MARK: - Plans

struct Plan: Codable, Identifiable {
    let id: String
    let name: String
    let price: String
    let features: [String]
    let isPopular: Bool

    var idValue: String { id }
}

struct PlansEnvelope: Codable { let plans: [Plan] }

// MARK: - Terminal

struct TerminalResult: Codable, Identifiable {
    let command: String
    let cwd: String
    let stdout: String
    let stderr: String
    let exitCode: Int
    let durationMs: Int

    var id: String { command }
}

struct TerminalRequest: Encodable {
    let command: String
    let cwd: String?
    let timeoutMs: Int?
}

// MARK: - Chat runs

struct ChatRunRequest: Encodable {
    let agentId: String
    let title: String
    let instructions: String
    let requireApproval: Bool
}
