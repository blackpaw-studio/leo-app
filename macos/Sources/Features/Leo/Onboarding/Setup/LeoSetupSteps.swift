import AppKit
import LeoKit
import SwiftUI

struct LeoSetupWelcomeStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                Text("Leo runs your coding agents as long-lived sessions that you can watch, message and hand work to.")
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("A few questions set up your agent templates and delegation, then Leo starts your first agent in a project folder. Nothing is overwritten: setup only adds.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: harnesses

struct LeoSetupHarnessStep: View {
    @ObservedObject var model: LeoSetupFlowModel
    let openSignIn: (LeoHarness) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Leo drives the coding agents already on this Mac. At least one must be installed; signing in can wait until you start your first agent.")
                .foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(LeoHarness.allCases, id: \.self) { harness in
                        LeoSetupHarnessRow(harness: harness, status: model.statuses?[harness], openSignIn: openSignIn)
                    }
                }
            }
            HStack {
                if model.isChecking { ProgressView().controlSize(.small) }
                Text(model.isChecking ? "Checking…" : "Checked when you return to this window.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Check Again") { Task { await model.refreshHarnesses() } }
                    .accessibilityLabel("Check coding agents again")
                    .disabled(model.isChecking)
            }
        }
    }
}

private struct LeoSetupHarnessRow: View {
    let harness: LeoHarness
    let status: LeoHarnessStatus?
    let openSignIn: (LeoHarness) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 20).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(harness.displayName).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                trailing
            }
            if case .notInstalled? = status { installHint }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(harness.displayName), \(status?.label ?? "checking")")
    }

    private var detail: String {
        guard let status else { return "Checking…" }
        let version = status.version.map { "version \($0)" }
        return [status.label, version].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var trailing: some View {
        if case .notSignedIn? = status, harness.loginArguments != nil {
            Button("Sign in…") { openSignIn(harness) }
                .accessibilityLabel("Sign in to \(harness.displayName)")
        } else if case .notSignedIn? = status {
            Link("Docs", destination: harness.docsURL).accessibilityLabel("\(harness.displayName) documentation")
        }
    }

    private var installHint: some View {
        HStack(spacing: 8) {
            Text(harness.installCommand)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color(nsColor: .textBackgroundColor)))
                .accessibilityLabel("Install command: \(harness.installCommand)")
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(harness.installCommand, forType: .string)
            }
            .controlSize(.small)
            .accessibilityLabel("Copy install command for \(harness.displayName)")
            Link("Docs", destination: harness.docsURL)
                .font(.caption)
                .accessibilityLabel("\(harness.displayName) documentation")
        }
    }

    private var symbol: String {
        switch status {
        case .ready?: "checkmark.circle.fill"
        case .notSignedIn?: "exclamationmark.triangle.fill"
        case .notInstalled?: "xmark.circle"
        case .unknown?: "questionmark.circle"
        case nil: "circle.dotted"
        }
    }

    private var tint: Color {
        switch status {
        case .ready?: .green
        case .notSignedIn?: .orange
        default: .secondary
        }
    }
}

// MARK: use cases

struct LeoSetupUseCaseStep: View {
    @ObservedObject var model: LeoSetupFlowModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Each choice creates a template you can start agents from. Choose any that apply.")
                .foregroundStyle(.secondary)
            ForEach(LeoUseCase.allCases, id: \.self) { useCase in
                Toggle(isOn: Binding(get: { model.useCases.contains(useCase) }, set: { _ in model.toggle(useCase) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(useCase.title).font(.headline)
                        Text(useCase.blurb).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .accessibilityLabel(useCase.title)
                .accessibilityHint(useCase.blurb)
            }
            if model.useCases.isEmpty {
                Text("Choose at least one to continue.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: delegation

struct LeoSetupDelegationStep: View {
    @ObservedObject var model: LeoSetupFlowModel
    @State private var isTableShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your agents can hand off searching, building and reviewing to other models.")
            Picker("Delegation quality", selection: $model.tier) {
                ForEach(LeoSetupTier.allCases, id: \.self) { tier in
                    Text(tier.title).tag(tier).accessibilityLabel(tier.title)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .accessibilityLabel("Delegation quality")
            Text(model.tier.blurb).font(.callout).foregroundStyle(.secondary)
            DisclosureGroup("Show which model does what", isExpanded: $isTableShown) {
                LeoSetupDelegationTable(rows: model.delegationRows).padding(.top, 6)
            }
            .accessibilityLabel("Show which model does what")
            if let note = model.delegationSkipNote { LeoSetupNote(text: note) }
        }
    }
}

private struct LeoSetupDelegationTable: View {
    let rows: [LeoSetupDelegationRow]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
            GridRow {
                Text("Role").bold(); Text("Harness").bold(); Text("Model").bold(); Text("Effort").bold()
            }
            .font(.caption)
            Divider().gridCellColumns(4)
            ForEach(rows) { row in
                GridRow {
                    Text(row.role); Text(row.harness); Text(row.model); Text(row.effort)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityLabel("Role assignments")
    }
}

struct LeoSetupNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "info.circle.fill")
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.15)))
            .accessibilityLabel(text)
    }
}

// MARK: first agent

struct LeoSetupAgentStep: View {
    @ObservedObject var model: LeoSetupFlowModel
    let chooseFolder: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Leo starts an agent in a folder you pick, usually a project you're working on.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Choose Folder…", action: chooseFolder)
                    .accessibilityLabel("Choose folder")
                Text(model.folder?.path ?? "No folder chosen")
                    .foregroundStyle(model.folder == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .accessibilityLabel(model.folder.map { "Chosen folder: \($0.path)" } ?? "No folder chosen")
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Name").frame(width: 70, alignment: .leading)
                    TextField("Agent name", text: $model.agentName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                        .accessibilityLabel("Agent name")
                }
                GridRow {
                    Text("Template").frame(width: 70, alignment: .leading)
                    Picker("Template", selection: Binding(get: { model.agentTemplate ?? "" }, set: { model.chosenTemplate = $0 })) {
                        ForEach(model.agentTemplateChoices, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel("Template")
                }
            }
            if model.effectiveAgentName != model.agentName, !model.agentName.isEmpty {
                Text("It will be created as “\(model.effectiveAgentName)”.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
