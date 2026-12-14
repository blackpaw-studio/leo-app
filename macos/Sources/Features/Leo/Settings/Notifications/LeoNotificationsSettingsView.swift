import LeoKit
import SwiftUI

/// Settings ▸ Notifications: the Mac alerts switch, what macOS allows, and
/// whether phone pushes are being held. App-local like General: nothing here
/// lives on a machine.
struct LeoNotificationsSettingsView: View {
    static let tab = LeoSettingsTab.notifications

    @ObservedObject var model: LeoNotificationsSettingsModel

    var body: some View {
        Form {
            Section {
                Toggle("Mac alerts", isOn: Binding(get: { model.isOn }, set: { on in Task { await model.setEnabled(on) } }))
                    .disabled(model.isRequesting)
            } header: {
                Text("Alerts")
            } footer: {
                Text(
                    "Banners and in-app toasts for agents that need you, chat messages, finished tasks, and handoffs. "
                        + "While on, Leo also holds phone pushes when you're at this Mac.")
            }
            Section("macOS permission") { permissionRow }
            Section("Phone pushes") {
                headlineRow
                ForEach(model.hostRows, id: \.host) { hostRow($0) }
            }
        }
        .formStyle(.grouped)
        .onAppear { model.paneAppeared() }
    }

    // MARK: permission

    private var permissionRow: some View {
        LabeledContent("Notifications for Leo") {
            HStack(spacing: 10) {
                LeoNotificationsStatusLabel(text: model.permissionText, color: permissionColor, showsDot: true)
                if model.showsOpenSettings {
                    Button("Open System Settings…") { model.openSystemSettings() }
                }
            }
        }
    }

    private var permissionColor: Color {
        switch model.status.permission {
        case .allowed: .green
        case .notAllowed: .red
        case .alertsOff: .orange
        case .notAsked: .secondary
        }
    }

    // MARK: phone pushes

    private var headlineRow: some View {
        let appearance = LeoPushHeadlineAppearance(LeoPresenceStatusText.reason(model.status))
        return HStack(spacing: 12) {
            Image(systemName: appearance.symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(appearance.tone)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(appearance.tone.opacity(0.16)))
                .accessibilityHidden(true)
            Text(model.headline).fontWeight(.semibold)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func hostRow(_ row: LeoPresenceHostRow) -> some View {
        LabeledContent {
            hostState(row.state)
        } label: {
            Label(row.name, systemImage: row.host == .local ? "laptopcomputer" : "server.rack")
        }
    }

    @ViewBuilder private func hostState(_ state: LeoPresenceHostState) -> some View {
        switch state {
        case .holding: LeoNotificationsStatusLabel(text: "holding", color: .green, showsDot: true)
        case .ready: LeoNotificationsStatusLabel(text: "ready", color: .secondary, showsDot: true)
        case .daemonTooOld:
            HStack(spacing: 6) {
                Circle().fill(.orange).frame(width: 8, height: 8)
                (Text("daemon too old, run ") + Text("leo update").font(.system(.body, design: .monospaced)))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The icon tile beside the headline: one look per reason.
struct LeoPushHeadlineAppearance {
    let symbol: String
    let tone: Color

    init(_ reason: LeoPresenceReason) {
        switch reason {
        case .held: (symbol, tone) = ("iphone.slash", .green)
        case .alertsOff: (symbol, tone) = ("iphone", .secondary)
        case .permissionMissing: (symbol, tone) = ("iphone", .red)
        case .noMachineConnected, .noSupportingMachine: (symbol, tone) = ("iphone", .orange)
        case .away: (symbol, tone) = ("pause.circle", .orange)
        }
    }
}

/// A coloured dot and a word, read as one phrase.
struct LeoNotificationsStatusLabel: View {
    let text: String
    let color: Color
    let showsDot: Bool

    var body: some View {
        HStack(spacing: 6) {
            if showsDot { Circle().fill(color).frame(width: 8, height: 8) }
            Text(text).foregroundStyle(color == .secondary ? Color.secondary : color)
        }
        .accessibilityElement(children: .combine)
    }
}
