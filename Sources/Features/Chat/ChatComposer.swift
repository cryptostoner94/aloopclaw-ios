import SwiftUI

struct ChatComposer: View {
    @ObservedObject var chat: ChatViewModel
    var focused: FocusState<Bool>.Binding

    private var count: Int { chat.draft.count }
    private var showCounter: Bool { count > ChatViewModel.maxMessageLength * 3 / 4 }
    private var overLimit: Bool { count > ChatViewModel.maxMessageLength }

    var body: some View {
        VStack(spacing: 0) {
            DividerLine()
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .trailing, spacing: 2) {
                    TextField(
                        "Message AloopClaw",
                        text: $chat.draft,
                        prompt: Text("Message AloopClaw").foregroundStyle(Theme.tertiary),
                        axis: .vertical
                    )
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1...6)
                    .focused(focused)
                    .accessibilityIdentifier("chatComposer")

                    if showCounter {
                        Text("\(count.formatted()) / \(ChatViewModel.maxMessageLength.formatted())")
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(overLimit ? Theme.danger : Theme.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(focused.wrappedValue ? Theme.accent.opacity(0.55) : Theme.stroke, lineWidth: 1)
                )
                .animation(.easeOut(duration: 0.15), value: focused.wrappedValue)

                if chat.isSending {
                    Button {
                        Haptics.tap()
                        chat.stop()
                    } label: {
                        ZStack {
                            Circle().fill(Theme.cardAlt).frame(width: 42, height: 42)
                            Circle().stroke(Theme.stroke, lineWidth: 1).frame(width: 42, height: 42)
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(Theme.text)
                                .frame(width: 13, height: 13)
                        }
                    }
                    .accessibilityLabel("Stop generating")
                    .accessibilityIdentifier("chatStop")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    Button {
                        Haptics.tap()
                        chat.send()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(chat.canSend ? AnyShapeStyle(LinearGradient(colors: [Theme.accentBright, Theme.accent], startPoint: .top, endPoint: .bottom)) : AnyShapeStyle(Theme.cardAlt))
                                .frame(width: 42, height: 42)
                            Image(systemName: "arrow.up")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(chat.canSend ? Color.white : Theme.tertiary)
                        }
                    }
                    .disabled(!chat.canSend)
                    .accessibilityLabel("Send message")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: chat.isSending)
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
        }
        .background(Theme.bg.opacity(0.97))
    }
}
