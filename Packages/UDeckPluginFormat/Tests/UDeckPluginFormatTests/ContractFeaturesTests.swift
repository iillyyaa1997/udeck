import Foundation
import Testing
@testable import UDeckPluginFormat

/// The registry of which uDeck release first had each part of the plugin
/// contract, and `minUDeck` worked out from it (rule 19).
@Suite("The contract's releases")
struct ContractFeaturesTests {
    /// Every part of the contract, listed from the code that reads it — the
    /// decoders' keys and the enums' cases — never from a list of its own.
    /// What a producer and a card's action are handed is listed from the app,
    /// in its tests (`PollExecutionTests.environmentIsDated`,
    /// `actionEnvironmentIsDated`), where those environments are built. What
    /// the decoder reads outside the contract — `restart` — is not in it.
    static var fromTheCode: [ContractFeature] {
        var features: [ContractFeature] = []
        features += PluginManifest.CodingKeys.allCases.map(\.stringValue)
            .filter { !ContractFeatures.outsideTheContract.contains($0) }.map { .manifestField($0) }
        features += PluginKind.allCases.map { .pluginKind($0.rawValue) }
        features += PermissionRequest.CodingKeys.allCases.map { .permission($0.stringValue) }
        features += WindowHints.CodingKeys.allCases.map { .windowField($0.stringValue) }
        features += SettingDeclaration.CodingKeys.allCases.map { .settingField($0.stringValue) }
        features += SettingDeclaration.Kind.allCases.map { .settingType($0.rawValue) }
        features += SettingOption.CodingKeys.allCases.map { .optionField($0.stringValue) }
        features += SettingGroup.CodingKeys.allCases.map { .settingGroupField($0.stringValue) }
        features += MeterPart.CodingKeys.allCases.map { .rowField(row: "meter.parts", field: $0.stringValue) }
        features.append(.translations)
        features += ManifestTranslation.CodingKeys.allCases.map { .translationField($0.stringValue) }
        features += SettingTranslation.CodingKeys.allCases.map { .settingTranslationField($0.stringValue) }
        features += Card.CodingKeys.allCases.map { .cardField($0.stringValue) }
        features += CardState.allCases.map { .cardState($0.rawValue) }
        features += CardRow.Kind.allCases.map { .row($0.rawValue) }
        features += MeterRow.CodingKeys.allCases.map { .rowField(row: "meter", field: $0.stringValue) }
        features += ListItem.CodingKeys.allCases.map { .rowField(row: "list", field: $0.stringValue) }
        features += SparkRow.CodingKeys.allCases.map { .rowField(row: "spark", field: $0.stringValue) }
        features += CardTable.CodingKeys.allCases.map { .rowField(row: "table", field: $0.stringValue) }
        features += CardTableColumn.CodingKeys.allCases.map { .rowField(row: "table.columns", field: $0.stringValue) }
        features += CanvasRow.CodingKeys.allCases.map { .rowField(row: "canvas", field: $0.stringValue) }
        features += ChipItem.CodingKeys.allCases.map { .rowField(row: "chips", field: $0.stringValue) }
        features += FeedEntry.CodingKeys.allCases.map { .rowField(row: "feed", field: $0.stringValue) }
        features += AskRow.CodingKeys.allCases.map { .rowField(row: "ask", field: $0.stringValue) }
        features += AskButton.CodingKeys.allCases.map { .rowField(row: "ask.buttons", field: $0.stringValue) }
        features += InputRow.CodingKeys.allCases.map { .rowField(row: "input", field: $0.stringValue) }
        features += InputFill.CodingKeys.allCases.map { .rowField(row: "input.fill", field: $0.stringValue) }
        features += InputSuggest.CodingKeys.allCases.map { .rowField(row: "input.suggest", field: $0.stringValue) }
        features += SuggestTab.CodingKeys.allCases.map { .rowField(row: "input.suggest.tabs", field: $0.stringValue) }
        features += SuggestItem.CodingKeys.allCases.map { .rowField(row: "input.suggest.items", field: $0.stringValue) }
        features += SuggestFound.CodingKeys.allCases.map { .rowField(row: "input.suggest.found", field: $0.stringValue) }
        features += BarRow.CodingKeys.allCases.map { .rowField(row: "bar", field: $0.stringValue) }
        features += BarItem.Kind.allCases.map { .rowField(row: "bar.items", field: $0.rawValue) }
        features += BarTitle.CodingKeys.allCases.map { .rowField(row: "bar.title", field: $0.stringValue) }
        features += BarTitle.CodingKeys.allCases.map { .rowField(row: "bar.mark", field: $0.stringValue) }
        features += BarTitle.CodingKeys.allCases.map { .rowField(row: "bar.note", field: $0.stringValue) }
        features += CardGroup.CodingKeys.allCases.map { .rowField(row: "group", field: $0.stringValue) }
        features += CardNote.CodingKeys.allCases.map { .rowField(row: "note", field: $0.stringValue) }
        features += CardFigure.CodingKeys.allCases.map { .rowField(row: "figure", field: $0.stringValue) }
        features += CardActions.CodingKeys.allCases.map { .rowField(row: "actions", field: $0.stringValue) }
        features += CardActionItem.CodingKeys.allCases.map { .rowField(row: "actions.items", field: $0.stringValue) }
        features += CardFacts.CodingKeys.allCases.map { .rowField(row: "facts", field: $0.stringValue) }
        features += CardFact.CodingKeys.allCases.map { .rowField(row: "facts.items", field: $0.stringValue) }
        features += SparkMark.CodingKeys.allCases.map { .rowField(row: "spark.limit", field: $0.stringValue) }
        features += SparkMark.CodingKeys.allCases.map { .rowField(row: "spark.forecast", field: $0.stringValue) }
        features += BarBadge.CodingKeys.allCases.map { .rowField(row: "bar.badge", field: $0.stringValue) }
        features += Self.ringsAndLists
        features += CardMenu.CodingKeys.allCases.map { .rowField(row: "menu", field: $0.stringValue) }
        features += BarButton.CodingKeys.allCases.map { .rowField(row: "bar.button", field: $0.stringValue) }
        features += MenuOption.CodingKeys.allCases.map { .rowField(row: "menu.options", field: $0.stringValue) }
        features += MenuOptionButton.CodingKeys.allCases.map { .rowField(row: "menu.options.button", field: $0.stringValue) }
        features += CardTone.allCases.map { .tone($0.rawValue) }
        features += BarIcon.allCases.map { .barIcon($0.rawValue) }
        features += MenuStyle.allCases.map { .menuStyle($0.rawValue) }
        features += MenuGroup.CodingKeys.allCases.map { .rowField(row: "menu.groups", field: $0.stringValue) }
        features += MenuAction.CodingKeys.allCases.map { .rowField(row: "menu.actions", field: $0.stringValue) }
        features += MenuColor.allCases.map { .menuColor($0.rawValue) }
        features += CardIcon.allCases.map { .listIcon($0.rawValue) }
        features += CardTableColumn.Alignment.allCases.map { .tableAlignment($0.rawValue) }
        features += CardAction.CodingKeys.allCases.map { .actionField($0.stringValue) }
        features += CardAttention.CodingKeys.allCases.map { .rowField(row: "attention", field: $0.stringValue) }
        features += CardLook.CodingKeys.allCases.map { .rowField(row: "look", field: $0.stringValue) }
        features += BadgePart.CodingKeys.allCases.map { .rowField(row: "bar.badge.parts", field: $0.stringValue) }
        features += CardSide.CodingKeys.allCases.map { .rowField(row: "side", field: $0.stringValue) }
        features += SideSection.CodingKeys.allCases.map { .rowField(row: "side.sections", field: $0.stringValue) }
        features += SideItem.CodingKeys.allCases.map { .rowField(row: "side.items", field: $0.stringValue) }
        features += SideButton.CodingKeys.allCases.map { .rowField(row: "side.buttons", field: $0.stringValue) }
        return features
    }

    /// After 0.9.55: every account's limits as rings, and a setting the plugin fills itself (task 40).
    static let ringsAndLists: [ContractFeature] = [.rowField(row: "bar.badge", field: "rings")]
        + BadgeRing.CodingKeys.allCases.map { .rowField(row: "bar.badge.rings", field: $0.stringValue) }
        + [.message("list")]
        + SettingList.CodingKeys.allCases.map { .messageField(message: "list", field: $0.stringValue) }
        + SettingList.Item.CodingKeys.allCases.map { .messageField(message: "list.items", field: $0.stringValue) }

    @Test("every part of the contract the code reads has the release it came in")
    func everythingIsRegistered() {
        let missing = Self.fromTheCode.filter { ContractFeatures.release(of: $0) == nil }
        #expect(missing.isEmpty, "not in ContractFeatures.registry: \(missing)")
        #expect(Self.fromTheCode.count > 90)
    }

    /// And nothing is in the registry that the code does not read: a part of
    /// the contract that went away would otherwise keep a date nobody checks.
    @Test("the registry holds nothing the code does not read")
    func nothingStale() {
        let known = Set(Self.fromTheCode)
        let stale = ContractFeatures.registry.keys.filter {
            switch $0 {
            case .environment, .actionEnvironment: return false // the app's tests hold these
            default: return !known.contains($0)
            }
        }
        #expect(stale.isEmpty, "\(stale)")
    }

    /// `restart` is decoded by uDeck and described by no part of the contract
    /// (docs/plugin-api.md): the strict check calls it rule 12, and the
    /// registry dates it only when the contract takes it in.
    @Test("restart is read by uDeck's decoder and is no part of the contract")
    func restartIsOutside() {
        #expect(ContractFeatures.outsideTheContract == ["restart"])
        #expect(PluginManifest.CodingKeys.allCases.map(\.stringValue).contains("restart"))
        #expect(ContractFeatures.release(of: .manifestField("restart")) == nil)
    }

    /// At a release, `.next` becomes the release's number and `reviewedAt`
    /// its version; this fails until both are done.
    @Test("the registry was brought up to date for this release")
    func reviewedForThisRelease() throws {
        #expect(ContractFeatures.reviewedAt == UDeckRelease.version,
                "UDeckRelease.version moved: turn every .next into .released(\(UDeckRelease.version)) and move reviewedAt")
        let current = try #require(SemanticVersion(UDeckRelease.version))
        for (feature, release) in ContractFeatures.registry {
            if case .released(let version) = release { #expect(version <= current, "\(feature) is dated after this release") }
        }
    }

    /// Measured with git for every release tag: all of it was in v0.1.0,
    /// except `minUDeck`, which came in 0.6.0 — and nothing is waiting for a
    /// release.
    @Test("what the registry says now: v0.1.0 for everything, minUDeck from 0.6.0, the interactive rows from 0.9.1, bars from 0.9.4")
    func whatItSaysNow() throws {
        let first = ContractRelease.released(SemanticVersion(major: 0, minor: 1, patch: 0))
        let interactive: Set<String> = ["chips", "feed", "ask", "ask.buttons", "input"]
        let bars: Set<String> = ["bar", "bar.items", "bar.title", "bar.badge", "bar.button", "menu", "menu.options"]
        let next: Set<ContractFeature> = [.rowField(row: "input", field: "pickers"), .rowField(row: "feed", field: "name"),
                                          .rowField(row: "feed", field: "label")]
        // 0.9.10: what waits for the person.
        let waiting: Set<ContractFeature> = [.cardField("attention"), .rowField(row: "attention", field: "count"),
                                             .rowField(row: "attention", field: "ask")]
        // 0.9.14: a button at a menu option's end.
        let optionButtons: Set<ContractFeature> = [.rowField(row: "menu.options", field: "button"),
                                                   .rowField(row: "menu.options.button", field: "id"),
                                                   .rowField(row: "menu.options.button", field: "label")]
        // 0.9.17: files sent with a message.
        let inputFiles: Set<ContractFeature> = [.rowField(row: "input", field: "files")]
        // 0.9.23: a message's files in the feed.
        let feedFiles: Set<ContractFeature> = [.rowField(row: "feed", field: "files")]
        // 0.9.25: what a field suggests.
        let suggest = ContractFeatures.registry.keys.filter {
            if case .rowField(let row, let field) = $0 { row.hasPrefix("input.suggest") || (row == "input" && field == "suggest") } else { false }
        }
        // 0.9.24: a badge that turns while busy, and its shorter forms.
        let liveBadge: Set<ContractFeature> = [.rowField(row: "bar.badge", field: "busy"),
                                               .rowField(row: "bar.badge", field: "shorter")]
        // 0.9.19: text a plugin puts into its field.
        let inputFill: Set<ContractFeature> = [.rowField(row: "input", field: "fill"),
                                               .rowField(row: "input.fill", field: "id"),
                                               .rowField(row: "input.fill", field: "text")]
        // 0.9.32: settings in groups with a preview, a badge's details, a meter's parts.
        var groups: Set<ContractFeature> = [.manifestField("settingGroups"), .translationField("settingGroups"),
                                            .settingField("group"), .settingField("section"),
                                            .settingTranslationField("section")]
        for field in ["id", "label", "preview"] { groups.insert(.settingGroupField(field)) }
        groups.insert(.rowField(row: "bar.badge", field: "details"))
        groups.insert(.rowField(row: "meter", field: "parts"))
        for field in ["value", "label", "note", "tone"] { groups.insert(.rowField(row: "meter.parts", field: field)) }
        // 0.9.35: a picker's panel, its styles, the browser's icon.
        let panel: Set<ContractFeature> = Set(["panel", "style", "pin", "marks", "settings"].map { .rowField(row: "menu", field: $0) }
            + MenuStyle.allCases.map { .menuStyle($0.rawValue) } + [.barIcon("browser")])
        // 0.9.37: a menu's group headings, right-click menus and drops, an
        // option button's note, a feed's earlier entries.
        let menuGroups: Set<ContractFeature> = Set(
            [.rowField(row: "menu", field: "groups"), .rowField(row: "menu.options", field: "actions"),
             .rowField(row: "menu.options.button", field: "note"), .rowField(row: "feed", field: "before")]
                + MenuGroup.CodingKeys.allCases.filter { $0 != .markNote }.map { .rowField(row: "menu.groups", field: $0.stringValue) }
                + MenuAction.CodingKeys.allCases.map { .rowField(row: "menu.actions", field: $0.stringValue) }
                + MenuColor.allCases.map { .menuColor($0.rawValue) })
        // 0.9.39: a card's look, the colour setting, a
        // badge of parts and the menu it opens.
        let look: Set<ContractFeature> = Set([.cardField("look"), .settingType("color"),
                                              .rowField(row: "bar.badge", field: "parts"), .rowField(row: "bar.badge", field: "menu")]
            + CardLook.CodingKeys.allCases.map { .rowField(row: "look", field: $0.stringValue) }
            + BadgePart.CodingKeys.allCases.map { .rowField(row: "bar.badge.parts", field: $0.stringValue) })
        // 0.9.40: a group heading's markNote, a card's side.
        let side: Set<ContractFeature> = Set([.rowField(row: "menu.groups", field: "markNote"), .cardField("side")]
            + CardSide.CodingKeys.allCases.map { .rowField(row: "side", field: $0.stringValue) }
            + SideSection.CodingKeys.allCases.filter { ![.pinned, .parent, .actions].contains($0) }
                .map { .rowField(row: "side.sections", field: $0.stringValue) }
            + SideItem.CodingKeys.allCases.filter { $0 != .pinned }.map { .rowField(row: "side.items", field: $0.stringValue) }
            + SideButton.CodingKeys.allCases.map { .rowField(row: "side.buttons", field: $0.stringValue) })
        // 0.9.42: an answer's pages.
        let pages: Set<ContractFeature> = [.rowField(row: "feed", field: "pages")]
        // 0.9.43: a field's history, a feed's ends held back.
        let coming: Set<ContractFeature> = [.rowField(row: "input", field: "history"), .rowField(row: "feed", field: "more"),
                                           .rowField(row: "feed", field: "after")]
        // 0.9.45: whose a field's text is.
        let drafts: Set<ContractFeature> = [.rowField(row: "input", field: "draft")]
        // 0.9.47: a meter on one line, a line over a bar.
        let limitsList: Set<ContractFeature> = [.rowField(row: "meter", field: "inline"), .rowField(row: "bar", field: "divider")]
        // 0.9.52: an account and its limits as a tile.
        let tiles: Set<ContractFeature> = Set([.row("group"), .row("note")]
            + CardGroup.CodingKeys.allCases.map { .rowField(row: "group", field: $0.stringValue) }
            + CardNote.CodingKeys.allCases.map { .rowField(row: "note", field: $0.stringValue) }
            + ["mark", "note"].map { .rowField(row: "bar.items", field: $0) }
            + ["bar.mark", "bar.note"].flatMap { row in ["text", "tone"].map { .rowField(row: row, field: $0) } })
        // 0.9.53: a heading over a part of a picker's panel.
        let sections: Set<ContractFeature> = [.rowField(row: "menu", field: "section")]
        // 0.9.54: pinned sections and chats, a section a part of another, a heading's menu.
        let pins: Set<ContractFeature> = Set(["pinned", "parent", "actions"].map { .rowField(row: "side.sections", field: $0) }
            + [.rowField(row: "side.items", field: "pinned")])
        // After 0.9.54: the window of a chat's context (Q292–Q295).
        let context: Set<ContractFeature> = Set(["figure", "heading", "actions", "facts"].map { .row($0) }
            + CardFigure.CodingKeys.allCases.map { .rowField(row: "figure", field: $0.stringValue) }
            + CardActions.CodingKeys.allCases.map { .rowField(row: "actions", field: $0.stringValue) }
            + CardActionItem.CodingKeys.allCases.map { .rowField(row: "actions.items", field: $0.stringValue) }
            + CardFacts.CodingKeys.allCases.map { .rowField(row: "facts", field: $0.stringValue) }
            + CardFact.CodingKeys.allCases.map { .rowField(row: "facts.items", field: $0.stringValue) }
            + ["style", "top", "limit", "forecast"].map { .rowField(row: "spark", field: $0) }
            + ["spark.limit", "spark.forecast"].flatMap { row in ["value", "text"].map { .rowField(row: row, field: $0) } })
        for (feature, release) in ContractFeatures.registry where feature != .manifestField("minUDeck") {
            switch feature {
            case _ where Self.ringsAndLists.contains(feature):
                #expect(release == .next, "\(feature)")
            case _ where context.contains(feature):
                #expect(release == .next, "\(feature)")
            case _ where pins.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 54)), "\(feature)")
            case _ where sections.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 53)), "\(feature)")
            case _ where tiles.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 52)), "\(feature)")
            case _ where limitsList.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 47)), "\(feature)")
            case _ where drafts.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 45)), "\(feature)")
            case _ where coming.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 43)), "\(feature)")
            case _ where pages.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 42)), "\(feature)")
            case _ where side.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 40)), "\(feature)")
            case _ where look.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 39)), "\(feature)")
            case _ where menuGroups.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 37)), "\(feature)")
            case _ where panel.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 35)), "\(feature)")
            case _ where groups.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 32)), "\(feature)")
            case _ where suggest.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 25)), "\(feature)")
            case _ where liveBadge.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 24)), "\(feature)")
            case _ where feedFiles.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 23)), "\(feature)")
            case _ where inputFill.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 19)), "\(feature)")
            case _ where inputFiles.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 17)), "\(feature)")
            case _ where optionButtons.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 14)), "\(feature)")
            case _ where waiting.contains(feature):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 10)), "\(feature)")
            case _ where next.contains(feature), .tone, .barIcon:
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 4)), "\(feature)")
            case .row(let row) where bars.contains(row), .rowField(let row, _) where bars.contains(row):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 4)), "\(feature)")
            case .row(let row) where interactive.contains(row), .rowField(let row, _) where interactive.contains(row):
                #expect(release == .released(SemanticVersion(major: 0, minor: 9, patch: 1)), "\(feature)")
            default:
                #expect(release == first, "\(feature)")
            }
        }
        let read = ContractRelease.released(SemanticVersion(major: 0, minor: 6, patch: 0))
        #expect(ContractFeatures.minimumUDeckReadFrom == read)
        #expect(ContractFeatures.release(of: .manifestField("minUDeck")) == Optional(read))
        #expect(Set(ContractFeatures.registry.filter { $0.value == .next }.keys) == context.union(Self.ringsAndLists),
                "what waits for a release")
        // The release after this one, which has no number yet: after every
        // released one, and met only by a uDeck after this one.
        let current = try #require(SemanticVersion(UDeckRelease.version))
        #expect(ContractRelease.released(SemanticVersion(major: 99, minor: 0, patch: 0)) < .next)
        #expect(read < .next)
        #expect(!ContractRelease.next.isMet(by: current))
        #expect(ContractRelease.next.isMet(by: current.next))
        #expect(ContractRelease.next.description == "the uDeck release after \(UDeckRelease.version)")
    }

    // MARK: - What a manifest uses

    func object(_ text: String) throws -> StrictJSON.Object {
        try #require(StrictJSON.parse(Array(text.utf8)).value?.object, "\(text)")
    }

    @Test("a manifest uses the fields it gives, the types its settings have, and its translations")
    func used() throws {
        let manifest = try object("""
            {"id": "x", "kind": "poll", "minUDeck": "0.6.0", "homepage": null, "made-up": 1,
             "permissions": {"exec": ["df"], "screen": null},
             "settings": [{"key": "k", "type": "enum", "options": [{"value": "a", "label": "A"}]}],
             "window": {"minWidth": 2}, "restart": {"mode": "never"}}
            """)
        // `restart` is decoded and outside the contract: nothing of it is used.
        let used = ContractFeatures.used(by: manifest, translations: [try object(#"{"name": "X", "settings": {"k": {"help": "h"}}}"#)])
        #expect(used == [
            .manifestField("id"), .manifestField("kind"), .manifestField("permissions"), .manifestField("settings"),
            .manifestField("window"), .pluginKind("poll"), .permission("exec"),
            .settingField("key"), .settingField("type"), .settingField("options"), .settingType("enum"),
            .optionField("value"), .optionField("label"), .windowField("minWidth"),
            .translations, .translationField("name"), .translationField("settings"),
            .settingTranslationField("help"),
        ])
        #expect(ContractFeatures.used(by: manifest, translations: []).contains(.translations) == false)
    }

    // MARK: - Rule 19

    func rule19(_ manifest: String, registry: [ContractFeature: ContractRelease] = ContractFeatures.registry) throws -> [CheckFinding] {
        var report = CheckReport()
        ContractFeatures.checkMinimumUDeck(try object(manifest), translations: [], path: "m.json", registry: registry,
                                           report: &report)
        return report.findings
    }

    /// With the registry as it is, no plugin needs `minUDeck`: everything
    /// it can use came in 0.1.0. uDeck reads the field from 0.6.0 on, so one
    /// that declares 0.6.0 or lower is told it does nothing; one that declares
    /// a later release is left alone — the author may know of a change in how
    /// uDeck behaves that no part of the contract names.
    @Test("minUDeck is said to do nothing up to 0.6.0, the release that reads it, and is the author's above it")
    func doesNothing() throws {
        #expect(try rule19(#"{"id": "x", "kind": "poll"}"#).isEmpty)
        #expect(try rule19(#"{"id": "x", "minUDeck": null}"#).isEmpty)
        // Below the first release, nothing a plugin uses is there.
        #expect(try rule19(#"{"id": "x", "kind": "poll", "minUDeck": "0.0.0"}"#).map(\.message)
                == ["\"minUDeck\" is 0.0.0, and the plugin needs uDeck 0.1.0"])
        for declared in ["0.1.0", "0.5.0", "0.5.999999999", "0.6.0"] {
            let findings = try rule19(#"{"id": "x", "kind": "poll", "minUDeck": "\#(declared)"}"#)
            #expect(findings.map(\.level) == [.warning], "\(declared)")
            #expect(findings.first?.rule == CheckRule.minimumUDeck)
            #expect(findings.first?.message == "\"minUDeck\" is \(declared), which does nothing: \"minUDeck\" is read from "
                    + "uDeck 0.6.0 on, and every uDeck that reads it is \(declared) or later; leave it out", "\(declared)")
        }
        for declared in ["0.6.1", "0.7.0", "1.0.0", "99.0.0"] {
            #expect(try rule19(#"{"id": "x", "kind": "poll", "minUDeck": "\#(declared)"}"#).isEmpty, "\(declared)")
        }
        #expect(try rule19(#"{"id": "x", "minUDeck": "0.1"}"#).isEmpty, "not a version: rule 4 says so")
        #expect(try rule19(#"{"id": "x", "minUDeck": 5}"#).isEmpty, "not text: rule 3 says so")
    }

    /// Before the release that reads `minUDeck` has its number — as before
    /// 0.6.0, and as for any part of the contract added with `.next` — the
    /// smallest number it can have is the line: the version right after this
    /// one. Up to it, the field does nothing; past it, it may be above that
    /// release, and keeps every uDeck before it out, as the author meant.
    @Test("with minUDeck's release not named yet, it does nothing up to the smallest number that release can have")
    func doesNothingBeforeItsRelease() throws {
        var registry = ContractFeatures.registry
        registry[.manifestField("minUDeck")] = .next
        let current = try #require(SemanticVersion(UDeckRelease.version))
        let first = current.next
        for declared in ["0.1.0", "\(current)", "\(first)"] {
            let findings = try rule19(#"{"id": "x", "kind": "poll", "minUDeck": "\#(declared)"}"#, registry: registry)
            #expect(findings.map(\.level) == [.warning], "\(declared)")
            #expect(findings.first?.message.contains("is read from the uDeck release after \(current) on") == true,
                    "\(findings)")
        }
        for declared in ["\(first.next)", "\(SemanticVersion(major: current.major, minor: current.minor + 1, patch: 0))", "99.0.0"] {
            #expect(try rule19(#"{"id": "x", "kind": "poll", "minUDeck": "\#(declared)"}"#, registry: registry).isEmpty,
                    "\(declared)")
        }
    }

    /// Whatever release reads `minUDeck`, once it has its number the line is
    /// that number: at it or below, the field does nothing; above, the
    /// author's choice.
    @Test("with minUDeck's release named, it does nothing up to that release and is the author's above it")
    func doesNothingUpToItsRelease() throws {
        var registry = ContractFeatures.registry
        registry[.manifestField("minUDeck")] = .released(SemanticVersion(major: 0, minor: 8, patch: 0))
        for declared in ["0.6.0", "0.7.9", "0.8.0"] {
            #expect(try rule19(#"{"id": "x", "minUDeck": "\#(declared)"}"#, registry: registry).map(\.level) == [.warning],
                    "\(declared)")
        }
        for declared in ["0.8.1", "1.0.0"] {
            #expect(try rule19(#"{"id": "x", "minUDeck": "\#(declared)"}"#, registry: registry).isEmpty, "\(declared)")
        }
    }

    /// A registry with a newer part in it — what the next release will bring
    /// the first time the contract grows.
    static let grown: [ContractFeature: ContractRelease] = {
        var registry = ContractFeatures.registry
        registry[.settingType("enum")] = .released(SemanticVersion(major: 0, minor: 8, patch: 0))
        registry[.manifestField("minUDeck")] = .released(SemanticVersion(major: 0, minor: 6, patch: 0))
        return registry
    }()

    static let usesEnum = #"{"id": "x", "settings": [{"key": "k", "type": "enum"}]"#

    @Test("a declared minUDeck below what the plugin uses is an error, and naming it is enough")
    func belowWhatItUses() throws {
        let below = try rule19(Self.usesEnum + #", "minUDeck": "0.7.9"}"#, registry: Self.grown)
        #expect(below.map(\.level) == [.error])
        #expect(below.first?.message.contains("uDeck 0.8.0") == true)
        #expect(below.first?.message.contains("setting type \"enum\"") == true)
        #expect(try rule19(Self.usesEnum + #", "minUDeck": "0.8.0"}"#, registry: Self.grown).isEmpty)
        #expect(try rule19(Self.usesEnum + #", "minUDeck": "1.0.0"}"#, registry: Self.grown).isEmpty)
        // Left out, it lets every uDeck that reads it install the plugin.
        let absent = try rule19(Self.usesEnum + "}", registry: Self.grown)
        #expect(absent.map(\.level) == [.error])
        #expect(absent.first?.message.contains("no \"minUDeck\"") == true)
        // What came before the first uDeck that reads minUDeck needs nothing.
        #expect(try rule19(#"{"id": "x", "settings": [{"key": "k", "type": "int"}]}"#, registry: Self.grown).isEmpty)
    }

    @Test("a part not released yet is met only by a uDeck after this one")
    func unreleased() throws {
        // As if an earlier release had read minUDeck already, so that a
        // declared version after this one is not one that does nothing.
        var registry = Self.grown
        registry[.manifestField("minUDeck")] = .released(SemanticVersion(major: 0, minor: 3, patch: 0))
        registry[.settingType("enum")] = .next
        #expect(try rule19(Self.usesEnum + #", "minUDeck": "\#(UDeckRelease.version)"}"#, registry: registry).map(\.level) == [.error])
        let after = SemanticVersion(UDeckRelease.version).map { SemanticVersion(major: $0.major, minor: $0.minor, patch: $0.patch + 1) }!
        #expect(try rule19(Self.usesEnum + #", "minUDeck": "\#(after)"}"#, registry: registry).isEmpty)
    }
}
