import LeoKit
import SwiftUI

/// Tools and colors over the image, with Cancel and the history buttons.
/// Cancel stays on during an export or send, to stop it.
struct LeoAnnotatorToolBar: View {
    @ObservedObject var model: LeoImageAnnotatorModel
    @Environment(\.colorScheme) private var colorScheme

    private var editing: ImageAnnotationEditing { model.editing }
    private var pickedColor: ImageAnnotationColor { editing.textEntry?.color ?? editing.color }

    var body: some View {
        LeoAnnotatorToolBarLayout {
            Button("Cancel") { model.cancel() }
            HStack(spacing: 14) { tools; colors }.disabled(model.isBusy)
            history.disabled(model.isBusy)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var tools: some View {
        HStack(spacing: 1) {
            ForEach(ImageAnnotationTool.allCases, id: \.self) { tool in
                let isPicked = editing.tool == tool
                Button { model.edit { $0.picking(tool) } } label: {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 14))
                        .frame(width: 27, height: 22)
                        .foregroundStyle(isPicked ? Color.white : Color.primary)
                        .background(RoundedRectangle(cornerRadius: 5).fill(isPicked ? Color.accentColor : Color.clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tool.label)
                .accessibilityLabel(tool.label)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(.quaternary))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tools")
    }

    private var colors: some View {
        HStack(spacing: 1) {
            ForEach(ImageAnnotationColor.allCases, id: \.self) { color in
                let isPicked = pickedColor == color
                Button { model.edit { $0.picking(color) } } label: {
                    Circle().fill(Color(cgColor: color.cgColor))
                        .overlay(Circle().strokeBorder(Color.primary.opacity(rimOpacity(of: color)), lineWidth: 0.5))
                        .frame(width: 13, height: 13)
                        .padding(2.5)
                        .overlay(Circle().strokeBorder(isPicked ? Color.accentColor : Color.clear, lineWidth: 2))
                        .padding(1.5)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(color.label)
                .accessibilityLabel(color.label)
                .accessibilityAddTraits(isPicked ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colors")
    }

    /// Black needs a brighter rim to show on a dark bar.
    private func rimOpacity(of color: ImageAnnotationColor) -> Double {
        color == .black && colorScheme == .dark ? 0.7 : 0.25
    }

    private var history: some View {
        HStack(spacing: 10) {
            LeoChatViewerIconButton(systemImage: "arrow.uturn.backward", title: "Undo") { model.edit { $0.undoing() } }
                .disabled(!editing.annotation.canUndo && editing.textEntry == nil)
            LeoChatViewerIconButton(systemImage: "arrow.uturn.forward", title: "Redo") { model.edit { $0.redoing() } }
                .disabled(!editing.annotation.canRedo)
            Button("Clear All") { model.edit { $0.clearingAll() } }
                .disabled(!editing.canFinish)
        }
    }
}

/// Add to Message and Send, or Update for a reopened attachment.
struct LeoAnnotatorFinishBar: View {
    @ObservedObject var model: LeoImageAnnotatorModel
    /// Why the agent can't take a message now, if it can't.
    let refusal: () -> String?
    let isCaptionFocused: FocusState<Bool>.Binding
    /// Called just before an export or send turns the bar off, which takes
    /// the keyboard from the caption, with whether the caption has it.
    let willFinish: (_ captionHasFocus: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if case .failed(let reason, _) = model.phase { failure(reason) }
            if model.offersSend {
                LeoAnnotatorFinishBarLayout {
                    addToMessage
                    captionAndSend
                }
            } else {
                update
            }
        }
        .padding(12)
        .disabled(model.isBusy)
        .background(.bar)
    }

    private func failure(_ reason: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.red)
            Text(reason).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var addToMessage: some View {
        HStack(spacing: 8) {
            Button("Add to Message", action: add)
                .disabled(!model.canFinish)
                .fixedSize()
            Text("Keep writing in the chat").font(.callout).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private var captionAndSend: some View {
        HStack(spacing: 8) {
            TextField("Caption (optional)", text: $model.caption)
                .textFieldStyle(.roundedBorder)
                .focused(isCaptionFocused)
                .onSubmit { send(captionHasFocus: true) }
            Button { send(captionHasFocus: isCaptionFocused.wrappedValue) } label: {
                Text(sendTitle).opacity(model.phase == .sending ? 0 : 1)
                    .overlay { if model.phase == .sending { ProgressView().controlSize(.small) } }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!model.canFinish)
            .fixedSize()
            .help("Send (Return)")
            .accessibilityLabel(sendTitle)
        }
    }

    private var sendTitle: String {
        if case .failed(_, .send) = model.phase { return "Try Again" }
        return "Send"
    }

    private var update: some View {
        HStack(spacing: 8) {
            Text("Updates the attachment").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 8)
            Button("Update", action: add)
                .buttonStyle(.borderedProminent)
                .disabled(!model.canFinish)
        }
    }

    private func add() {
        willFinish(isCaptionFocused.wrappedValue)
        Task { await model.addToMessage() }
    }

    private func send(captionHasFocus: Bool) {
        willFinish(captionHasFocus)
        let refusal = refusal()
        Task { await model.send(refusal: refusal) }
    }
}

// MARK: Layout

/// Cancel, the tools, and the history buttons: in one row with the tools
/// centered, or the tools under the other two when that is too narrow. One
/// layout rather than two views, so nothing loses focus as the pane resizes.
struct LeoAnnotatorToolBarLayout: Layout {
    var spacing: CGFloat = 12
    var rowSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let oneRow = Self.oneRowWidth(sizes, spacing: spacing)
        let width = proposal.width ?? oneRow
        let height = width >= oneRow
            ? sizes.map(\.height).max() ?? 0
            : max(sizes[0].height, sizes[2].height) + rowSpacing + sizes[1].height
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let isOneRow = bounds.width >= Self.oneRowWidth(sizes, spacing: spacing)
        let rowHeight = isOneRow ? bounds.height : max(sizes[0].height, sizes[2].height)
        let middle = bounds.minY + rowHeight / 2
        subviews[0].place(at: CGPoint(x: bounds.minX, y: middle), anchor: .leading, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: middle), anchor: .trailing, proposal: .unspecified)
        if isOneRow {
            let left = bounds.minX + sizes[0].width + spacing
            let right = bounds.maxX - sizes[2].width - spacing - sizes[1].width
            subviews[1].place(
                at: CGPoint(x: min(max(bounds.midX - sizes[1].width / 2, left), right), y: middle), anchor: .leading,
                proposal: .unspecified)
        } else {
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: .unspecified)
        }
    }

    private static func oneRowWidth(_ sizes: [CGSize], spacing: CGFloat) -> CGFloat {
        sizes.map(\.width).reduce(0, +) + 2 * spacing
    }
}

/// Add to Message at the left and the caption with Send at the right, or the
/// caption's row above when that is too narrow.
struct LeoAnnotatorFinishBarLayout: Layout {
    var spacing: CGFloat = 16
    var rowSpacing: CGFloat = 8
    var minimumCaptionWidth: CGFloat = 280
    var maximumCaptionWidth: CGFloat = 480

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let add = subviews[0].sizeThatFits(.unspecified)
        let width = proposal.width ?? add.width + spacing + maximumCaptionWidth
        let isOneRow = width >= add.width + spacing + minimumCaptionWidth
        let caption = subviews[1].sizeThatFits(ProposedViewSize(width: isOneRow ? minimumCaptionWidth : width, height: nil))
        return CGSize(width: width, height: isOneRow ? max(add.height, caption.height) : caption.height + rowSpacing + add.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let add = subviews[0].sizeThatFits(.unspecified)
        let room = bounds.width - add.width - spacing
        if room >= minimumCaptionWidth {
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            subviews[1].place(
                at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                proposal: ProposedViewSize(width: min(room, maximumCaptionWidth), height: nil))
        } else {
            let full = ProposedViewSize(width: bounds.width, height: nil)
            subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.minY), anchor: .topLeading, proposal: full)
            subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.maxY), anchor: .bottomLeading, proposal: full)
        }
    }
}

// MARK: Names

extension ImageAnnotationTool {
    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .pen: "pencil.tip"
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .text: "textformat"
        }
    }

    var label: String {
        switch self {
        case .select: "Select"
        case .pen: "Pen"
        case .arrow: "Arrow"
        case .box: "Box"
        case .text: "Text"
        }
    }
}

extension ImageAnnotationColor {
    var label: String {
        switch self {
        case .red: "Red"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .black: "Black"
        case .white: "White"
        }
    }
}
