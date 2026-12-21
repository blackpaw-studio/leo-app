import LeoKit
import SwiftUI

/// Settings ▸ a machine ▸ Approvals: whether this Mac holds an operator token
/// for the machine's daemon, which answering an action auto mode blocked
/// needs. Re-pair replaces it; Forget token deletes it here (nothing is
/// revoked on the daemon: `leo devices revoke` does that).
@MainActor final class LeoApprovalsSettingsModel: ObservableObject {
    enum Status: Equatable {
        case unknown
        case paired(deviceID: String)
        case notPaired
    }

    @Published private(set) var status: Status = .unknown
    @Published private(set) var isWorking = false
    /// The last Re-pair's failure, in the sentence the pairing error carries.
    @Published private(set) var error: String?

    private let host: LeoHostID
    private let pairing: LeoDevicePairingCoordinator

    init(host: LeoHostID, pairing: LeoDevicePairingCoordinator) {
        self.host = host
        self.pairing = pairing
    }

    /// "Approvals: Paired · <device id>" or "Approvals: Not paired".
    var statusText: String {
        switch status {
        case .unknown: "Approvals"
        case .paired(let deviceID): "Approvals: Paired · \(deviceID)"
        case .notPaired: "Approvals: Not paired"
        }
    }

    var isPaired: Bool {
        if case .paired = status { true } else { false }
    }

    func load() async {
        status = await Self.status(of: await pairing.credential(for: host))
    }

    func repair() async {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            status = .paired(deviceID: try await pairing.repair(for: host).deviceID)
        } catch {
            self.error = error.localizedDescription
            status = await Self.status(of: await pairing.credential(for: host))
        }
    }

    func forget() async {
        guard !isWorking else { return }
        error = nil
        await pairing.forget(host: host)
        status = .notPaired
    }

    private static func status(of credential: LeoDeviceCredential?) -> Status {
        credential.map { .paired(deviceID: $0.deviceID) } ?? .notPaired
    }
}

/// The Approvals row of an overview page.
struct LeoApprovalsRow: View {
    @ObservedObject var model: LeoApprovalsSettingsModel

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                if model.isWorking { ProgressView().controlSize(.small) }
                Button("Re-pair") { Task { await model.repair() } }
                    .disabled(model.isWorking)
                Button("Forget Token") { Task { await model.forget() } }
                    .disabled(model.isWorking || !model.isPaired)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.statusText).accessibilityIdentifier("settings.approvals.status")
                Text("Lets Leo Chat approve actions auto mode blocked. Revoke a device with `leo devices revoke`.")
                    .font(.callout).foregroundStyle(.secondary)
                if let error = model.error {
                    Text(error).font(.callout).foregroundStyle(LeoSettingsStatus.failure.color)
                        .accessibilityIdentifier("settings.approvals.error")
                }
            }
        }
        .task { await model.load() }
    }
}

/// Builds the model once per machine: the page's identity is the machine.
struct LeoApprovalsSection: View {
    @StateObject private var model: LeoApprovalsSettingsModel

    init(host: LeoHostID, pairing: LeoDevicePairingCoordinator) {
        _model = StateObject(wrappedValue: LeoApprovalsSettingsModel(host: host, pairing: pairing))
    }

    var body: some View {
        Section("Approvals") { LeoApprovalsRow(model: model) }
    }
}
