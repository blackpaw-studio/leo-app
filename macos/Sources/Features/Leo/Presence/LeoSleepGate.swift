import Foundation
import IOKit
import IOKit.pwr_mgt

/// Lets Leo hold the system's sleep for a moment so the presence DELETEs get
/// out before the network goes away. A protocol so the controller can be
/// driven by a fake.
protocol LeoSleepGating: AnyObject, Sendable {
    /// Registers `willSleep`, called off the main thread when the system is about
    /// to sleep. The system waits until `acknowledge` runs (exactly once is
    /// enforced here; run it as soon as the work is done).
    func start(_ willSleep: @escaping @Sendable (_ acknowledge: @escaping @Sendable () -> Void) -> Void)
}

/// IORegisterForSystemPower glue. Callbacks arrive on a private serial queue,
/// never the main thread; nothing here touches the main actor.
final class LeoSystemSleepGate: LeoSleepGating, @unchecked Sendable {
    // sys_iokit | sub_iokit_common | message
    private static let canSystemSleep: UInt32 = 0xE000_0270
    private static let systemWillSleep: UInt32 = 0xE000_0280
    /// The system allows 30 s; this backstop only covers a handler that never answers.
    private static let backstop: TimeInterval = 5

    private let queue = DispatchQueue(label: "studio.blackpaw.leo.presence.sleep-gate")
    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0
    private var handler: (@Sendable (@escaping @Sendable () -> Void) -> Void)?

    /// Stateless to build, so usable as a default argument anywhere.
    init() {}

    func start(_ willSleep: @escaping @Sendable (_ acknowledge: @escaping @Sendable () -> Void) -> Void) {
        guard rootPort == 0 else { return }
        handler = willSleep
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(refcon, &notifyPort, { refcon, _, messageType, argument in
            guard let refcon else { return }
            Unmanaged<LeoSystemSleepGate>.fromOpaque(refcon).takeUnretainedValue().receive(messageType, argument)
        }, &notifier)
        guard rootPort != 0, let notifyPort else { return }
        IONotificationPortSetDispatchQueue(notifyPort, queue)
    }

    deinit {
        guard rootPort != 0 else { return }
        IODeregisterForSystemPower(&notifier)
        IOServiceClose(rootPort)
        if let notifyPort { IONotificationPortDestroy(notifyPort) }
    }

    private func receive(_ messageType: UInt32, _ argument: UnsafeMutableRawPointer?) {
        let token = Int(bitPattern: argument)
        switch messageType {
        case Self.canSystemSleep:
            IOAllowPowerChange(rootPort, token)
        case Self.systemWillSleep:
            let once = LeoRunOnce { [rootPort] in IOAllowPowerChange(rootPort, token) }
            queue.asyncAfter(deadline: .now() + Self.backstop) { once.run() }
            guard let handler else { return once.run() }
            handler { once.run() }
        default:
            break
        }
    }
}

/// Runs its work the first time `run()` is called, from any thread.
final class LeoRunOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var work: (@Sendable () -> Void)?

    init(_ work: @escaping @Sendable () -> Void) { self.work = work }

    func run() {
        let pending = lock.withLock { () -> (@Sendable () -> Void)? in
            defer { work = nil }
            return work
        }
        pending?()
    }
}
