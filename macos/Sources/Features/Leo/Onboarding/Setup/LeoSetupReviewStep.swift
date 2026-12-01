import LeoKit
import SwiftUI

struct LeoSetupReviewStep: View {
    @ObservedObject var model: LeoSetupFlowModel

    var body: some View {
        let review = model.review
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let note = model.delegationSkipNote { LeoSetupNote(text: note) }
                if let failure = model.failureMessage {
                    Label(failure, systemImage: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Setup stopped: \(failure)")
                    Text("What was already written stays. Retry continues from the failed item.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if model.isRunning || model.outcome != nil { progress } else { summary(review) }
                if !review.keptItems.isEmpty { kept(review.keptItems) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summary(_ review: LeoSetupReview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Setup will add:").font(.headline)
            if !review.newTemplates.isEmpty {
                line("Templates", review.newTemplates.joined(separator: ", "))
            }
            if let profile = review.profile {
                line("Delegation", "profile “\(profile)” with roles \(review.roles.joined(separator: ", "))")
            }
            if let agent = review.agent {
                line("Agent", "“\(agent.name)” from template “\(agent.template)” in \(agent.folder)")
            }
            if review.newTemplates.isEmpty, review.profile == nil, review.agent == nil {
                Text("Nothing new to add.").foregroundStyle(.secondary)
            }
        }
    }

    private func line(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).fontWeight(.medium).frame(width: 84, alignment: .leading)
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(model.progressRows) { row in
                HStack(spacing: 8) {
                    LeoSetupStateIcon(state: row.state)
                    Text(row.label)
                    Spacer()
                    if let detail = detail(row.state) {
                        Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(row.label), \(accessibilityState(row.state))")
            }
        }
    }

    private func kept(_ items: [LeoSetupKept]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Already there, left as is:").font(.headline)
            ForEach(items, id: \.item) { item in
                Text("“\(item.item)”: \(item.reason)").font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func detail(_ state: LeoSetupItemState) -> String? {
        switch state {
        case .skipped(let reason): reason
        case .failed(let message): message
        default: nil
        }
    }

    private func accessibilityState(_ state: LeoSetupItemState) -> String {
        switch state {
        case .pending: "waiting"
        case .running: "in progress"
        case .done: "done"
        case .skipped: "skipped"
        case .failed: "failed"
        }
    }
}

struct LeoSetupStateIcon: View {
    let state: LeoSetupItemState

    var body: some View {
        Group {
            switch state {
            case .pending: Image(systemName: "circle").foregroundStyle(.secondary)
            case .running: ProgressView().controlSize(.small)
            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            case .skipped: Image(systemName: "arrow.uturn.right.circle").foregroundStyle(.orange)
            case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
            }
        }
        .frame(width: 18)
        .accessibilityHidden(true)
    }
}
