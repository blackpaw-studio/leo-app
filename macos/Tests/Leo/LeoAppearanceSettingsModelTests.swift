import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Appearance settings pane: a draft of the ordered rules with explicit
/// Save and Revert, inline problems per row (local, or the daemon's 400 on
/// its index), the config API's 409 flow, and a preview of every agent on
/// the machine resolved against the draft.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoAppearanceSettingsModelTests {
    private static let prod = LeoAppearanceRule(field: "environments", op: "contains", value: "prod", color: "red")
    private static let alfred = LeoAppearanceRule(field: "name", op: "glob", value: "alfred-*", color: "pink", emoji: "🎩")
    private static let agents = [
        LeoAppearancePreviewAgent(name: "olympus", environments: ["prod"], template: "ops", manual: nil),
        LeoAppearancePreviewAgent(name: "alfred-dj", environments: [], template: "assistant", manual: LeoAppearanceManual(emoji: "🎧", color: nil)),
        LeoAppearancePreviewAgent(name: "rocket", environments: [], template: "assistant", manual: nil),
    ]

    private static func seeded(
        rules: [LeoAppearanceRule] = [prod, alfred], capabilities: [String] = [LeoConfigAPI.capability, "agent_appearance"]
    ) async -> LeoFakeConfigClient {
        let fake = LeoFakeConfigClient(
            schema: LeoConfigSchema(resources: []), version: LeoDaemonVersionInfo(version: "0.70.0", capabilities: capabilities)
        )
        await fake.seedAppearance(agents: [LeoAppearanceFacts(name: "olympus", environments: ["prod"], template: "ops", harness: "")], rules: rules)
        return fake
    }

    private static let withSections = [LeoConfigAPI.capability, "agent_appearance", "section_rules"]
    private static let incident = LeoAppearanceRule(field: "name", op: "contains", value: "olymp", emoji: "🏛️", section: "Incident")

    private func loaded(
        rules: [LeoAppearanceRule] = [prod, alfred], capabilities: [String] = [LeoConfigAPI.capability, "agent_appearance"],
        sectionNames: @escaping () -> [String] = { [] },
        applyRules: @escaping () async throws -> LeoSectionRulesResult = { LeoSectionRulesResult(placed: [], createdSections: []) }
    ) async -> (LeoAppearanceSettingsModel, LeoFakeConfigClient) {
        let fake = await Self.seeded(rules: rules, capabilities: capabilities)
        let model = LeoAppearanceSettingsModel(
            client: fake, revisions: LeoConfigRevisionTracker(), agents: { Self.agents }, sectionNames: sectionNames, applyRules: applyRules
        )
        await model.load()
        return (model, fake)
    }

    @Test func loadsTheRulesClean() async {
        let (model, _) = await loaded()
        #expect(model.phase == .ready)
        #expect(model.rows.map(\.rule) == [Self.prod, Self.alfred])
        #expect(!model.isDirty && !model.canSave)
    }

    @Test func olderDaemonIsUnsupported() async {
        let (model, fake) = await loaded(capabilities: [LeoConfigAPI.capability])
        #expect(model.phase == .unsupported(version: "0.70.0"))
        #expect(await !fake.calls.contains(.appearanceRules))
    }

    @Test func editsMakeItDirtyAndRevertUndoes() async {
        let (model, _) = await loaded()
        model.update(model.rows[0].id, LeoAppearanceRule(field: "environments", op: "contains", value: "prod", color: "orange"))
        #expect(model.isDirty && model.canSave)
        model.revert()
        #expect(!model.isDirty)
        #expect(model.rows.map(\.rule) == [Self.prod, Self.alfred])
    }

    @Test func addDeleteAndReorder() async {
        let (model, _) = await loaded()
        model.add()
        #expect(model.rows.count == 3)
        // A fresh rule has no value yet: Save waits for one.
        #expect(model.problem(at: 2) == "value is required")
        #expect(!model.canSave)
        model.delete(model.rows[2].id)
        #expect(!model.isDirty)
        model.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(model.rows.map(\.rule) == [Self.alfred, Self.prod])
        #expect(model.isDirty && model.canSave)
    }

    @Test func saveWritesTheDraftWithIfMatch() async {
        let (model, fake) = await loaded()
        let revision = model.revision
        model.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        await model.save()
        #expect(await fake.calls.last == .setAppearanceRules([Self.alfred, Self.prod], ifMatch: revision ?? ""))
        #expect(!model.isDirty)
        #expect(model.revision != revision)
    }

    @Test func daemonRefusalShowsOnItsRow() async {
        let (model, fake) = await loaded()
        model.update(model.rows[1].id, LeoAppearanceRule(field: "name", op: "glob", value: "alfred-*", color: "teal", emoji: "🎩"))
        await fake.failNextWrite(with: LeoAppearanceError.invalidRule(index: 1, reason: "emoji is not allowed here"))
        await model.save()
        #expect(model.problem(at: 1) == "emoji is not allowed here")
        #expect(model.problem(at: 0) == nil)
        #expect(model.isDirty)
        // Editing that row clears the daemon's word on it.
        model.update(model.rows[1].id, LeoAppearanceRule(field: "name", op: "glob", value: "alfred-*", color: "teal"))
        #expect(model.problem(at: 1) == nil)
    }

    @Test func conflictRereadsAndAsks() async throws {
        let (model, fake) = await loaded()
        let stale = model.revision ?? ""
        // Someone else saves meanwhile.
        _ = try? await fake.setAppearanceRules([Self.prod], ifMatch: stale)
        model.update(model.rows[0].id, LeoAppearanceRule(field: "environments", op: "contains", value: "prod", color: "orange"))
        await model.save()
        #expect(model.isConflicted)
        #expect(model.isDirty, "the draft is kept")
        #expect(model.revision != stale)

        await model.overwriteTheirs()
        #expect(!model.isConflicted)
        #expect(!model.isDirty)
        #expect(try await fake.appearanceRules().rules.first?.color == "orange")
    }

    @Test func conflictCanTakeTheirs() async {
        let (model, fake) = await loaded()
        _ = try? await fake.setAppearanceRules([Self.prod], ifMatch: model.revision ?? "")
        model.update(model.rows[0].id, LeoAppearanceRule(field: "environments", op: "contains", value: "prod", color: "orange"))
        await model.save()
        model.takeTheirs()
        #expect(!model.isConflicted && !model.isDirty)
        #expect(model.rows.map(\.rule) == [Self.prod])
    }

    @Test func addingARuleSelectsIt() async {
        let (model, _) = await loaded()
        model.add()
        #expect(model.selection == model.rows[2].id)
    }

    @Test func removingTheSelectedRuleSelectsTheOneThatTookItsPlace() async {
        let (model, _) = await loaded()
        model.add()
        model.selection = model.rows[1].id
        model.deleteSelected()
        #expect(model.rows.map(\.rule).count == 2)
        #expect(model.rows.first?.rule == Self.prod)
        #expect(model.selection == model.rows[1].id)
    }

    @Test func removingTheSelectedLastRuleSelectsTheNewLastOne() async {
        let (model, _) = await loaded()
        model.selection = model.rows[1].id
        model.deleteSelected()
        #expect(model.rows.map(\.rule) == [Self.prod])
        #expect(model.selection == model.rows[0].id)
    }

    @Test func removingWithNoSelectionChangesNothing() async {
        let (model, _) = await loaded()
        model.deleteSelected()
        #expect(model.rows.map(\.rule) == [Self.prod, Self.alfred])
        #expect(!model.isDirty)
    }

    @Test func revertingDropsASelectionOnARuleThatIsGone() async {
        let (model, _) = await loaded()
        model.add()
        #expect(model.selection != nil)
        model.revert()
        #expect(model.selection == nil)
    }

    @Test func previewResolvesTheDraftAndCountsMatches() async {
        let (model, _) = await loaded()
        #expect(model.matchCount(at: 0) == 1)
        #expect(model.matchCount(at: 1) == 1)
        let preview = Dictionary(uniqueKeysWithValues: model.preview.map { ($0.name, $0) })
        #expect(preview["olympus"]?.appearance == LeoAgentAppearance(emoji: nil, color: .red, emojiSource: nil, colorSource: .rule(0)))
        #expect(preview["olympus"]?.source == "Red from rule 1")
        #expect(preview["alfred-dj"]?.appearance == LeoAgentAppearance(emoji: "🎧", color: .pink, emojiSource: .manual, colorSource: .rule(1)))
        #expect(preview["rocket"]?.appearance == nil)
        #expect(preview["rocket"]?.source == "No rule matches")

        model.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        let moved = Dictionary(uniqueKeysWithValues: model.preview.map { ($0.name, $0) })
        #expect(moved["alfred-dj"]?.appearance?.colorSource == .rule(0))
    }

    @Test func paneHooksDiscardAndReload() async {
        let (model, fake) = await loaded()
        model.add()
        #expect(model.hasUnsavedChanges)
        model.discardChanges()
        #expect(!model.hasUnsavedChanges)
        _ = try? await fake.setAppearanceRules([Self.alfred], ifMatch: model.revision ?? "")
        await model.reload(using: fake)
        #expect(model.rows.map(\.rule) == [Self.alfred])
    }
    @Test func reloadSavesThroughTheNewClient() async {
        let (model, old) = await loaded()
        // The machine reconnected: the pane gets a fresh client for it.
        let fresh = await Self.seeded()
        await model.reload(using: fresh)
        let revision = model.revision
        model.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        await model.save()
        let write = LeoFakeConfigCall.setAppearanceRules([Self.alfred, Self.prod], ifMatch: revision ?? "")
        #expect(await fresh.calls.last == write)
        #expect(await !old.calls.contains(write))
        #expect(!model.isDirty)
    }

    @Test func reloadRecoversAFailedPane() async {
        let fake = await Self.seeded()
        await fake.failNextRead(with: URLError(.cannotConnectToHost))
        let model = LeoAppearanceSettingsModel(client: fake, revisions: LeoConfigRevisionTracker(), agents: { Self.agents })
        await model.load()
        guard case .failed = model.phase else { Issue.record("expected .failed, got \(model.phase)"); return }
        await model.reload(using: fake)
        #expect(model.phase == .ready)
        #expect(model.rows.map(\.rule) == [Self.prod, Self.alfred])
    }

    @Test func editsMadeDuringASaveSurviveIt() async throws {
        let (model, fake) = await loaded()
        model.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        await fake.holdWrites()
        let saving = Task { await model.save() }
        try await until { await fake.heldWriteCount == 1 }
        model.delete(model.rows[0].id)
        await fake.releaseWrites()
        await saving.value
        #expect(model.saved?.rules == [Self.alfred, Self.prod])
        #expect(model.rows.map(\.rule) == [Self.prod], "the edit made mid-save is kept")
        #expect(model.isDirty)
    }

    // MARK: Section rules

    @Test func withoutTheCapabilityTheFieldAndButtonAreHiddenButSectionsStillRoundTrip() async {
        let (older, fake) = await loaded(rules: [Self.incident, Self.prod])
        #expect(!older.supportsSectionRules && !older.canApplySectionRules)
        // PUT replaces the whole list, so editing another part must not drop a rule's section.
        older.update(older.rows[0].id, LeoAppearanceRule(field: "name", op: "contains", value: "olymp", emoji: "🚨", section: "Incident"))
        await older.save()
        let sent = await fake.calls.compactMap { call -> [LeoAppearanceRule]? in
            if case .setAppearanceRules(let rules, _) = call { rules } else { nil }
        }.last
        #expect(sent?.first?.section == "Incident")
        #expect(sent?.first?.emoji == "🚨")

        let (current, _) = await loaded(capabilities: Self.withSections)
        #expect(current.supportsSectionRules && current.canApplySectionRules)
    }

    @Test func aBlankDraftSectionIsFlaggedLikeTheDaemonDoes() async {
        let (model, _) = await loaded(capabilities: Self.withSections)
        model.update(model.rows[0].id, LeoAppearanceRule(field: "environments", op: "contains", value: "prod", color: "red", section: "   "))
        #expect(model.problem(at: 0) == "section must be at most 40 characters and not blank")
        #expect(!model.canSave)
    }

    @Test func aSectionSurvivesSaveAndReload() async throws {
        let (model, fake) = await loaded(capabilities: Self.withSections)
        model.update(model.rows[0].id, LeoAppearanceRule(field: "environments", op: "contains", value: "prod", color: "red", section: "Prod"))
        await model.save()
        #expect(try await fake.appearanceRules().rules.first?.section == "Prod")
        #expect(!model.isDirty)
        await model.reload(using: fake)
        #expect(model.rows.first?.rule.section == "Prod")
    }

    @Test func sectionNamesComeFromTheHostLayout() async {
        let (model, _) = await loaded(capabilities: Self.withSections, sectionNames: { ["Incident", "Work"] })
        #expect(model.sectionNames == ["Incident", "Work"])
    }

    @Test func applyReportsWhatWasPlacedAndCreated() async {
        let results = [
            LeoSectionRulesResult(placed: [.init(agent: "a", section: "Incident"), .init(agent: "b", section: "Incident"), .init(agent: "c", section: "Work")], createdSections: ["Incident"]),
            LeoSectionRulesResult(placed: [.init(agent: "a", section: "Work")], createdSections: []),
            LeoSectionRulesResult(placed: [.init(agent: "a", section: "X"), .init(agent: "b", section: "Y")], createdSections: ["X", "Y"]),
            LeoSectionRulesResult(placed: [], createdSections: []),
        ]
        let expected = [
            "Placed 3 agents · created Incident", "Placed 1 agent",
            "Placed 2 agents · created X, Y", "No ungrouped agents match a section rule",
        ]
        for (result, text) in zip(results, expected) {
            let (model, _) = await loaded(capabilities: Self.withSections, applyRules: { result })
            #expect(model.applyResultText == nil)
            await model.applySectionRules()
            #expect(model.applyResultText == text)
            #expect(!model.isApplying)
        }
    }

    @Test func applyFailureIsShownAndDraftEditsBlockApply() async {
        let (model, _) = await loaded(
            capabilities: Self.withSections, applyRules: { throw LeoDaemonError.daemon(code: "unavailable", message: "layout store offline", matches: []) }
        )
        await model.applySectionRules()
        #expect(model.applyResultText == "Couldn’t apply: layout store offline")
        // The daemon applies the saved rules, so an unsaved draft has to be saved first.
        model.add()
        #expect(!model.canApplySectionRules)
    }

    @Test func previewShowsTheResolvedSectionOnlyWhereSupported() async {
        let (model, _) = await loaded(rules: [Self.incident, Self.prod], capabilities: Self.withSections)
        let preview = Dictionary(uniqueKeysWithValues: model.preview.map { ($0.name, $0) })
        #expect(preview["olympus"]?.section == "Incident")
        #expect(preview["rocket"]?.section == nil)
        let (older, _) = await loaded(rules: [Self.incident, Self.prod])
        #expect(older.preview.allSatisfy { $0.section == nil })
    }
}
