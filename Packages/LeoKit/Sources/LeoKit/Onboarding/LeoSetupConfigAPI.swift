import Foundation

/// What a setup write brings back: the new leo.yaml revision and any restart the daemon wants.
public struct LeoSetupWriteReply: Equatable, Sendable {
    public let revision: String
    public let restartRequired: LeoConfigRestartRequired

    public init(revision: String, restartRequired: LeoConfigRestartRequired = LeoConfigRestartRequired()) {
        self.revision = revision
        self.restartRequired = restartRequired
    }
}

/// The slice of the config API setup uses, so the executor can be tested
/// against a scripted daemon. Every write names the revision it is based on.
public protocol LeoSetupConfigAPI: Sendable {
    func currentRevision() async throws -> String
    func templateNames() async throws -> Set<String>
    func delegation() async throws -> LeoDelegationDocument
    func addTemplate(name: String, ifMatch: String) async throws -> LeoSetupWriteReply
    func updateTemplate(name: String, values: [String: LeoConfigValue], ifMatch: String) async throws -> LeoSetupWriteReply
    func duplicateTemplate(name: String, as newName: String, ifMatch: String) async throws -> LeoSetupWriteReply
    func addProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply
    func activateProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply
    func addRole(name: String, template: String, ifMatch: String) async throws -> LeoSetupWriteReply
    func setCell(profile: String, role: String, target: LeoDelegationTarget, ifMatch: String) async throws -> LeoSetupWriteReply
    func setRoleUseFor(role: String, text: String, ifMatch: String) async throws -> LeoSetupWriteReply
}

/// The real config client behind `LeoSetupConfigAPI`.
public struct LeoConfigClientSetupAPI: LeoSetupConfigAPI {
    private let client: any LeoConfigClient

    public init(_ client: any LeoConfigClient) { self.client = client }

    public func currentRevision() async throws -> String { try await client.collection("templates").revision }

    public func templateNames() async throws -> Set<String> {
        Set(try await client.collection("templates").items.map(\.name))
    }

    public func delegation() async throws -> LeoDelegationDocument { try await client.delegation() }

    public func addTemplate(name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.add("templates", name: name, values: [:], ifMatch: ifMatch))
    }

    public func updateTemplate(name: String, values: [String: LeoConfigValue], ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.update("templates", name: name, patch: values, ifMatch: ifMatch))
    }

    public func duplicateTemplate(name: String, as newName: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.duplicate("templates", name: name, as: newName, ifMatch: ifMatch))
    }

    public func addProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.addDelegationProfile(name: name, ifMatch: ifMatch))
    }

    public func activateProfile(_ name: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.setActiveProfile(name, ifMatch: ifMatch))
    }

    public func addRole(name: String, template: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.addDelegationRole(name: name, template: template, ifMatch: ifMatch))
    }

    public func setCell(profile: String, role: String, target: LeoDelegationTarget, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.setDelegationCell(profile: profile, role: role, target: target, ifMatch: ifMatch))
    }

    public func setRoleUseFor(role: String, text: String, ifMatch: String) async throws -> LeoSetupWriteReply {
        Self.reply(try await client.setRoleUseFor(role: role, useFor: text, ifMatch: ifMatch))
    }

    private static func reply(_ result: LeoConfigWriteResult) -> LeoSetupWriteReply {
        LeoSetupWriteReply(revision: result.revision, restartRequired: result.restartRequired)
    }

    private static func reply(_ result: LeoDelegationWriteResult) -> LeoSetupWriteReply {
        LeoSetupWriteReply(revision: result.revision, restartRequired: result.restartRequired)
    }
}
