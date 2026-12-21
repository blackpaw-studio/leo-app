import AppKit
import LeoKit
import SwiftUI

/// One message: a bubble (yours on the right, the agent's on the left), a
/// task card, or a centred system note; with its attachments, ask
/// controls and delivery state. Only the last bubble of a group has a tail
/// and a time.
struct LeoChatMessageRow: View {
    let message: LeoChatMessage
    let position: LeoChatTranscript.GroupPosition
    /// Not observed: the row only hands it to children that observe what
    /// they read, so a pane-model change elsewhere doesn't re-render it.
    let chat: LeoChatPaneModel

    private var isMine: Bool { message.direction == .inbound }
    private var bubbleShape: LeoChatBubbleShape { LeoChatBubbleShape(side: isMine ? .trailing : .leading, position: position) }
    private var endsGroup: Bool { position == .single || position == .last }
    /// The time (and a client sender's "via" caption) closes a group; a
    /// delivery problem shows wherever it happens.
    private var showsFooter: Bool { endsGroup || message.isFailed || message.isPending }

    var body: some View {
        switch message.kind {
        case .system:
            Text(message.displayText).font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        case .task:
            LeoChatTaskCard(message: message, chat: chat)
        default:
            bubbleRow
        }
    }

    private var bubbleRow: some View {
        HStack(alignment: .bottom) {
            if isMine { Spacer(minLength: 40) }
            VStack(alignment: isMine ? .trailing : .leading, spacing: 4) {
                bubble
                if showsFooter { footer }
            }
            if !isMine { Spacer(minLength: 40) }
        }
    }

    private var isQuestionsCard: Bool { message.input?.kind == .questions }

    private var bubble: some View {
        VStack(alignment: .leading, spacing: 8) {
            if message.kind == .voice {
                LeoChatVoiceNote(message: message, chat: chat)
            } else if let denied = LeoDeniedActionCard(message: message) {
                LeoDeniedActionCardView(card: denied)
            } else if !message.displayText.isEmpty, !isQuestionsCard {
                LeoChatMarkdownBody(text: message.displayText, isMine: isMine)
            }
            ForEach(message.attachments.filter { message.kind != .voice || !$0.isAudio }) { attachment in
                LeoChatAttachmentView(attachment: attachment, chat: chat, siblings: message.attachments)
            }
            if isQuestionsCard {
                LeoChatQuestionsCard(message: message, chat: chat)
            } else if message.answerInput != nil {
                LeoChatAskControls(message: message, chat: chat)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .foregroundStyle(isMine ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
        .tint(isMine ? .white : nil)
        .background(bubbleShape.fill(isMine ? Color.accentColor : Color(nsColor: .controlBackgroundColor)))
        .overlay(bubbleShape.stroke(Color(nsColor: .separatorColor).opacity(isMine ? 0 : 0.6), lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 4) {
            if message.isFailed {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                Text("Not delivered")
            } else if message.isPending {
                Text("Sending…")
            }
            if endsGroup, let caption = message.senderCaption {
                Text(caption).accessibilityIdentifier("chat.sender")
                Text("·").accessibilityHidden(true)
            }
            if endsGroup { Text(message.ts, format: .dateTime.hour().minute()) }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

/// Inline-only message text: Markdown inline styles kept and bare URLs
/// linked (`LeoChatText`). Used where block rendering does not apply (the
/// attachment transcript); messages use `LeoChatMarkdownBody`.
struct LeoChatMarkdownText: View {
    let text: String
    var isMine = false

    var body: some View {
        Text(Self.attributed(text, isMine: isMine))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// App-wide, like `LeoChatThumbnailLoader.shared`: one per styling, since
    /// your own bubbles restyle links and code.
    private static let cacheCountLimit = 500
    private static let cacheCostLimit = 4_000_000  // UTF-16 units across all entries
    private static let theirs = LeoChatAttributedTextCache(countLimit: cacheCountLimit, totalCostLimit: cacheCostLimit) {
        LeoChatMarkdownStyle.styleInline(LeoChatText.attributed($0), isMine: false)
    }
    private static let mine = LeoChatAttributedTextCache(countLimit: cacheCountLimit, totalCostLimit: cacheCostLimit) {
        LeoChatMarkdownStyle.styleInline(LeoChatText.attributed($0), isMine: true)
    }

    static func attributed(_ text: String, isMine: Bool = false) -> AttributedString {
        (isMine ? mine : theirs).attributed(text)
    }
}

/// A scheduled task's output, labelled with the task and time, in full; a
/// reply carries the run's context.
struct LeoChatTaskCard: View {
    let message: LeoChatMessage
    /// Not observed: it only hands `chat` down and calls an action.
    let chat: LeoChatPaneModel
    @Environment(\.replyToChatMessage) private var replyTo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "clock.badge.checkmark").foregroundStyle(.secondary)
                Text(message.task ?? "Task").font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Text(message.ts, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !message.displayText.isEmpty { LeoChatMarkdownBody(text: message.displayText) }
            ForEach(message.attachments) { LeoChatAttachmentView(attachment: $0, chat: chat, siblings: message.attachments) }
            Button { (replyTo ?? { chat.setReply(to: $0) })(message.id) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                .buttonStyle(.link)
                .font(.callout)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor))
        )
    }
}

/// An open `ask` or permission prompt's input, by type: buttons that
/// answer at once, a radio group or checkboxes then Submit, a text field
/// (also under the choices with `allow_text`); the recorded answer once
/// closed.
struct LeoChatAskControls<Host: LeoChatAnswerHost>: View {
    let message: LeoChatMessage
    @ObservedObject var chat: Host

    var body: some View {
        if message.isOpen, let input = message.answerInput {
            LeoChatOpenAsk(message: message, input: input, chat: chat)
        } else if let label = LeoChatClosedLabel.text(for: message) {
            Label(label, systemImage: Self.closedSymbol(for: message)).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The icon beside a closed prompt's outcome (`LeoChatClosedLabel`).
    static func closedSymbol(for message: LeoChatMessage) -> String {
        if message.isAnsweredInTerminal { return "terminal" }
        switch message.state == "answered" ? message.closedReason : nil {
        case "used": return "checkmark.seal"
        case "revoked": return "xmark.circle"
        case "expired": return "clock.badge.xmark"
        default: return message.answerSummary != nil ? "checkmark.circle" : "clock.badge.xmark"
        }
    }
}

private struct LeoChatOpenAsk<Host: LeoChatAnswerHost>: View {
    let message: LeoChatMessage
    let input: LeoChatInput
    @ObservedObject var chat: Host
    @FocusState private var isTextFocused: Bool

    private var draft: LeoChatAskDraft { chat.askDraft(for: message.id) }
    private var isAnswering: Bool { chat.answering.contains(message.id) }
    private var takesText: Bool { input.kind == .text || input.allowsText }
    /// Buttons answer on click; Submit is only for their free text.
    private var needsSubmit: Bool { input.kind != .buttons || input.allowsText }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            choices
            if let hint = Self.selectionHint(input) { Text(hint).font(.caption).foregroundStyle(.secondary) }
            if takesText { textField }
            if needsSubmit { submitRow }
        }
        .disabled(isAnswering)
    }

    @ViewBuilder private var choices: some View {
        switch input.kind {
        case .buttons:
            LeoChatFlowLayout(spacing: 6) {
                ForEach(input.options, id: \.value) { option in
                    Button { choose(option.value) } label: {
                        HStack(spacing: 6) {
                            if isAnswering && chat.answeringValue[message.id] == option.value { ProgressView().controlSize(.small) }
                            Text(option.label)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(message.kind == .permission && option.value == "deny" ? .red : nil)
                    .accessibilityIdentifier("chat.ask.option.\(option.value)")
                }
                if isAnswering && !needsSubmit && chat.answeringValue[message.id] == nil { ProgressView().controlSize(.small) }
            }
        case .radio:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(input.options, id: \.value) { option in
                    let isSelected = draft.selected.contains(option.value)
                    Button { choose(option.value) } label: {
                        Label {
                            Text(option.label).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("chat.ask.option.\(option.value)")
                }
            }
        case .checkboxes:
            VStack(alignment: .leading, spacing: 4) {
                ForEach(input.options, id: \.value) { option in
                    Toggle(isOn: Binding(get: { draft.selected.contains(option.value) }, set: { _ in choose(option.value) })) {
                        Text(option.label).fixedSize(horizontal: false, vertical: true)
                    }
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("chat.ask.option.\(option.value)")
                }
            }
        case .text, .questions:
            EmptyView()
        }
    }

    private var textField: some View {
        let placeholder = input.placeholder ?? (input.kind == .text ? "Type an answer" : "Or type an answer")
        return TextField(placeholder, text: Binding(get: { draft.text }, set: { chat.setAskText(messageID: message.id, $0) }), axis: .vertical)
            .textFieldStyle(.roundedBorder)
            .lineLimit(1...6)
            .focused($isTextFocused)
            // Return and Shift+Return submit under the Submit button's rule; Option+Return inserts a newline (as in the chat composer).
            .onSubmit {
                guard !isAnswering, chat.askAnswer(for: message.id) != nil else { return }
                Task { await chat.submitAsk(messageID: message.id) }
            }
            .accessibilityIdentifier("chat.ask.text")
    }

    private var submitRow: some View {
        HStack(spacing: 8) {
            Button("Submit") { Task { await chat.submitAsk(messageID: message.id) } }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                // ⌘↩ submits from this ask's own field, never from the composer.
                .keyboardShortcut(isTextFocused ? KeyboardShortcut(.return, modifiers: .command) : nil)
                .disabled(chat.askAnswer(for: message.id) == nil)
                .help("Submit (⌘↩)")
                .accessibilityIdentifier("chat.ask.submit")
            if isAnswering { ProgressView().controlSize(.small) }
            Spacer(minLength: 8)
            if takesText, !draft.text.isEmpty { counter }
        }
    }

    private var counter: some View {
        let remaining = draft.remainingTextScalars
        return Text("\(LeoChatAnswer.maxTextScalars - remaining)/\(LeoChatAnswer.maxTextScalars)")
            .font(.caption.monospacedDigit())
            .foregroundStyle(remaining < 0 ? Color.red : Color.secondary)
    }

    private func choose(_ value: String) {
        Task { await chat.choose(messageID: message.id, value: value) }
    }

    /// "Choose 2", "Choose up to 3", "Choose 1–2": only when checkboxes
    /// limit the count.
    static func selectionHint(_ input: LeoChatInput) -> String? {
        guard input.kind == .checkboxes, input.min > 0 || input.max < input.options.count else { return nil }
        if input.min == input.max { return "Choose \(input.min)" }
        if input.min == 0 { return "Choose up to \(input.max)" }
        return "Choose \(input.min)–\(input.max)"
    }
}

/// Wraps buttons onto as many lines as they need.
struct LeoChatFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows
    }
}
