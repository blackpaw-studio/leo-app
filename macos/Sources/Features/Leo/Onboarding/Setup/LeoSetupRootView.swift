import AppKit
import LeoKit
import SwiftUI

/// The setup window's content: step title, the step, and the Back / Continue bar.
struct LeoSetupRootView: View {
    @ObservedObject var model: LeoSetupFlowModel
    let requestSkip: () -> Void
    let openSignIn: (LeoHarness) -> Void
    let chooseFolder: () -> Void

    static let size = CGSize(width: 640, height: 520)

    var body: some View {
        VStack(spacing: 0) {
            Text(model.step.title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 14)
            Divider()
            stepBody
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
            Divider()
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var stepBody: some View {
        switch model.step {
        case .welcome: LeoSetupWelcomeStep()
        case .harnesses: LeoSetupHarnessStep(model: model, openSignIn: openSignIn)
        case .useCases: LeoSetupUseCaseStep(model: model)
        case .delegation: LeoSetupDelegationStep(model: model)
        case .firstAgent: LeoSetupAgentStep(model: model, chooseFolder: chooseFolder)
        case .review: LeoSetupReviewStep(model: model)
        }
    }

    private var footer: some View {
        HStack {
            Button("Skip Setup", action: requestSkip)
                .accessibilityLabel("Skip setup")
                .accessibilityHint("Asks before closing the setup assistant")
                .disabled(model.isRunning || model.isAwaitingDone)
            Spacer()
            Button("Back") { model.backTapped() }
                .accessibilityLabel("Back")
                .disabled(!model.canGoBack)
            primaryButton
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    @ViewBuilder private var primaryButton: some View {
        if model.isAwaitingDone {
            Button("Done") { model.doneTapped() }
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel("Done")
        } else if model.step == .review {
            Button(model.failureMessage == nil ? "Create" : "Retry") { Task { await model.create() } }
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel(model.failureMessage == nil ? "Create" : "Retry")
                .disabled(!model.canContinue)
        } else {
            Button("Continue") { model.continueTapped() }
                .keyboardShortcut(.defaultAction)
                .accessibilityLabel("Continue")
                .disabled(!model.canContinue)
        }
    }
}
