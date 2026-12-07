import AppKit
import Observation
import UDeckCore

/// Everything the panel shows, and the one place that changes it.
///
/// The shell owns no content of its own. What appears in the panel is whatever
/// the installed plugins produce, so this object's job is to know which plugins
/// exist, which the operator has permitted, when to run them, and what they last
/// said. An install with no plugins leaves it holding nothing — a legitimate
/// state, and the first one anybody sees.
@MainActor
@Observable
public final class DeckModel {
    public private(set) var settings: AppSettings
    public internal(set) var layout: DeckLayout
    public private(set) var plugins: [DiscoveredPlugin] = []
    public internal(set) var snapshots: [String: PluginSnapshot] = [:]
    /// The cards plugins drew for their settings groups — `plugin/group` —
    /// to show beside them in Settings (`ResidentMessage.preview`, 0.9.32).
    public internal(set) var settingPreviews: [String: Card] = [:]
    /// The settings resident plugins fill themselves (`list`, task 40), by
    /// plugin, in the order they came — each the last said under its key.
    public internal(set) var settingLists: [String: [SettingList]] = [:]
    /// The settings group Settings shows with its preview now: asked again
    /// after each change of a setting of that plugin.
    @ObservationIgnored var previewShown: (plugin: PluginIdentifier, group: String)?
    /// A group of a plugin's settings asked for from its card (a picker's
    /// panel's link, 0.9.35): the plugin's page opens on it, and takes it.
    public struct SettingGroupRequest: Equatable, Sendable {
        public var plugin: PluginIdentifier
        public var group: String
    }
    public var requestedSettingGroup: SettingGroupRequest?
    /// The card a resident plugin printed for one of its places by name
    /// (`CardPlace.view`): what that window, or that place apart, shows
    /// instead of the plugin's card.
    public internal(set) var placeCards: [UUID: PluginSnapshot] = [:]
    public internal(set) var grants: PermissionGrants
    public internal(set) var pluginSettings: PluginSettings

    // MARK: - Plugins from a repository (DeckModel+Repository.swift)

    /// `installed.json`: where each plugin uDeck installed came from.
    public internal(set) var installed: InstalledPlugins
    /// Why `installed.json` could not be read, while it cannot. uDeck installs,
    /// updates and removes nothing meanwhile, since any of those would have to
    /// overwrite it.
    public internal(set) var installedProblem: String?
    /// Where each plugin folder stands — verified, modified, a folder of the
    /// operator's own — as of the last read of the plugins folder.
    public internal(set) var standings: [String: PluginStanding] = [:]
    /// What each installed plugin's folder hashed to, the last time it was
    /// hashed (`Reverification.trees`), and whether it may have changed since
    /// (`HashedTrees`). A plugin whose permission decision is held to its tree
    /// (`ConsentBasis`) runs only on a decision for exactly its tree, and not
    /// at all while its folder is not hashed: from the moment the plugins
    /// folder is read to be hashed again — an install, a removal, a change
    /// the watcher saw — until that hashing lands, its runs are skipped, and
    /// a copy put in place is never run on the decision its predecessor's
    /// tree had. Its loop and its card go by the tree last hashed, so a
    /// hashing that finds the same tree stops nothing.
    public internal(set) var treesOnDisk = HashedTrees()
    /// The official catalogue as the cache holds it, shown at once.
    public internal(set) var catalogue: Catalogue?
    /// What was last heard of the branch or the pull request each copy
    /// installed from one came from — its head, merged, closed, gone — asked
    /// at the catalogue's moments (`RefFollower`) and kept in
    /// `catalogue/official/followed.json`.
    public internal(set) var followed: FollowedRefs
    /// The heads those lines moved to, as the cache holds them: what each
    /// such copy's row offers (`RefOffer`), read with the catalogue.
    public internal(set) var refHeads: [String: RefHead] = [:]
    public internal(set) var catalogueState: CatalogueState
    public internal(set) var catalogueRefreshing = false
    /// The one install, update or removal running, if any. They run one after
    /// another, which is what keeps `installed.json` and the plugins folder
    /// from ever being written by two of them at once.
    public internal(set) var busyPlugin: String?
    /// **Update all** going through the copies an update waits for, one after
    /// another (`updateAll`), and the plugins it left to their rows because
    /// each warns first.
    public internal(set) var updatingAll = false
    public internal(set) var updateAllLeft: [String] = []
    /// Settings → Plugins: whose earlier versions each plugin's card lists, by
    /// the source the list was opened for (`InstalledRepositoryControls`) —
    /// kept here rather than on the card, which goes with a look at another
    /// tab or another plugin; emptied when the pane goes.
    public var earlierVersionsOpen: [String: String] = [:]

    /// What of uDeck's is under way that a restart into an update would cut
    /// short, the first of them — the panel out with somebody at the Mac
    /// (`PanelUse`), Settings in use (which the
    /// application knows and says), a Sign in, a plugin being installed,
    /// updated, removed or linked, a card action — or nil: it may restart.
    public func restartHold(settingsInUse: Bool) -> RestartHold? {
        let idle = personIdle()
        return RestartHold.first(
            panelOut: PanelUse.inUse(out: panelIsVisible, sinceAnyInput: idle.isFinite && idle >= 0 ? idle : nil,
                                     sinceWake: wokenAt.map { Date().timeIntervalSince($0) }, reading: FeedReading.shared.isAbove),
            settingsInUse: settingsInUse,
            signIn: signIns.values.contains(where: \.isUnderWay),
            // Between two of **Update all**'s copies nothing runs, and the
            // next is about to.
            pluginOperation: busyPlugin != nil || updatingAll, cardAction: actionProcesses.anyRunning
        )
    }

    /// Whether a form is open in Settings — **Add a source…**, a source's
    /// **Token…**, a link looked up under **Install from a link…** — which
    /// a restart would lose (`SettingsUse.formQuiet`).
    public var settingsFormOpen: Bool {
        sourceSheetOpen || sourceTokenOpen != nil || linkLookup != nil
    }

    /// Leaves the settings window's place for the launch after a restart
    /// into an update (`SettingsPlace`), in uDeck's folder.
    public func leaveSettingsPlace(_ place: SettingsPlace) {
        do {
            try JSONFileStore<SettingsPlace>(url: paths.settingsToReopenFile).save(place)
        } catch {
            DeckLog.updates.error("Settings' place was not left for the restart: \(String(describing: error), privacy: .public)")
        }
    }

    /// The place a restart into an update left, if it is fresh — and the
    /// file gone whatever it held (`SettingsPlace.take`).
    public func takeSettingsPlace() -> SettingsPlace? {
        SettingsPlace.take(from: JSONFileStore(url: paths.settingsToReopenFile))
    }

    /// Leaves that the panel was out for the launch after a restart into an
    /// update, and takes what one left (`PanelPlace`).
    public func leavePanelPlace(_ place: PanelPlace) {
        do {
            try JSONFileStore<PanelPlace>(url: paths.panelToReopenFile).save(place)
        } catch {
            DeckLog.updates.error("the panel's place was not left for the restart: \(String(describing: error), privacy: .public)")
        }
    }

    public func takePanelPlace() -> PanelPlace? {
        PanelPlace.take(from: JSONFileStore(url: paths.panelToReopenFile))
    }

    /// What the last operation on a plugin came to, when it did not succeed.
    public internal(set) var operationProblems: [String: OperationProblem] = [:]
    /// Earlier versions, as they were read.
    public internal(set) var histories: [String: HistoryLoad] = [:]
    /// The source each plugin's earlier versions were read from: they stand
    /// for its copy only while the copy is of that source (`EarlierVersions`).
    @ObservationIgnored var historySources: [String: String] = [:]
    /// What **Install from a link…** came to, while its sheet is open: the
    /// link being asked about, why it names nothing to install, the
    /// catalogue, or the plugins at a branch or a pull request
    /// (`lookUpLink`).
    public internal(set) var linkLookup: LinkLookup?
    /// When the installed plugins are asked whether they update themselves,
    /// and which of them failed to since their source was last read — said on
    /// their rows, and not tried again before the next read — one schedule per
    /// source (`AutoUpdateSchedules`, `updateVerifiedPlugins`).
    public internal(set) var autoUpdates = AutoUpdateSchedules()

    // MARK: - Sources of one's own (DeckModel+Sources.swift)

    /// `~/.udeck/sources.json` as it was last read: the sources the operator
    /// added, and the entries left out (`SourceList`).
    public internal(set) var sourceList = SourceList()
    /// Why `sources.json` cannot be used, while it cannot: no source of one's
    /// own is read, added or removed meanwhile, and the file is not written.
    public internal(set) var sourcesProblem: SourceList.Broken?
    /// Each source's catalogue as its cache holds it, by the source's id.
    public internal(set) var sourceCatalogues: [String: Catalogue] = [:]
    /// What each source's catalogue remembers between reads, by its id.
    public internal(set) var sourceStates: [String: CatalogueState] = [:]
    /// The sources being read now, or waiting their turn.
    public internal(set) var sourcesRefreshing: Set<String> = []
    /// **Add a source…**: whether its sheet is open, what its field holds —
    /// **Add as a source…** fills it — and what **Look up** came to.
    public var sourceSheetOpen = false
    public var sourceField = "" {
        // The token step is for the address that was looked up: another
        // address in the field, and the step and what was pasted in it go.
        didSet {
            if let draft = addSourceDraft, SourceLookUp.link(sourceField, official: catalogueAddress) != draft.link {
                addSourceDraft = nil
            }
        }
    }
    public internal(set) var sourceAdding: SourceAdding?
    /// Whether the last **Look up** carried a token: what it came to is said
    /// as a token's (S4-20).
    public internal(set) var sourceAddingTokened = false
    /// The token step of **Add a source…** (S4-17): the address the
    /// anonymous look-up could not find — the step's link and the only
    /// address its token goes to — and the token pasted for it, in memory
    /// only, gone once it is kept, the address changes or the sheet closes.
    public var addSourceDraft: TokenDraft?
    /// Which source's **Token…** is open, if one is, and the token pasted
    /// under it — its own, never the Add sheet's; gone once it is kept,
    /// forgotten, the source removed or **Token…** closed.
    public var sourceTokenOpen: String?
    public var sourceTokenDraft = ""
    /// What a source says once, after its token was kept — the clipboard
    /// cleared (S4-20, item 20), a classic token's write scope (item 21) —
    /// and what the last **Token…** came to, by the source's id.
    public internal(set) var sourceNotices: [String: [Phrase]] = [:]
    /// What the last **Add** or **Remove…** of a source could not do, by the
    /// source's id — `""` for an **Add** — said where it was pressed.
    public internal(set) var sourceOperationProblems: [String: String] = [:]
    /// The lines a test build carries under **Your sources** (`TestBuild`).
    public let testBuild: [Phrase]
    /// **Sign in** (S4-23): the applications this build signs in as — none,
    /// and so no button, where Info.plist names none (`SignInApps`).
    public let signInApps: SignInApps
    /// What each **Sign in** is doing or came to, by the source's id — `""`
    /// for the token step of **Add a source…**.
    public internal(set) var signIns: [String: SignIn] = [:]
    /// Under a GitLab of one's own's **Token…**: the application id being
    /// pasted, written to `sources.json` when **Sign in** is pressed.
    public var sourceApplicationDraft = ""
    /// Each Sign in under way, by the same key: cancelled when its step
    /// closes, another starts, or the source goes.
    @ObservationIgnored var signInTasks: [String: Task<Void, Never>] = [:]
    /// The token a Sign in got and the check has not kept — in memory only —
    /// by the same key: what **Look up again** checks once the uDeck app is
    /// installed, with no new code to enter.
    @ObservationIgnored var signedInTokens: [String: SourceCredential] = [:]
    /// Each source's renewal of its token from Sign in (`TokenRenewal`), by
    /// its id: one per refresh token, shared by every client holding it.
    @ObservationIgnored var tokenRenewals: [String: TokenRenewal] = [:]
    /// The turn each Sign in of a source took when it was pressed: a token
    /// pasted, forgotten or removed after takes it from the Sign in, and
    /// the Sign in's token is then not kept (`SourceTokenBook`).
    @ObservationIgnored var signInTickets: [String: SourceTokenBook.Ticket] = [:]
    /// Each source's refresh tokens renewed away while uDeck runs: a lookup
    /// of the Keychain begun before a renewal, and back after it, brings the
    /// pair before — which the host no longer takes — and is not held over
    /// the renewed one.
    @ObservationIgnored var retiredRefreshTokens: [String: [Secret]] = [:]
    /// Which **Look up** of a source is the latest: an answer to an earlier
    /// one, or to a sheet closed since, is not shown over it.
    @ObservationIgnored var sourceLookups = 0
    /// Which read of each source's catalogue cache is the latest asked for.
    @ObservationIgnored var sourceCatalogueReads: [String: Int] = [:]
    /// The sources whose cache has been read since launch — nil or not:
    /// until it has, no copy of the source has its verification written.
    @ObservationIgnored var sourceCataloguesRead: Set<String> = []
    /// The last read of any source asked for: every read waits for the one
    /// before it — one at a time, the official source first (`inTurn`).
    @ObservationIgnored var readTail: Task<Void, Never>?
    /// The launch reads of the sources of one's own, apart from the official
    /// one's (`launchRefresh`): switching **Official catalogue** off cancels
    /// that one alone.
    var sourceLaunch: Task<Void, Never>?

    /// The running uDeck's own version, as `CFBundleShortVersionString` says it.
    public let udeckVersion: String
    /// The same, as a version — nil for a build somebody stamped by hand,
    /// which skips every `minUDeck` comparison rather than refusing everything.
    public let udeck: SemanticVersion?
    let endpoints: GitHubEndpoints
    let limits: RateLimitRecorder
    /// Where a test build reads each host `UDeckPluginsHostMap` names
    /// (`HostMap`): a GitLab's API, in the lab; none as shipped.
    let hostMap: [String: URL]
    /// Each GitLab source's limit, by its id (S4-16): its own, seeded from its
    /// `catalogue/<id>/state.json` and kept there — GitLab counts by
    /// limiters of its own, which a GitHub block must not stop. GitHub
    /// sources read without a token count against the official source's.
    @ObservationIgnored var gitLabLimits: [String: RateLimitRecorder] = [:]
    /// Each GitHub source read with its token: a limit of its own, by its id
    /// (S4-13), seeded from and kept in its state as a GitLab source's is.
    @ObservationIgnored var tokenLimits: [String: RateLimitRecorder] = [:]
    /// Every source's token, kept in one Keychain item and handed out only for
    /// its own origin (`CredentialVault`, S4-18). Asked only for a source
    /// whose `access` is not `none`: with no token anywhere, uDeck never
    /// touches the Keychain.
    @ObservationIgnored lazy var credentialVault = CredentialVault(
        store: KeychainCredentialStore(bundleIdentifier: Bundle.main.bundleIdentifier ?? "place.unicorns.udeck"))
    /// What the vault last handed out for each source, under a lease every
    /// client holding it asks before each request, and whose turn it is to
    /// change a token (`SourceTokenBook`).
    @ObservationIgnored var sourceTokens = SourceTokenBook()
    /// The token check under way for each source, cancelled by Forget and
    /// Remove — whose ticket takes its turn anyway.
    @ObservationIgnored var sourceTokenChecks: [String: Task<Void, Never>] = [:]
    /// The sources asked to be read again while a read of theirs was under
    /// way — the anonymous read after Forget — read once it ends.
    @ObservationIgnored var sourcesRereading: Set<String> = []
    /// The sources whose token is being forgotten — Forget the token, Remove…
    /// — nothing handed out for them until it is, and Remove… not offered.
    public internal(set) var sourcesForgetting: Set<String> = []
    /// The sources whose token is being written — Add with a token, Token… —
    /// from before the Keychain write until `sources.json` says so or the
    /// write is taken back: pruning leaves them alone. By the ticket of the
    /// write, so that only that write's end clears it.
    @ObservationIgnored var sourcesKeeping: [String: SourceTokenBook.Ticket] = [:]
    /// What **Look up** of a GitLab project is counted against, by host,
    /// before the project is a source: what **Add** seeds its limit from.
    @ObservationIgnored var lookUpLimits: [String: RateLimitRecorder] = [:]
    let trash: any PluginTrash
    var catalogueTimer: Timer?
    var launchRefresh: Task<Void, Never>?
    /// Plugins being replaced or removed, on which nothing starts, and the
    /// runs of each in flight — polls and card actions — so quieting one can
    /// wait for them to end.
    var pluginRuns = PluginQuiet()
    /// Card actions that are running, each in a process group of its own, so
    /// that quieting a plugin can end the ones that outlast the wait.
    let actionProcesses = ActionProcesses()
    /// Writes linked folders' run logs, off the main thread, one entry after
    /// another (`RunLog`).
    let runLogs = RunLogWriter()
    /// Which read of the catalogue is the latest asked for: a read that ends
    /// after a later one began is not shown over it (`reloadCatalogue`).
    @ObservationIgnored var catalogueReads = 0
    /// Whether the catalogue has been read since launch — nil or not. Until it
    /// has, no record's verification is written again (`Reverification.Head`).
    @ObservationIgnored var catalogueWasRead = false
    /// Which **Look up** is the latest: an answer to an earlier one, or to
    /// one closed since, is not shown over it.
    @ObservationIgnored var linkLookups = 0
    /// Which hashing of the installed plugins is the latest asked for: one that
    /// ends after a later one began is not applied over it (`reverify`).
    @ObservationIgnored var reverifications = 0
    /// The hashing running now, cancelled when a later one is asked for: it
    /// stops at its next folder rather than hashing to the end for nothing.
    @ObservationIgnored var reverifyTask: Task<Void, Never>?

    // MARK: - The udeck-plugin command (DeckModel+Command.swift)

    /// What is at `~/.local/bin/udeck-plugin`, as last asked.
    public internal(set) var commandState: CommandInstall.State = .notInstalled
    /// Whether the operator's shell finds the command, as last asked of it.
    public internal(set) var shellFindsCommand: ShellFinding = .notAsked
    /// What the last **Install command** or **Remove command** came to, when
    /// it did not work.
    public internal(set) var commandProblem: CommandInstall.Refusal?

    /// Whether a run log is on disk — what **Show the logs** waits for. Kept
    /// rather than asked of the disk where it is drawn: the pane is drawn again
    /// only when something it reads changes, and a file appearing is not that
    /// (measured in the lab on 2026-10-05: the log was written and the button
    /// never came, .build/e2e/20261005-003355Z, plugins.run-log-switch).
    public internal(set) var runLogsWritten = false

    /// Problems worth showing the operator: a settings file that would not
    /// parse, a layout that could not be written, a plugin whose windows had to
    /// be removed. Collected and shown rather than only logged, because a
    /// message in a log nobody reads is the same as no message — and a layout
    /// that quietly fails to save is the operator's arrangement disappearing
    /// with no explanation the next time they launch.
    public private(set) var problems: [String] = []

    public func clearProblems() { problems.removeAll() }

    /// Records a failure the operator needs to know about, keeping the most
    /// recent few rather than growing without bound.
    func record(_ description: String) {
        DeckLog.plugins.error("\(description, privacy: .public)")
        guard !problems.contains(description) else { return }
        problems.append(description)
        // Drop the newest rather than the oldest when full. The same failure
        // with a different byte count reads as a new entry, so a repeating
        // problem would otherwise push out the earlier ones the operator has
        // not read — and the first thing that went wrong is usually the one
        // worth reading.
        if problems.count > Self.maximumProblems {
            problems.removeLast(problems.count - Self.maximumProblems)
        }
    }

    private static let maximumProblems = 10

    /// Set by the shell so the model knows whether anybody is looking.
    public var panelIsVisible = false {
        didSet { if panelIsVisible != oldValue { visibilityChanged() } }
    }

    /// What uDeck tells a producer about how its card will be drawn
    /// (`Appearance.panel`: always dark, because the panel is).
    public let appearance: Appearance = .panel

    /// Told after the operator changes a setting, so the shell can rebuild
    /// anything that was created with one.
    public var onSettingsChanged: ((AppSettings) -> Void)?

    /// Told when Settings' shortcut field starts and stops recording, so the
    /// shell lets the shortcut go meanwhile (`PanelController.holdHotKey`).
    public var onShortcutRecording: ((Bool) -> Void)?

    /// The system refused the shortcut last handed to it — another application
    /// holds the same combination. Set by the shell; Settings says it beside
    /// the shortcut field.
    public var shortcutRefused = false

    public func shortcutRecording(_ recording: Bool) {
        onShortcutRecording?(recording)
    }

    /// Told after the plugins folder has been read, which now happens whenever
    /// something in it changes rather than only at launch. The menu-bar item
    /// carries whether any of them will not run, and that answer is only as
    /// current as the last thing that told it.
    public var onPluginsChanged: (() -> Void)?

    /// A window was shown in another place, or brought back to its cell: the
    /// shell opens or closes the windows of uDeck's own that show cards
    /// (`PlacesController`).
    public var onPlacesChanged: (() -> Void)?
    /// **Show** on a cell whose window is shown elsewhere: the shell brings
    /// that window, or that tab, to the front.
    public var onBringPlaceForward: ((UUID) -> Void)?
    /// A plugin asked for its window on the board to be shown: the shell
    /// brings the panel out.
    public var onRevealPanel: (() -> Void)?
    /// Where a window shown away from its cell is, the size it has there in
    /// cells: what its plugin is told (`ResidentEvent.size`).
    public internal(set) var placeSizes: [UUID: CellSize] = [:]
    /// How many columns a window with a side has left beside it (the
    /// release after 0.9.39): what its plugin is told, so that its card fits
    /// beside a widened list — a title line made shorter, not pushed past
    /// the edge.
    public internal(set) var sideLeft: [UUID: Int] = [:]
    /// The cards that have shown a conversation — a feed — since uDeck started:
    /// they go down to the panel's bottom (`GridRows.reachesBottom`), and stay
    /// there while such a card shows a page of its own for a while.
    public internal(set) var conversations: Set<UUID> = []
    /// The rows each card on the board takes where that is more than its own:
    /// it goes down to the panel's bottom (`cardShows`).
    var shownRows: [UUID: Int] = [:]
    /// The window whose card the panel shows as a whole tab now, chosen in
    /// its tab bar (`WindowPlace.tab`); nil while a tab of the board is shown.
    public internal(set) var tabShown: UUID?
    /// What the panel shows — a tab of the board, or a card shown as a whole
    /// one: the panel's size for it is kept under this (Q280).
    public var panelTab: String? { (tabShown ?? layout.selectedTab?.id)?.uuidString }
    /// All that the panel may show.
    public var panelTabs: [String] {
        (layout.tabs.map(\.id) + layout.windowsAway.filter { $0.place == .tab }.map(\.id)).map(\.uuidString)
    }
    /// The width of one column on the board as it was last drawn: what a
    /// window shown elsewhere is measured in.
    var gridColumnWidth: CGFloat = 150

    let paths: UDeckPaths
    private let executor: PollExecutor
    /// Resident plugins' processes (`ResidentRuns`).
    private let residents = ResidentRuns()
    /// Where resident plugins' processes run (`ResidentLauncher`): set by the
    /// application to its helper; nil, as uDeck's own children.
    public var residentLauncher: ResidentLauncher? {
        get { residents.launcher }
        set { residents.launcher = newValue }
    }
    /// The resident plugins whose process is running: their cards do not age
    /// while they are quiet.
    public private(set) var liveResidents: Set<PluginIdentifier> = []
    /// A resident plugin asked for a notification (`PluginNotice`).
    public var onPluginNotice: ((PluginIdentifier, PluginNotice) -> Void)?
    /// «Прослушать» in Settings → Звуки: one of uDeck's sounds at the
    /// loudness chosen (12-05). The app sets it; nil where nothing plays.
    @ObservationIgnored public var playSoundPreview: (() -> Void)?
    /// Whether a window of uDeck's own — a card's window, a mini window — is
    /// seen on the screen now: the shell's to say.
    @ObservationIgnored public var placeOnScreen: (UUID) -> Bool = { _ in false }
    /// When the Mac, or its screen, last woke up.
    @ObservationIgnored public var wokenAt: Date?
    /// Seconds since the person last pressed a key or moved the pointer.
    @ObservationIgnored public var personIdle: () -> TimeInterval = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0) ?? .null)
    }
    /// A resident plugin's notification is not wanted any more: (plugin, its id).
    public var onPluginUnnotify: ((PluginIdentifier, String) -> Void)?
    /// A resident plugin asked for a folder: (plugin, request id, prompt).
    public var onPluginPicksFolder: ((PluginIdentifier, String, String?) -> Void)?
    private var pollTasks: [String: Task<Void, Never>] = [:]
    /// What each running loop was started with (`PollLoops`).
    private var pollLoops: [String: PollLoop] = [:]

    /// The refresh started by the most recent reveal.
    ///
    /// One task, not one per plugin, and the previous one is cancelled. Opening
    /// and closing the panel repeatedly used to stack an unbounded number of
    /// waves, each launching a process per placed plugin.
    private var refreshTask: Task<Void, Never>?

    /// Watches the plugins folder so the list is what is on disk rather than
    /// what was on disk at launch.
    private var folderWatcher: PluginFolderWatcher?

    private var settingsStore: JSONFileStore<AppSettings> { .init(url: paths.settingsFile) }
    private var layoutStore: JSONFileStore<DeckLayout> { .init(url: paths.layoutFile) }
    private var grantsStore: JSONFileStore<PermissionGrants> { .init(url: paths.grantsFile) }
    private var pluginSettingsStore: JSONFileStore<PluginSettings> { .init(url: paths.pluginSettingsFile) }

    public init(
        paths: UDeckPaths = .fromEnvironment(),
        executor: PollExecutor = PollExecutor(),
        udeckVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0",
        endpoints: GitHubEndpoints = .from(infoDictionary: Bundle.main.infoDictionary),
        trash: any PluginTrash = SystemTrash(),
        testBuild: [Phrase] = TestBuild.notices(infoDictionary: Bundle.main.infoDictionary),
        hostMap: [String: URL] = HostMap.from(infoDictionary: Bundle.main.infoDictionary),
        signInApps: SignInApps = .from(infoDictionary: Bundle.main.infoDictionary)
    ) {
        self.paths = paths
        self.executor = executor
        self.udeckVersion = udeckVersion
        self.udeck = SemanticVersion(udeckVersion)
        self.endpoints = endpoints
        self.trash = trash
        self.testBuild = testBuild
        self.hostMap = hostMap
        self.signInApps = signInApps

        // Before the plugins folder is first read: an install, update or
        // removal a crash interrupted is finished or undone, so nothing below
        // reads a folder half-way through one.
        let recovered = PluginInstaller(
            paths: paths, discovery: PluginDiscovery(searchPath: []), trash: trash,
            fetch: { _, _, _ in throw ProviderError.unreachable("nothing is fetched while recovering") }
        ).recover()

        // Every store is loaded the same way: a missing file is a first run, a
        // broken file is reported and the defaults are used *without* the broken
        // file being overwritten, so the operator still has it to look at.
        var problems: [String] = []
        func load<T: Codable & Sendable>(_ store: JSONFileStore<T>, default fallback: @autoclosure @Sendable () -> T) -> T {
            do {
                return try store.load() ?? fallback()
            } catch {
                problems.append("\(error)")
                return fallback()
            }
        }

        settings = load(JSONFileStore<AppSettings>(url: paths.settingsFile), default: AppSettings())
            .validated()
            .resolved(systemIsDark: DeckModel.systemIsDark(), hour: DeckModel.currentHour())
        layout = load(JSONFileStore<DeckLayout>(url: paths.layoutFile), default: DeckLayout.firstRun()).normalized()
        grants = load(JSONFileStore<PermissionGrants>(url: paths.grantsFile), default: PermissionGrants())
        pluginSettings = load(JSONFileStore<PluginSettings>(url: paths.pluginSettingsFile), default: PluginSettings())
        do {
            installed = try JSONFileStore<InstalledPlugins>(url: paths.installedFile).load() ?? InstalledPlugins()
        } catch {
            installed = InstalledPlugins()
            installedProblem = "\(error)"
            problems.append("\(error)")
        }
        let store = CatalogueStore(paths: paths)
        let catalogueState = store.state()
        self.catalogueState = catalogueState
        followed = store.followed()
        limits = RateLimitRecorder(catalogueState.rateLimit)
        self.problems = problems
        // The sources of one's own, before the plugins folder is first read:
        // which source each copy is of decides how it is held.
        loadSources()

        if udeck == nil {
            DeckLog.plugins.error(
                "this uDeck's own version \(udeckVersion, privacy: .public) is not MAJOR.MINOR.PATCH; minUDeck is not compared"
            )
        }
        for operation in recovered {
            DeckLog.plugins.info("recovered at launch: \(String(describing: operation), privacy: .public)")
            if case .removalFinished(let id) = operation, let identifier = PluginIdentifier(rawValue: id) {
                forgetEverythingElse(about: identifier)
            }
        }
        for directory in paths.directoriesToCreate {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        folderWatcher = PluginFolderWatcher { [weak self] changes in
            self?.discoverPlugins(after: changes)
        }
        folderWatcher?.start(watching: paths.plugins)

        // The catalogue as the cache holds it, read away from the main thread
        // (`Catalogue.read`): Settings shows it a moment after launch rather
        // than the panel waiting on every manifest in it first. Then the
        // installed plugins are checked against its head: the read of the
        // plugins folder at launch, before it, writes no verification.
        Task { [weak self] in
            await self?.reloadCatalogue()
            await self?.reloadSourceCatalogues()
            self?.reverify()
        }
    }

    // MARK: - Plugins

    /// Re-reads the plugins folder.
    ///
    /// Called by the watcher whenever something in that folder changes, and by
    /// the button in the settings screen — which stays, because a watcher is a
    /// thing that can fail quietly and a button is a thing the operator can
    /// press when they suspect it has.
    public func discoverPlugins() {
        discoverPlugins(after: nil)
    }

    /// Re-reads the plugins folder after `changes` the watcher saw — nil for a
    /// read nobody watched for. A change only in a folder a link leads to — a
    /// working copy, written into all the time — hashes no installed plugin
    /// (`WatchedFolders.rehashes(after:)`), and starts no loop again whose
    /// plugin is as it was (`PollLoops`).
    func discoverPlugins(after changes: Set<FolderChange>?) {
        // Set only when it changed: a working copy is written into all the
        // time, and a read that finds the same plugins redraws nothing — and
        // the hashing below then lands as one change, not a second one.
        let scanned = discovery.scan(paths)
        if scanned != plugins { plugins = scanned }
        DeckLog.plugins.debug(
            "read the plugins folder: \(self.plugins.count, privacy: .public) found"
        )
        // Where linked plugins lead now: a link pointed elsewhere since the
        // last read is watched where it points.
        folderWatcher?.watch(WatchedFolders.linked(plugins))

        // Windows are never removed because a plugin is missing: a window
        // whose plugin is not here stays and says so (`PluginPresence`).
        let found = Set(plugins.compactMap { $0.manifest?.id })
        let gone = WindowRule.windowsToRemove(after: .pluginsFolderRead(found: found), from: layout)
        if !gone.isEmpty {
            layout.removeWindows(gone)
            saveLayout()
        }
        if WatchedFolders.rehashes(after: changes) {
            // Whatever is in the folders now may not be what was hashed:
            // code held to its tree does not run until it is hashed again.
            if !treesOnDisk.inQuestion { treesOnDisk.mayHaveChanged() }
            reverify()
        }
        carryTrustedDecisionsOver()
        restartPolling()
        onPluginsChanged?()
    }

    /// How plugin folders are read: the configured search path, and this
    /// uDeck's version for `minUDeck`.
    var discovery: PluginDiscovery {
        PluginDiscovery(searchPath: settings.pluginExecutableSearchPath, udeck: udeck)
    }

    public func plugin(withID id: PluginIdentifier) -> DiscoveredPlugin? {
        plugins.first { $0.manifest?.id == id }
    }

    public func snapshot(for id: PluginIdentifier) -> PluginSnapshot {
        snapshots[id.rawValue] ?? PluginSnapshot(pluginID: id)
    }

    public func presentation(for id: PluginIdentifier, now: Date = Date()) -> CardPresentation {
        snapshot(for: id).presentation(
            now: now,
            defaultTTL: settings.defaultCardTTL,
            silentMultiplier: settings.silentTTLMultiplier,
            live: liveResidents.contains(id)
        )
    }

    /// What `window` shows: the card its plugin printed for it, or the
    /// plugin's card.
    public func presentation(for window: GridWindow, now: Date = Date()) -> CardPresentation {
        guard let own = placeCards[window.id] else { return presentation(for: window.pluginID, now: now) }
        return own.presentation(now: now, defaultTTL: settings.defaultCardTTL,
                                silentMultiplier: settings.silentTTLMultiplier,
                                live: liveResidents.contains(window.pluginID))
    }

    /// What `window` is called: the name the person gave it, what its plugin
    /// says it shows, its card's title, its plugin's name.
    public func title(of window: GridWindow) -> String {
        window.title ?? window.showing ?? presentation(for: window).card?.title
            ?? displayManifest(withID: window.pluginID)?.name ?? window.pluginID.rawValue
    }

    /// What the cell of a card shown elsewhere calls it: the whole card went,
    /// so the plugin by name — «Agents — в окне», not the chat it shows
    /// (Q297 «1») — or the name the person gave the window.
    public func awayTitle(of window: GridWindow) -> String {
        window.title ?? displayManifest(withID: window.pluginID)?.name ?? title(of: window)
    }

    /// A run that failed while `id`'s card is still fresh — what the card says
    /// at once, by the dot beside its name and one line (Q128) — or nil.
    public func failureOnAFreshCard(for id: PluginIdentifier, now: Date = Date()) -> FailureOnAFreshCard? {
        snapshot(for: id).failureOnAFreshCard(
            now: now,
            defaultTTL: settings.defaultCardTTL,
            silentMultiplier: settings.silentTTLMultiplier,
            live: liveResidents.contains(id)
        )
    }

    /// What the card and Settings say of `id`: by the tree last hashed, so
    /// that a hashing that finds the same tree changes nothing on screen. A
    /// run, and a decision, go by `requiredTree(for:)`.
    public func launchDecision(for id: PluginIdentifier) -> LaunchDecision {
        guard let manifest = plugin(withID: id)?.manifest else { return .disabled }
        return PermissionGate.launchDecision(
            for: manifest, grant: grants[id], enabled: pluginSettings.isEnabled(id), requiredTree: treeLastHashed(for: id),
            requiredSource: requiredSource(for: id)
        )
    }

    /// What `id`'s permission decision is held to: its tree for code nobody
    /// verified — a branch, a pull request — and its version otherwise
    /// (`ConsentBasis`); its tree for every folder but a link while
    /// `installed.json` cannot be read.
    public func consentBasis(of id: PluginIdentifier) -> ConsentBasis {
        ConsentBasis.of(installed.plugins[id.rawValue], linked: plugin(withID: id)?.isLinked ?? false,
                        recordsReadable: installedProblem == nil, trusted: trustedSources)
    }

    /// The tree the gate requires of `id` for a run that starts now, or a
    /// decision made now (`PermissionGate`): nil for a decision held to the
    /// version; the tree its folder hashed to; or, until it is hashed — and
    /// while it may have changed since — one no decision holds for.
    func requiredTree(for id: PluginIdentifier) -> String? {
        let basis = consentBasis(of: id)
        guard basis == .tree else { return nil }
        return treesOnDisk.now(id.rawValue, basis: basis)
    }

    /// The source the gate requires `id`'s decision to have been made for
    /// (`ConsentBasis.requiredSource`): its record's, for a copy held to its
    /// version that uDeck installed; none for a link, a folder of one's own or
    /// a copy held to its tree (S4-09).
    public func requiredSource(for id: PluginIdentifier) -> String? {
        consentBasis(of: id).requiredSource(installed.plugins[id.rawValue], linked: plugin(withID: id)?.isLinked ?? false)
    }

    /// The same by the tree last hashed: what `id`'s poll loop is planned on
    /// and its card shows (`HashedTrees`).
    func treeLastHashed(for id: PluginIdentifier) -> String? {
        let basis = consentBasis(of: id)
        guard basis == .tree else { return nil }
        return treesOnDisk.lastHashed(id.rawValue, basis: basis)
    }

    /// The tree a card asking about `id` shows, and **Allow** grants for —
    /// for a decision held to the tree, once its folder is hashed; nil
    /// otherwise.
    public func consentTree(for id: PluginIdentifier) -> String? {
        guard let tree = treeLastHashed(for: id), tree != PermissionGate.treeNotHashedYet else { return nil }
        return tree
    }

    /// Whether `id` waits for its folder to be hashed before it can be asked
    /// about at all: nothing is asked about content nobody has hashed.
    public func waitsForItsTree(_ id: PluginIdentifier) -> Bool {
        treeLastHashed(for: id) == PermissionGate.treeNotHashedYet
    }

    /// Whether `id` waits on a folder that would not hash — a file in it
    /// cannot be read — so nothing can be decided for it.
    public func folderWouldNotHash(_ id: PluginIdentifier) -> Bool {
        consentBasis(of: id) == .tree && treesOnDisk.wouldNotHash(id.rawValue)
    }

    // MARK: - Polling

    /// How many producers a single refresh may have in flight at once.
    private static let refreshWidth = 4

    /// Plugins with a window somewhere in the layout. Nothing else is run:
    /// a plugin the operator installed but has not placed anywhere is not
    /// something they asked to have executed every few seconds.
    private var placedPluginIDs: Set<PluginIdentifier> {
        Set(layout.tabs.flatMap { $0.windows.map(\.pluginID) })
    }

    private func visibilityChanged() {
        // Shown: every plugin runs now, and every loop afresh after it. Hidden:
        // nothing runs, and a loop polling while the panel is away keeps its
        // rhythm (`PollLoops.visibilityChanged`).
        let change = PollLoops.visibilityChanged(nowVisible: panelIsVisible)
        if change.refresh {
            refreshAll(reason: .manual)
        }
        restartPolling(again: change.again)
    }

    /// Starts and ends poll loops as the plugins, the layout, the decisions and
    /// the panel now say — starting again only the loops whose plugin or
    /// decision changed (`PollLoops`): every other plugin's next run is when it
    /// was due. `again` starts every loop afresh. Answers the plugins whose
    /// loop was not running before and is now.
    @discardableResult
    public func restartPolling(again: Bool = false) -> Set<String> {
        // A card shown in a window of its own is on the screen whether or not
        // the panel is: it is kept up to date as the open panel's are.
        let polling = panelIsVisible || settings.pollWhileCollapsed
            || layout.windowsAway.contains { $0.place.isOwnWindow }
        if !polling { refreshTask?.cancel() }
        let pluginRuns = self.pluginRuns
        let wanted = PollLoops.wanted(plugins, placed: placedPluginIDs, grants: grants, settings: pluginSettings,
                                      polling: polling, isQuiet: { pluginRuns.isQuiet($0) },
                                      requiredTree: { treeLastHashed(for: $0) },
                                      requiredSource: { requiredSource(for: $0) })
        let plan = PollLoops.plan(running: pollLoops, wanted: wanted, again: again)
        let begun = plan.start.subtracting(pollLoops.keys)
        for id in plan.stop {
            pollTasks[id]?.cancel()
            pollTasks[id] = nil
            pollLoops[id] = nil
        }
        for id in plan.start.sorted() {
            guard let loop = wanted[id], let manifest = loop.plugin.manifest, let interval = manifest.interval else { continue }
            let plugin = loop.plugin
            pollLoops[id] = loop
            pollTasks[id] = Task { [weak self] in
                while !Task.isCancelled {
                    // Re-read the failure count each time round rather than
                    // capturing it: the wait after this sleep depends on how the
                    // poll it follows went.
                    let wait = self?.pollDelay(for: manifest) ?? interval
                    try? await Task.sleep(nanoseconds: Seconds.nanoseconds(wait))
                    guard !Task.isCancelled else { return }
                    await self?.poll(plugin, reason: .interval)
                }
            }
        }
        restartResidents()
        return begun
    }

    /// Starts and stops resident plugins as the plugins, the layout and the
    /// decisions now say: one placed, enabled and allowed runs, whether or not
    /// the panel is out — it is a conversation, not a reading.
    public func restartResidents() {
        residents.onMessage = { [weak self] id, message in self?.residentSaid(id, message) }
        residents.onLive = { [weak self] live in
            guard let self, live != liveResidents else { return }
            let started = live.subtracting(liveResidents)
            liveResidents = live
            // Started — again, after an update or a crash — while Settings
            // shows a preview of it: asked for it, the plugin knowing nothing of
            // the request before.
            if let shown = previewShown, started.contains(shown.plugin) {
                residents.send(.preview(group: shown.group), to: shown.plugin)
            }
        }
        residents.language = { [weak self] in self?.strings.language.rawValue ?? "en" }
        let placed = placedPluginIDs
        var wanted: [ResidentRuns.Wanted] = []
        var views: [PluginIdentifier: [ResidentRuns.View]] = [:]
        for plugin in plugins {
            guard let manifest = plugin.manifest, manifest.kind == .resident, plugin.isUsable,
                  let executable = plugin.executable, placed.contains(manifest.id)
            else { continue }
            let decision = PermissionGate.launchDecision(for: manifest, grant: grants[manifest.id],
                                                         enabled: pluginSettings.isEnabled(manifest.id),
                                                         requiredTree: treeLastHashed(for: manifest.id),
                                                         requiredSource: requiredSource(for: manifest.id))
            guard decision.isAllowed else { continue }
            let environment = executor.environment(
                for: manifest, plugin: plugin, settings: pluginSettings,
                cacheDirectory: paths.makeCache(forPlugin: manifest.id),
                searchPath: settings.pluginExecutableSearchPath, appearance: appearance, reason: .launch,
                language: strings.language.rawValue)
            wanted.append(ResidentRuns.Wanted(
                id: manifest.id, executable: executable, arguments: Array(manifest.run.dropFirst()),
                environment: environment, directory: plugin.directory,
                basis: (treeLastHashed(for: manifest.id) ?? "") + "|" + String(describing: grants[manifest.id])))
            // Every place its card is shown in, each told the size it has
            // there: a cell's, or the place's own away from the board.
            views[manifest.id] = layout.views(of: manifest.id).map { window in
                let size = window.place.isAway ? placeSizes[window.id] : nil
                let columns = min(size?.columns ?? window.width, sideLeft[window.id] ?? .max)
                return ResidentRuns.View(id: window.id.uuidString, columns: max(1, columns),
                                         rows: size?.rows ?? rowsShown(of: window), place: window.place.rawValue,
                                         keep: window.keep)
            }
        }
        residents.reconcile(wanted, views: views)
    }

    /// Tells a resident plugin what the person did on its card — in the
    /// window, or the place apart, `window`; with none, on the board.
    public func residentEvent(_ id: PluginIdentifier, _ event: ResidentEvent, in window: UUID? = nil) {
        residents.send(event, to: id, view: window?.uuidString)
    }

    /// Whether `id`'s running process named a place, and so can show each of
    /// its things in a place of its own.

    /// Tells the plugin its place `view` was closed: with `to`, what it showed
    /// goes back to that window on the board.
    /// What a place of `id` keeps now, for its next `hello` (`ResidentRuns.kept`).
    func residentKept(_ keep: String?, view: UUID, of id: PluginIdentifier) {
        residents.kept(keep, view: view.uuidString, of: id)
    }

    func residentPlaceClosed(_ view: UUID, of id: PluginIdentifier, keep: String?, to: UUID?) {
        residents.closed(view.uuidString, of: id, keep: keep, to: to?.uuidString)
    }

    private func residentSaid(_ id: PluginIdentifier, _ message: ResidentMessage) {
        switch message {
        case .card(let card, let place):
            recordCard(card, place, of: id)
        case .notify(let notice):
            onPluginNotice?(id, notice)
        case .unnotify(let notice):
            onPluginUnnotify?(id, notice)
        case .pickFolder(let request, let prompt):
            onPluginPicksFolder?(id, request, prompt)
        case .show(let view):
            guard let uuid = UUID(uuidString: view), let found = layout.window(withID: uuid),
                  found.window.pluginID == id else { return }
            bringForward(found.window, tabID: found.tabID)
        case .list(let list):
            var lists = settingLists[id.rawValue] ?? []
            if let index = lists.firstIndex(where: { $0.key == list.key }) { lists[index] = list } else { lists.append(list) }
            settingLists[id.rawValue] = lists
            // What the person wrote in it before, told the plugin now.
            tellSettings(to: id)
        case .preview(let group, let card):
            // Only for a group the plugin declared with a preview.
            guard plugin(withID: id)?.manifest?.settingGroups.contains(where: { $0.id == group && $0.hasPreview }) == true
            else { return }
            settingPreviews[id.rawValue + "/" + group] = card
        case .unknown(let line):
            DeckLog.plugins.notice("resident \(id.rawValue, privacy: .public) said something uDeck does not know: \(line, privacy: .public)")
        }
    }

    /// Cancels one plugin's poll loop. Part of quieting it: see `quiet`.
    func stopPolling(_ id: PluginIdentifier) {
        pollTasks[id.rawValue]?.cancel()
        pollTasks[id.rawValue] = nil
        pollLoops[id.rawValue] = nil
    }

    /// How long to wait before polling this plugin again.
    ///
    /// A plugin that has just failed is asked again later than one that
    /// answered, which is what stops a broken producer from costing what a
    /// working one costs for as long as the panel is open.
    private func pollDelay(for manifest: PluginManifest) -> TimeInterval {
        manifest.delay(
            afterConsecutiveFailures: snapshots[manifest.id.rawValue]?.consecutiveFailures ?? 0
        )
    }

    /// Runs everything once, now, replacing any refresh still in flight.
    public func refreshAll(reason: RefreshReason) {
        refreshTask?.cancel()
        let due = plugins.filter { plugin in
            guard plugin.manifest?.kind == .poll, let id = plugin.manifest?.id,
                  !pluginRuns.isQuiet(id.rawValue) else { return false }
            return placedPluginIDs.contains(id)
        }
        refreshTask = Task { [weak self] in
            // Concurrent, but not unboundedly: one plugin sitting on its
            // deadline used to delay every plugin behind it in the list, so
            // opening the panel with one hung producer meant the others were
            // refreshed seconds late. A width, rather than all of them at once,
            // because each is a process and a machine with twenty plugins
            // should not start twenty at the same moment.
            await withTaskGroup(of: Void.self) { group in
                var running = 0
                for plugin in due {
                    guard !Task.isCancelled else { break }
                    if running == Self.refreshWidth {
                        await group.next()
                        running -= 1
                    }
                    group.addTask { await self?.poll(plugin, reason: reason) }
                    running += 1
                }
            }
        }
    }

    public func refresh(_ id: PluginIdentifier) {
        guard let plugin = plugin(withID: id) else { return }
        Task { await poll(plugin, reason: .manual) }
    }

    private func poll(_ plugin: DiscoveredPlugin, reason requested: RefreshReason) async {
        guard let id = plugin.manifest?.id else { return }
        // A resident plugin is never run as a producer: it runs once, in
        // `ResidentRuns`, and prints its card when it changes. Refresh, a
        // reveal or a change in the plugins folder polling it anyway would
        // record a failure over its live card.
        guard plugin.manifest?.kind != .resident else { return }
        // Held to its tree and not hashed, or changed since: not run, and no
        // failure — its card says why it waits (`HashedTrees.skipsRun`).
        guard !treesOnDisk.skipsRun(id.rawValue, basis: consentBasis(of: id)),
              pluginRuns.begin(id.rawValue) else { return }
        defer { pluginRuns.end(id.rawValue) }
        // `launch` until the plugin has drawn a card since uDeck started,
        // whatever asked for the run (`RefreshReason.of`).
        let reason = snapshot(for: id).reason(for: requested)
        let attempt = await executor.attempt(
            plugin: plugin,
            grant: grants[id],
            enabled: pluginSettings.isEnabled(id),
            settings: pluginSettings,
            paths: paths,
            searchPath: settings.pluginExecutableSearchPath,
            appearance: appearance,
            reason: reason,
            language: strings.language.rawValue,
            requiredTree: requiredTree(for: id),
            requiredSource: requiredSource(for: id)
        )

        // Re-read rather than reuse the value from before the await: another
        // poll of the same plugin can have finished in between — a manual
        // refresh on reveal races the interval task — and writing back a
        // snapshot captured earlier would drop its card and undercount its
        // failures.
        var snapshot = snapshots[id.rawValue] ?? PluginSnapshot(pluginID: id)
        snapshot.record(attempt, at: Date())
        snapshots[id.rawValue] = snapshot
        if let run = attempt.run { log(run, of: plugin, id: id) }
    }

    /// A linked folder's run, into its run log while the run log is on:
    /// `<uDeck folder>/logs/<id>.log`, written off the main thread, never
    /// inside the folder the link leads to.
    private func log(_ run: PluginRun, of plugin: DiscoveredPlugin, id: PluginIdentifier) {
        guard RunLog.takes(plugin, settings: settings) else { return }
        runLogs.write(run, for: id, linkTarget: plugin.directory, to: RunLog(paths: paths)) { [weak self] error, _ in
            guard let error else {
                // **Show the logs** is offered from the first entry on.
                Task { @MainActor in
                    if self?.runLogsWritten == false { self?.runLogsWritten = true }
                }
                return
            }
            DeckLog.plugins.error("the run log of \(id.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - Layout editing

    public func selectTab(_ id: UUID) {
        tabShown = nil
        layout.selectedTabID = id
        saveLayout()
    }

    /// Shows the card of the window with `id`, shown as a whole tab, in the
    /// panel (`tabShown`).
    public func selectTabShown(_ id: UUID) {
        guard layout.window(withID: id)?.window.place == .tab else { return }
        tabShown = id
    }

    @discardableResult
    public func addTab(named name: String) -> UUID {
        let id = layout.addTab(named: name)
        saveLayout()
        return id
    }

    public func renameTab(_ id: UUID, to name: String) {
        layout.renameTab(id, to: name)
        saveLayout()
    }

    public func removeTab(_ id: UUID) {
        layout.removeTab(id)
        saveLayout()
        restartPolling()
    }

    public func moveTab(from source: Int, to destination: Int) {
        layout.moveTab(from: source, to: destination)
        saveLayout()
    }

    /// `pluginID`'s window on the tab — in the first gap, or at `cell`, the
    /// free cell right-clicked (0.8.7).
    public func addWindow(pluginID: PluginIdentifier, to tabID: UUID, at cell: GridCell? = nil) {
        let hints = plugin(withID: pluginID)?.manifest?.window ?? WindowHints()
        layout.addWindow(pluginID: pluginID, to: tabID, hints: hints, at: cell)
        saveLayout()
        restartPolling()
        refresh(pluginID)
    }

    public func removeWindow(_ windowID: UUID, from tabID: UUID) {
        // A place apart has no cell to leave: taking it away closes it.
        if layout.isApart(windowID) {
            closeApart(windowID, back: false)
            return
        }
        let gone = WindowRule.windowsToRemove(after: .removedByOperator(window: windowID), from: layout)
        guard !gone.isEmpty else { return }
        layout.removeWindows(gone)
        saveLayout()
        restartPolling()
    }

    public func place(windowID: UUID, in tabID: UUID, column: Int, row: Int, width: Int? = nil, height: Int? = nil,
                      isShort: Bool? = nil) {
        layout.place(windowID: windowID, in: tabID, column: column, row: row, width: width, height: height, isShort: isShort)
        saveLayout()
    }

    // MARK: - Settings and permissions

    public func update(settings newValue: AppSettings) {
        let settings = newValue.validated()
            .resolved(systemIsDark: DeckModel.systemIsDark(), hour: DeckModel.currentHour())
        self.settings = settings
        save(settingsStore, settings, named: "settings")
        restartPolling()
        onSettingsChanged?(settings)
    }

    /// Re-reads the world and puts the panel in whichever look it now calls for.
    ///
    /// Called when macOS changes appearance and once a minute for the clock. It
    /// does nothing at all when the answer has not moved, which is almost every
    /// time — a look that is rebuilt every minute is a panel that flickers for
    /// no reason, and a settings file that is rewritten every minute is a disk
    /// that never sleeps.
    public func refreshTheme() {
        let resolved = settings.resolved(
            systemIsDark: DeckModel.systemIsDark(), hour: DeckModel.currentHour()
        )
        guard resolved.glass != settings.glass || resolved.ink != settings.ink else { return }
        settings = resolved
        onSettingsChanged?(resolved)
    }

    /// What macOS is set to.
    ///
    /// Asked of the effective appearance rather than the `AppleInterfaceStyle`
    /// default, which is absent in light mode and therefore indistinguishable
    /// from a system that has never been asked.
    public static func systemIsDark() -> Bool {
        NSApp?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    public static func currentHour() -> Int {
        Calendar.current.component(.hour, from: Date())
    }

    /// Everything uDeck says, in the language in force.
    ///
    /// Derived rather than stored, so that changing the setting changes the
    /// application in the same instant the switch is thrown — the settings
    /// window is written in the language it is setting, and a stored copy would
    /// mean the screen you changed it on was the last one to notice.
    /// A plugin's manifest as the operator should read it — its own strings
    /// replaced by the translation for the language in force, where the plugin
    /// ships one.
    ///
    /// Display only. Everything uDeck acts on — what it runs, what it may do —
    /// keeps reading `plugin.manifest`, and could not do otherwise: a
    /// translation is strings and has nowhere to put a command.
    public func displayManifest(for plugin: DiscoveredPlugin) -> PluginManifest? {
        plugin.manifest(in: strings.language.rawValue)
    }

    public func displayManifest(withID id: PluginIdentifier) -> PluginManifest? {
        plugin(withID: id).flatMap(displayManifest(for:))
    }

    public var strings: Strings {
        Strings(settings.resolvedLanguage(systemPreferred: Language.preferred()))
    }

    public func setEnabled(_ enabled: Bool, for id: PluginIdentifier) {
        pluginSettings.setEnabled(enabled, for: id)
        savePluginSettings()
        restartPolling()
    }

    public func setSetting(_ value: SettingValue, key: String, for id: PluginIdentifier) {
        pluginSettings.set(value, for: key, plugin: id)
        savePluginSettings()
        refresh(id)
        // A resident plugin is running and read its settings when it started:
        // it is told them now, and a preview shown of them asked for again.
        tellSettings(to: id)
    }

    /// Every setting of a running resident plugin, as it is now (`settings`),
    /// and the preview Settings shows of it asked for again.
    func tellSettings(to id: PluginIdentifier) {
        guard liveResidents.contains(id), let manifest = plugin(withID: id)?.manifest, manifest.kind == .resident else { return }
        var values: [String: SettingValue] = [:]
        for declaration in manifest.settings { values[declaration.key] = pluginSettings.value(of: declaration, for: id) }
        // And what is written in the lines of the settings it fills itself.
        for list in settingLists[id.rawValue] ?? [] {
            for item in list.items {
                if case .string(let text)? = pluginSettings.values[id.rawValue]?[list.settingKey(item)] {
                    values[list.settingKey(item)] = .string(list.fitted(text))
                }
            }
        }
        residents.send(.settings(values), to: id)
        if let shown = previewShown, shown.plugin == id { residents.send(.preview(group: shown.group), to: id) }
    }

    /// Settings shows the group `group` of `id` — one with a preview — or,
    /// with nil, no longer does. The plugin is asked for its card.
    public func showSettingsPreview(_ id: PluginIdentifier, group: String?) {
        guard let group else {
            previewShown = nil
            return
        }
        previewShown = (id, group)
        guard liveResidents.contains(id) else { return }
        residents.send(.preview(group: group), to: id)
    }

    /// The card `id` drew for its settings group `group`, if it has.
    public func settingPreview(_ id: PluginIdentifier, group: String) -> Card? {
        settingPreviews[id.rawValue + "/" + group]
    }

    /// Records the operator's answer to a plugin's request, in full.
    ///
    /// Partial answers are not offered: a plugin either runs with everything it
    /// declared or does not run. Anything else would be a promise the host
    /// cannot keep — see `CapabilityEnforcement`.
    ///
    /// `shown` is what the card or Settings listed when the button was
    /// pressed. **Allow** grants what the manifest asks for now, and only
    /// when that is nothing the operator was not shown (`ShownPlace.allows`):
    /// otherwise nothing is recorded, and the card asks about what is asked
    /// for now.
    ///
    /// For code nobody verified the decision is held to its tree as well
    /// (`ConsentBasis`): `shownTree` is the tree the card showed
    /// (`consentTree`), **Allow** grants only for that tree and only while it
    /// is the one on disk, and the decision records it beside the version.
    /// **Decline** of such a plugin that asks for nothing switches it off —
    /// a decision with nothing in it would let it run.
    public func decidePermissions(for id: PluginIdentifier, allow: Bool, shown: [Capability], shownTree: String? = nil,
                                  shownSource: String? = nil, trustUpdates: Bool = false) {
        guard let manifest = plugin(withID: id)?.manifest else { return }
        // The record's source, for the copy the decision is about; none for a
        // folder uDeck has no record of, or a link (S4-09).
        let source = (plugin(withID: id)?.isLinked ?? false) ? nil : installed.plugins[id.rawValue]?.source
        switch ShownPlace.decide(allow: allow, shown: shown, shownTree: shownTree, manifest: manifest, grant: grants[id],
                                 requiredTree: requiredTree(for: id), requiredSource: requiredSource(for: id),
                                 source: source, shownSource: shownSource) {
        case .nothing:
            DeckLog.plugins.info("\(id.rawValue, privacy: .public) asks for more than was shown, is not what was shown, or is not hashed yet; asked again, nothing decided")
            return
        case .switchOff:
            DeckLog.plugins.info("\(id.rawValue, privacy: .public) asks for nothing, its code is unverified, and it was declined: switched off")
            setEnabled(false, for: id)
            return
        case .record(var grant):
            // Trust in its updates goes with an Allow only, and only to a
            // copy whose place uDeck can name (`origin(of:)`).
            if allow, trustUpdates, let origin = origin(of: id) {
                grant.trustsUpdates = true
                grant.decidedForOrigin = origin
            }
            grants[id] = grant
        }
        save(grantsStore, grants, named: "permission decisions")
        restartPolling()
        if allow { refresh(id) }
    }

    /// Where `id`'s copy came from, as a decision's trust is held to it
    /// (`PluginGrant.decidedForOrigin`): how its decision is held, and its
    /// record's source and line of history — or a folder of one's own, or a
    /// link. Nil while `installed.json` cannot be read: nothing says where
    /// any copy came from then, and no trust is given or carried over.
    func origin(of id: PluginIdentifier) -> String? {
        guard installedProblem == nil else { return nil }
        let basis = consentBasis(of: id) == .tree ? "tree" : "version"
        if plugin(withID: id)?.isLinked ?? false { return "\(basis) link" }
        guard let record = installed.plugins[id.rawValue] else { return "\(basis) folder" }
        return "\(basis) \(record.source) \(record.ref.kind) \(record.ref.name ?? "")"
    }

    /// Whether the operator trusts `id`'s updates now — for the switch in
    /// Settings that takes the trust back.
    public func trustsUpdates(of id: PluginIdentifier) -> Bool {
        grants[id]?.trusts(origin: origin(of: id)) ?? false
    }

    /// Takes the trust in `id`'s updates back, or gives it to the decision
    /// that holds now: from then on its next update is asked about, or is
    /// not while it asks for the same.
    public func setTrustsUpdates(_ trust: Bool, for id: PluginIdentifier) {
        guard var grant = grants[id] else { return }
        if trust {
            guard let manifest = plugin(withID: id)?.manifest, let origin = origin(of: id),
                  grant.holds(forVersion: manifest.version, tree: requiredTree(for: id), source: requiredSource(for: id)),
                  grant.denied.isEmpty else { return }
            grant.trustsUpdates = true
            grant.decidedForOrigin = origin
        } else {
            grant.trustsUpdates = nil
            grant.decidedForOrigin = nil
        }
        guard grant != grants[id] else { return }
        grants[id] = grant
        save(grantsStore, grants, named: "permission decisions")
    }

    /// Carries each decision the operator trusted over to its plugin's
    /// update (`PluginGrant.carriedOver`): a new version, or new content,
    /// that asks for nothing more runs without asking. Answers whether any
    /// was.
    @discardableResult
    func carryTrustedDecisionsOver() -> Bool {
        var carried = false
        for plugin in plugins {
            guard let manifest = plugin.manifest, let grant = grants[manifest.id],
                  let update = grant.carriedOver(to: manifest, tree: requiredTree(for: manifest.id),
                                                 source: requiredSource(for: manifest.id), origin: origin(of: manifest.id))
            else { continue }
            grants[manifest.id] = update
            carried = true
            DeckLog.plugins.info("\(manifest.id.rawValue, privacy: .public) updated to \(manifest.version, privacy: .public) asking for nothing more; its updates are trusted, so it was not asked about again")
        }
        if carried { save(grantsStore, grants, named: "permission decisions") }
        return carried
    }

    /// Runs a card's action, if the plugin was granted the right to.
    ///
    /// The host runs it, not the plugin — which is what makes the grant real:
    /// the refusal happens in code the plugin does not control.
    public func run(_ action: CardAction, from id: PluginIdentifier) -> String? {
        guard let manifest = plugin(withID: id)?.manifest,
              PermissionGate.mayRun(action, requestedBy: manifest, grant: grants[id], requiredTree: requiredTree(for: id),
                                    requiredSource: requiredSource(for: id)) else {
            return "\(action.run.first ?? "that command") is not one of the commands \(id) was allowed to run"
        }
        guard let executable = resolve(command: action.run[0], for: id) else {
            return "\(action.run[0]) was not found"
        }
        // Nothing of a plugin runs across the swap of its folder or its
        // removal: an action pressed meanwhile is refused, and one that starts
        // is counted, so quieting the plugin waits for it as it waits for a poll.
        guard pluginRuns.begin(id.rawValue) else {
            return "\(id) is being updated or removed; try again in a moment"
        }

        let plugin = id.rawValue
        do {
            // In a process group of its own, so that quieting the plugin can
            // end it and whatever it started (`ActionProcesses`). It counts as
            // running until the whole group has ended.
            //
            // The environment is built, not inherited — the same rule as a
            // producer's, and for the same reason. This is the one path the
            // documentation calls host-mediated, so it is the last place that
            // should quietly hand a plugin whatever was in the shell that
            // started uDeck.
            try actionProcesses.start(
                plugin: plugin, executable: executable, arguments: Array(action.run.dropFirst()),
                workingDirectory: self.plugin(withID: id)?.directory ?? executable.deletingLastPathComponent(),
                environment: actionEnvironment(for: id),
                ended: { [weak self] in Task { @MainActor in self?.pluginRuns.end(plugin) } }
            )
        } catch {
            pluginRuns.end(plugin)
            return "\(action.run[0]) could not be started: \(error)"
        }
        return nil
    }

    /// The environment a card's action runs in (`ActionProcesses.environment`).
    private func actionEnvironment(for id: PluginIdentifier) -> [String: String] {
        ActionProcesses.environment(for: id, directory: plugin(withID: id)?.directory,
                                    searchPath: settings.pluginExecutableSearchPath)
    }

    /// Resolves an action's command the same way a manifest's `run` is
    /// resolved: a path relative to the plugin's own folder, an absolute path,
    /// or a bare name on the configured search path — never on whatever `PATH`
    /// uDeck happened to inherit.
    private func resolve(command: String, for id: PluginIdentifier) -> URL? {
        guard let directory = plugin(withID: id)?.directory else { return nil }
        return try? discovery.resolveExecutable(command, in: directory).get()
    }

    // MARK: - The plugins folder

    /// The folder the operator drops plugins into, written the way they would
    /// say it rather than as an absolute path.
    public var pluginsDirectoryDisplayPath: String {
        let home = NSHomeDirectory()
        let path = paths.plugins.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    public func revealPluginsDirectory() {
        try? FileManager.default.createDirectory(at: paths.plugins, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([paths.plugins])
    }

    /// **Show in Finder** on a plugin's card: its folder, selected — for a
    /// linked one, the folder the link leads to, where its files are.
    public func revealPlugin(_ plugin: DiscoveredPlugin) {
        NSWorkspace.shared.activateFileViewerSelecting([plugin.directory])
    }

    /// A path as the operator writes it: the home folder as `~`.
    public func displayPath(_ path: String) -> String {
        SearchPathList.shown(path, home: NSHomeDirectory())
    }

    // MARK: - The run log

    /// **Keep a run log for linked folders** (`AppSettings.linkedFolderRunLog`).
    public func setLinkedFolderRunLog(_ on: Bool) {
        var changed = settings
        changed.linkedFolderRunLog = on
        update(settings: changed)
    }

    /// Asks the disk again whether there is a run log to show
    /// (`runLogsWritten`): when the pane appears, and after a removal.
    public func refreshRunLogsWritten() {
        let written = RunLog.anyWritten(in: paths)
        if written != runLogsWritten { runLogsWritten = written }
    }

    /// The logs folder, as the operator writes it.
    public var runLogsDisplayPath: String { displayPath(paths.logs.path) }

    /// **Show the logs**: the logs folder, in Finder.
    public func revealRunLogs() {
        NSWorkspace.shared.open(paths.logs)
    }

    // MARK: - Where to look for commands

    /// A new search path — every change the field makes — written like every
    /// other setting, and read by the next run.
    public func setSearchPath(_ folders: [String]) {
        var changed = settings
        changed.pluginExecutableSearchPath = folders
        update(settings: changed)
        // A plugin's command is found when the plugins folder is read: read
        // it again, so that a command found in another folder now is the one
        // its next run runs — a plugin whose command changed starts its loop
        // again with it (`PollLoops`), every other keeps its rhythm.
        discoverPlugins()
    }

    // MARK: - Persistence

    func saveLayout() {
        save(layoutStore, layout, named: "layout")
        // Every change of the layout may show a card in a window of its own,
        // or take one away with its window or its tab (`PlacesController`).
        onPlacesChanged?()
    }

    func savePluginSettings() {
        save(pluginSettingsStore, pluginSettings, named: "plugin settings")
    }

    func saveGrants() {
        save(grantsStore, grants, named: "permission decisions")
    }

    func save<T: Codable & Sendable>(_ store: JSONFileStore<T>, _ value: T, named name: String) {
        do {
            try store.save(value)
        } catch {
            record("could not save the \(name): \(error)")
        }
    }
}
