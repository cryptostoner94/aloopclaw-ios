import SwiftUI

struct TemplatesView: View {
    @EnvironmentObject private var state: AppState

    @State private var templates: [Template] = []
    @State private var isLoading = true
    @State private var errorMessage: String? = nil

    var body: some View {
        TabScaffold(title: "Templates") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    if isLoading && templates.isEmpty {
                        LoadingList(rows: 3)
                            .padding(.top, 6)
                    } else if let errorMessage, templates.isEmpty {
                        EmptyStateView(
                            icon: "doc.on.doc",
                            title: "Templates couldn't load",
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

                        if templates.isEmpty {
                            EmptyStateView(
                                icon: "sparkles",
                                title: "No templates",
                                message: "Quick-start templates appear here. Pick one to spin up a teammate in seconds."
                            )
                            .padding(.top, 6)
                        } else {
                            SectionHeader(title: "Quick-start templates", subtitle: "\(templates.count) template\(templates.count == 1 ? "" : "s")")
                                .padding(.top, 4)

                            LazyVStack(spacing: 10) {
                                ForEach(templates) { template in
                                    TemplateRow(template: template)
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
                if templates.isEmpty { await load() }
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            templates = try await state.api.getTemplates()
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
        isLoading = false
    }
}

struct TemplateRow: View {
    let template: Template

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.15))
                    .frame(width: 36, height: 36)
                Image(systemName: template.icon ?? Theme.icon(for: template.category))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accentBright)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(template.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                HStack(spacing: 6) {
                    CategoryChip(category: template.category)
                    if let permission = template.permission?.capitalized {
                        Text(permission)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.tertiary)
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(template.name), \(template.category.capitalized), \(template.permission ?? "")")
    }
}
