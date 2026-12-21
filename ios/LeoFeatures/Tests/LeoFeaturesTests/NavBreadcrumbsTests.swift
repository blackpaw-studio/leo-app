import ComposableArchitecture
import Foundation
import Testing

@testable import LeoFeatures

struct NavBreadcrumbsTests {
    private func makeURL() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "nav-breadcrumbs-\(UUID().uuidString).log")
    }

    @Test func trimsToItsCapacityKeepingTheNewestLines() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = NavBreadcrumbLog(url: url, capacity: 5)
        for index in 0..<40 { log.append("event \(index)") }
        let lines = log.lines()
        #expect(lines.count == 5)
        #expect(lines.first?.hasSuffix("event 35") == true)
        #expect(lines.last?.hasSuffix("event 39") == true)
        let exported = log.exportedFileURL().flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        #expect(exported?.split(separator: "\n").count == 5)
    }

    @Test func aNewInstanceSeesWhatAnEarlierOneWrote() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let first = NavBreadcrumbLog(url: url, capacity: 5)
        first.append("one")
        first.append("two")
        first.flush()
        let second = NavBreadcrumbLog(url: url, capacity: 5)
        second.append("three")
        let events = second.lines().map { $0.split(separator: " ", maxSplits: 1).last.map(String.init) }
        #expect(events == ["one", "two", "three"])
        #expect(NavBreadcrumbLog(url: url, capacity: 2).lines().count == 2)
    }

    @Test func linesStartWithAnISOTimestamp() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = NavBreadcrumbLog(url: url, capacity: 5, now: { Date(timeIntervalSince1970: 0) })
        log.append("hello")
        #expect(log.lines() == ["1970-01-01T00:00:00.000Z hello"])
    }

    @Test func aPushEventNeverWritesTheMessageText() {
        let url = makeURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let log = NavBreadcrumbLog(url: url, capacity: 5)
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "SECRET TITLE", "body": "SECRET BODY"]],
            "daemon_id": "d-1", "agent": "zeus", "kind": "chat", "message_id": "m-9",
            "body": "SECRET BODY", "retry_text": "SECRET RETRY", "c": "ciphertext"
        ]
        log.append(NavEvent.push(stage: .didReceive, applicationState: "background", userInfo: userInfo).line)
        let text = log.lines().joined(separator: "\n")
        #expect(!text.contains("SECRET"))
        let expectations = [
            "daemon_id=d-1", "agent=zeus", "message_id=m-9", "kind=chat", "encrypted=true", "state=background"
        ]
        for expected in expectations {
            #expect(text.contains(expected))
        }
    }

    @Test func missingPushFieldsAreMarkedAbsent() {
        let line = NavEvent.push(stage: .willPresent, applicationState: "active", userInfo: [:]).line
        for expected in ["daemon_id=absent", "agent=absent", "message_id=absent", "encrypted=false"] {
            #expect(line.contains(expected))
        }
    }

    @Test func eventsStayOnOneLine() {
        #expect(!NavEvent.select(AgentRef(daemonID: "d\n1", name: "a\nb")).line.contains("\n"))
    }
}

@MainActor
struct NavTracingTests {
    @Test func aTabChangeIsRecordedWithBeforeAndAfter() async {
        let events = LockIsolated<[NavEvent]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.navBreadcrumbs = NavBreadcrumbs(
                record: { event in events.withValue { $0.append(event) } }, exportURL: { nil }
            )
        }
        store.exhaustivity = .off
        await store.send(.tabSelected(.agents))
        #expect(events.value.contains { $0.line.contains("selectedTab: chats -> agents") })
    }
}
