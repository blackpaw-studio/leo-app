import Foundation
import OSLog

private let log = Logger(subsystem: "studio.blackpaw.leo", category: "device-pairing")

/// A one-time pairing code for one daemon, with the daemon's id (the
/// Keychain account its token is stored under).
public struct LeoPairingTicket: Equatable, Sendable {
    public let daemonID: String
    public let pairingCode: String

    public init(daemonID: String, pairingCode: String) {
        self.daemonID = daemonID
        self.pairingCode = pairingCode
    }
}

/// This Mac's operator credential for one daemon, stored as JSON.
public struct LeoDeviceCredential: Codable, Equatable, Sendable {
    public let deviceID: String
    public let token: String

    public init(deviceID: String, token: String) {
        self.deviceID = deviceID
        self.token = token
    }
}

public enum LeoDevicePairingError: Error, Equatable, LocalizedError, Sendable {
    case rateLimited
    /// 503, or `leo pair` reporting `web_disabled`.
    case devicesUnavailable
    /// The daemon, the CLI or the SSH link can't be reached; the text names the machine.
    case unreachable(String)
    case codeRejected
    case invalidName
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .rateLimited: String(localized: "Too many pairing attempts, try again in a minute")
        case .devicesUnavailable: String(localized: "This daemon has device pairing turned off (web.enabled)")
        case .unreachable(let message), .failed(let message): message
        case .codeRejected: String(localized: "The daemon rejected the pairing code. Try again.")
        case .invalidName: String(localized: "The daemon rejected this Mac's device name.")
        }
    }
}

/// Produces a fresh pairing ticket for a host (`leo pair --json`).
public protocol LeoPairCodeSource: Sendable {
    func ticket(for host: LeoHostID) async throws -> LeoPairingTicket
}

/// Trades a ticket for a device token (`POST /api/v1/pair`).
public protocol LeoPairRedeeming: Sendable {
    func redeem(_ ticket: LeoPairingTicket, deviceName: String, host: LeoHostID) async throws -> LeoPairingGrant
}

/// Remembers each host's daemon id, which keys its Keychain item, and the
/// connection (an opaque fingerprint of how the machine is reached) the
/// token was paired over.
public protocol LeoDaemonIdentityStoring: Sendable {
    func daemonID(for host: LeoHostID) -> String?
    func setDaemonID(_ id: String, for host: LeoHostID)
    func connection(for host: LeoHostID) -> String?
    func setConnection(_ connection: String, for host: LeoHostID)
    /// Drops everything remembered for `host`.
    func remove(_ host: LeoHostID)
}

/// The connection each host is up on right now. Read from the chat
/// transports' token providers and written from the main actor as machines
/// connect and drop, so it is a lock-guarded box, not actor state: dropping a
/// connection must withdraw the Bearer before anything else can run.
///
/// Each host also has a generation that moves on every bind, unbind and
/// forget. A pairing remembers the generation it started in and is discarded
/// if it has moved by the time its ticket or its redemption comes back.
private final class LeoPairingBindings: @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [LeoHostID: String] = [:]
    private var generations: [LeoHostID: Int] = [:]

    func connection(for host: LeoHostID) -> String? { lock.withLock { connections[host] } }
    func generation(of host: LeoHostID) -> Int { lock.withLock { generations[host, default: 0] } }
    func bind(_ connection: String, for host: LeoHostID) {
        lock.withLock { connections[host] = connection; generations[host, default: 0] += 1 }
    }
    func unbind(_ host: LeoHostID) {
        lock.withLock { connections[host] = nil; generations[host, default: 0] += 1 }
    }
    /// Pairings under the current generation are stale from here on.
    func invalidate(_ host: LeoHostID) { lock.withLock { generations[host, default: 0] += 1 } }
}

/// Pairs this Mac with a daemon on demand and holds the resulting token.
/// One instance is built by the runtime and injected; a host is paired at
/// most once at a time.
///
/// A token belongs to the daemon it was paired with, and is only ever offered
/// while the host is connected over the same connection it was paired over
/// (`bind`): the runtime binds a machine when it connects and unbinds it when
/// it drops. A machine whose connection settings changed (a new SSH target or
/// socket) loses its token at the next `bind`, so a Bearer is never sent to a
/// daemon it was not issued by.
public actor LeoDevicePairingCoordinator {
    private let codes: any LeoPairCodeSource
    private let redeemer: any LeoPairRedeeming
    private let secrets: any LeoSecretStoring
    private let identities: any LeoDaemonIdentityStoring
    private let deviceName: String
    private var cache: [LeoHostID: LeoDeviceCredential] = [:]
    private var inFlight: [LeoHostID: Pending] = [:]

    /// A running pairing and the generation it belongs to.
    private struct Pending {
        let id = UUID()
        let generation: Int
        let task: Task<LeoDeviceCredential, any Error>
    }
    private let bindings = LeoPairingBindings()

    public init(
        codes: any LeoPairCodeSource, redeemer: any LeoPairRedeeming, secrets: any LeoSecretStoring,
        identities: any LeoDaemonIdentityStoring, deviceName: String
    ) {
        self.codes = codes
        self.redeemer = redeemer
        self.secrets = secrets
        self.identities = identities
        self.deviceName = deviceName
    }

    /// `host` is connected over `connection`. A token paired over a different
    /// connection (or over none that was recorded) is deleted first: nothing
    /// proves its daemon is the one now answering.
    public func bind(_ host: LeoHostID, to connection: String) {
        if identities.connection(for: host) != connection { purge(host) }
        identities.setConnection(connection, for: host)
        bindings.bind(connection, for: host)
    }

    /// `host` dropped or is reconnecting: no Bearer is offered until it is
    /// bound again. Synchronous, so a request that starts after this call
    /// never carries the token.
    public nonisolated func unbind(_ host: LeoHostID) {
        bindings.unbind(host)
    }

    /// The stored credential, if this Mac has paired with `host` and `host` is connected.
    public func credential(for host: LeoHostID) -> LeoDeviceCredential? {
        guard bindings.connection(for: host) != nil else { return nil }
        if let cached = cache[host] { return cached }
        guard let daemonID = identities.daemonID(for: host) else { return nil }
        do {
            guard let data = try secrets.data(account: daemonID) else { return nil }
            let stored = try JSONDecoder().decode(LeoDeviceCredential.self, from: data)
            cache[host] = stored
            return stored
        } catch {
            log.error("Couldn't read the device credential for \(host.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// The credential for `host`, pairing first when there is none. Two
    /// callers at once pair once.
    public func ensureCredential(for host: LeoHostID) async throws -> LeoDeviceCredential {
        if let existing = credential(for: host) { return existing }
        return try await pairOnce(host)
    }

    /// Replaces the credential after the daemon rejected `rejected`. When the
    /// stored token is no longer that one, another caller already refreshed
    /// it and it is returned as is; when a pairing is already running, this
    /// caller joins it: a burst of 401s pairs once.
    public func repair(for host: LeoHostID, rejecting rejected: String? = nil) async throws -> LeoDeviceCredential {
        if let rejected, let current = credential(for: host), current.token != rejected { return current }
        // A repair already under way is the one this caller wants: purging now
        // would cancel it (and fail its callers) and then pair a second time.
        if let running = inFlight[host], running.generation == bindings.generation(of: host) {
            return try await running.task.value
        }
        forget(host: host)
        return try await pairOnce(host)
    }

    /// Deletes this Mac's token and the daemon id that keyed it. Nothing is
    /// revoked on the daemon.
    public func forget(host: LeoHostID) {
        purge(host)
    }

    private func purge(_ host: LeoHostID) {
        bindings.invalidate(host)
        inFlight[host]?.task.cancel()
        inFlight[host] = nil
        cache[host] = nil
        if let daemonID = identities.daemonID(for: host) {
            do {
                try secrets.delete(account: daemonID)
            } catch {
                log.error("Couldn't delete the device credential for \(host.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
        identities.remove(host)
    }

    /// A per-request token provider for a chat transport.
    public nonisolated func bearer(for host: LeoHostID) -> @Sendable () async -> String? {
        { [self] in await credential(for: host)?.token }
    }

    private func pairOnce(_ host: LeoHostID) async throws -> LeoDeviceCredential {
        let generation = bindings.generation(of: host)
        if let running = inFlight[host], running.generation == generation { return try await running.task.value }
        let pending = Pending(generation: generation, task: Task { try await pair(host, generation: generation) })
        inFlight[host] = pending
        defer { if inFlight[host]?.id == pending.id { inFlight[host] = nil } }
        return try await pending.task.value
    }

    /// Runs one pairing. `generation` is the host's when it started: a forget,
    /// a removal or a connection change since then makes the result stale, and
    /// it is dropped before a code is redeemed and again before anything is
    /// stored or returned, so it can neither pair a daemon nor restore a token
    /// that was forgotten.
    private func pair(_ host: LeoHostID, generation: Int) async throws -> LeoDeviceCredential {
        guard let connection = bindings.connection(for: host) else {
            throw LeoDevicePairingError.unreachable("\(host.displayName) isn't connected")
        }
        let stale = LeoDevicePairingError.failed(String(localized: "Pairing was cancelled because the machine changed."))
        do {
            let ticket = try await codes.ticket(for: host)
            guard bindings.generation(of: host) == generation else { throw stale }
            let grant = try await redeemer.redeem(ticket, deviceName: deviceName, host: host)
            guard bindings.generation(of: host) == generation else { throw stale }
            let credential = LeoDeviceCredential(deviceID: grant.deviceID, token: grant.token)
            try secrets.set(try JSONEncoder().encode(credential), account: ticket.daemonID)
            identities.setDaemonID(ticket.daemonID, for: host)
            identities.setConnection(connection, for: host)
            cache[host] = credential
            return credential
        } catch let error as LeoDevicePairingError {
            throw error
        } catch {
            throw LeoDevicePairingError.failed(error.localizedDescription)
        }
    }
}

/// Runs an operator answer with the pairing handshake around it.
public enum LeoOperatorAnswer {
    /// Pairs first when `needsCredential` and there is no token, then runs
    /// `request`. A `.unauthorized` from it (the token was revoked) re-pairs
    /// once and retries once; a second failure is thrown.
    public static func run<T>(
        host: LeoHostID, needsCredential: Bool, pairing: LeoDevicePairingCoordinator,
        isolation: isolated (any Actor)? = #isolation,
        _ request: () async throws -> T
    ) async throws -> T {
        if needsCredential { _ = try await pairing.ensureCredential(for: host) }
        let used = await pairing.credential(for: host)?.token
        do {
            return try await request()
        } catch LeoChatAnswerError.unauthorized where used != nil {
            _ = try await pairing.repair(for: host, rejecting: used)
            return try await request()
        }
    }
}

/// The name this Mac registers under, e.g. `Leo for Mac (Evan's MacBook Pro)`.
public enum LeoDeviceName {
    /// The daemon accepts 1-64 printable runes.
    public static let maximumRunes = 64
    private static let prefix = "Leo for Mac"

    public static func mac(computerName: String) -> String {
        let printable = String(String.UnicodeScalarView(computerName.unicodeScalars.map(printableScalar)))
        let collapsed = printable.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard !collapsed.isEmpty else { return prefix }
        let room = maximumRunes - prefix.unicodeScalars.count - " ()".unicodeScalars.count
        let name = String(String.UnicodeScalarView(collapsed.unicodeScalars.prefix(room))).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? prefix : "\(prefix) (\(name))"
    }

    /// Letters, marks, numbers, punctuation and symbols stay; whitespace
    /// becomes a space; everything else (controls, format characters) goes.
    private static func printableScalar(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark,
             .decimalNumber, .letterNumber, .otherNumber,
             .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
             .initialPunctuation, .finalPunctuation, .otherPunctuation,
             .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
            scalar
        default:
            " "
        }
    }
}

/// Redeems pairing codes over each host's unix socket.
public struct LeoSocketPairRedeemer: LeoPairRedeeming {
    public typealias TransportProvider = @Sendable (LeoHostID) -> (any LeoChatTransport)?

    private let transportFor: TransportProvider
    private let timeout: TimeInterval

    /// `transportFor` must return a transport with no Bearer: the route is unauthenticated.
    public init(timeout: TimeInterval = 15, transportFor: @escaping TransportProvider) {
        self.transportFor = transportFor
        self.timeout = timeout
    }

    public func redeem(_ ticket: LeoPairingTicket, deviceName: String, host: LeoHostID) async throws -> LeoPairingGrant {
        let unreachable = LeoDevicePairingError.unreachable("\(host.displayName) is unreachable")
        guard let transport = transportFor(host) else { throw unreachable }
        let body = try JSONEncoder().encode(["pairing_code": ticket.pairingCode, "device_name": deviceName])
        let response: LeoHTTPResponse
        do {
            response = try await transport.send(LeoHTTPRequest(method: "POST", path: "/api/v1/pair", body: body), timeout: timeout)
        } catch {
            throw LeoDevicePairingError.unreachable("\(host.displayName) is unreachable: \(error.localizedDescription)")
        }
        switch response.status {
        case 200..<300: break
        case 400: throw LeoDevicePairingError.invalidName
        case 401: throw LeoDevicePairingError.codeRejected
        case 429: throw LeoDevicePairingError.rateLimited
        case 503: throw LeoDevicePairingError.devicesUnavailable
        default: throw LeoDevicePairingError.failed(LeoChatErrorBody.message(in: response.body) ?? "Pairing failed (HTTP \(response.status))")
        }
        do {
            return try LeoDaemonEnvelope<LeoPairingGrant>.decode(response.body).value()
        } catch {
            throw LeoDevicePairingError.failed("The daemon sent an unreadable pairing answer.")
        }
    }
}
