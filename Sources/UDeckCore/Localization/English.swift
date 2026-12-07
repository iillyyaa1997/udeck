import Foundation

/// uDeck in English, which is also the language it is written in.
struct English: Vocabulary {
    func callAsFunction(_ phrase: Phrase) -> String {
        switch phrase {

        // The status menu
        case .menuShowPanel: "Show uDeck"
        case .menuRefreshAll: "Refresh all plugins"
        case .menuSettings: "Settings…"
        case .menuQuiet: "Quiet — no sounds"
        case .menuOpenPluginsFolder: "Open the plugins folder"
        case .menuCopyDiagnostics: "Copy diagnostics"
        case .menuQuit: "Quit uDeck"

        // The main menu
        case .menuEdit: "Edit"
        case .menuUndo: "Undo"
        case .menuRedo: "Redo"
        case .menuCut: "Cut"
        case .menuCopy: "Copy"
        case .menuPaste: "Paste"
        case .menuSelectAll: "Select All"

        // The settings window
        case .settingsWindowTitle: "uDeck Settings"
        case .sectionGeneral: "General"
        case .sectionOpening: "Opening"
        case .sectionLook: "Look"
        case .sectionPlugins: "Plugins"
        case .sectionAbout: "About"
        case .sectionSounds: "Sounds"
        case .soundsNotices: "Notifications"
        case .soundsVolume: "Volume"
        case .soundsListen: "Play"
        case .soundsQuietNote: "The same as in uDeck's menu in the menu bar"
        case .soundsNote: "All of uDeck's sounds: each chat's own, “needs you”, “done”, “updated”, “limit”, “something broke”. The Mac's volume stays as it is."

        // Opening
        case .openingEdgeGroup: "Cursor at the top edge"
        case .openingGestureToggle: "Open by moving the cursor to the top edge"
        case .openingWhereItFires: "orange — where it opens"
        case .openingWhereItFiresDescribed:
            "Where it opens: a thin strip along the top edge of the screen, around the notch and a little wider than it."
        case .openingPauseFirst: "Wait at the edge"
        case .openingPauseHelp: "Shorter is quicker, longer opens it by accident less often"
        case .openingPushPast: "Or push past it"
        case .openingStayQuiet: "Don't reopen for"
        case .openingShortcutGroup: "Keyboard shortcut"
        case .openingShortcutToggle: "Open with a shortcut"
        case .openingShortcutHint: "Click the field, then press the new shortcut"
        case .openingShortcutRecordingHint: "Press the new shortcut, or Esc to cancel"
        case .openingShortcutPrompt: "Press keys…"
        case .openingShortcutField(let shortcut): "Shortcut \(shortcut), click to record another"
        case .openingNeedsModifier:
            "Add ⌃ or ⌘ — without one, this key is taken away from every application on this Mac."
        case .openingNotBindable:
            "uDeck cannot use this key — letters, digits, F1–F12, the arrows and keys such as Space, Return or Delete can be used."
        case .openingTypesText:
            "With only ⇧ or ⌥ this key types or moves through text in every application — add ⌃ or ⌘."
        case .openingMenuCommand:
            "⌘ with one key is a menu command in most applications, like ⌘W or ⌘Q — add ⌃, ⌥ or ⇧."
        case .openingShortcutTaken(let shortcut):
            "\(shortcut) is already taken by another application — record another shortcut."
        case .openingBehaviour: "Behaviour"
        case .openingRetract: "Retract when you switch to another application"
        case .openingHeldLeave: "When the pointer leaves the open panel"
        case .lookIslandGroup: "Island"
        case .lookNotchAttention: "Screen with a notch"
        case .lookNotchAttentionChoice(let choice):
            switch choice {
            case .earsWhileWaiting: "Ears while something waits"
            case .glowAlongTheEdge: "A glow along the notch"
            case .earsAlways: "Ears always"
            }
        case .lookIslandGlows: "Light up the island while something waits"
        case .lookIslandGlowsHelp: "On a screen without a notch the island glows in the same colour"
        case .lookIslandPreview: "Preview"
        case .lookIslandPreviewWaiting: "An agent waits"
        case .lookIslandPreviewIdle: "Nothing waits"
        case .lookIslandPreviewNotch: "With a notch"
        case .lookIslandPreviewNoNotch: "Without a notch"
        case .openingHeldLeaveChoice(let leave):
            switch leave {
            case .backAsItWas: "Put it away; it comes back as it was"
            case .backAsAPeek: "Put it away; it comes back as a peek"
            case .stays: "Keep it open"
            }
        case .openingEmptyClick: "Click on the panel's empty space"
        case .openingEmptyClickChoice(let click):
            switch click {
            case .closes: "Closes the panel"
            case .nothing: "Does nothing"
            }
        case .openingFullscreen: "Open over fullscreen applications"
        case .openingKeepPolling: "Keep running plugins while the panel is away"
        case .openingPermissions:
            "uDeck asks macOS for no permissions. It watches the pointer, which needs none, and registers one keyboard combination, which is not the same as watching the keyboard."

        // Look
        case .lookLightLook: "Light variant"
        case .lookDarkLook: "Dark variant"
        case .lookBuiltIn: "Built in"
        case .lookSaved: "Saved"
        case .lookLight: "Light"
        case .lookDark: "Dark"
        case .lookLightFromHour(let hour): "Light from \(hour):00"
        case .lookDarkFromHour(let hour): "Dark from \(hour):00"
        case .lookGlass: "Glass"
        case .glassRegular: "Regular"
        case .glassClear: "Clear"
        case .lookTintCoversMaterial(let percent):
            "At \(percent) % tint these two barely differ — the tint covers the material. Turn it down to tell them apart."
        case .lookAmount: "Amount"
        case .lookTint: "Tint"
        case .tintLighter: "Lighter"
        case .tintDarker: "Darker"
        case .lookStrength: "Strength"
        case .lookTintColour: "Tint colour"
        case .lookStates: "States"
        case .lookStateAllTogether: "Set them all up together"
        case .stateNotchIsTheIsland: "on this screen the notch is the island"
        case .stateDropToSeparate: "Drop here to set up on its own"
        case .lookSharedEverywhere: "The same in every state"
        case .lookStateLink: "Link"
        case .lookStateUnlink: "Unlink"
        case .lookStateMixed: "The selection spans more than one link"
        case .lookEditingEverything: "Editing every state"
        case .lookEditingStates: "Editing"
        case .lookEditingCount(let n): "Editing \(n) situations"
        case .statePhaseCollapsed: "Away"
        case .statePhasePeek: "Revealed"
        case .statePhaseOpen: "Open"
        case .statePhaseFullscreen: "Full screen"
        case .stateSurroundingOrdinary: "Ordinary"
        case .stateSurroundingFullscreen: "Another app full-screen"
        case .lookQuietLevel: "Visible"
        case .lookText: "Text"
        case .lookBrightness: "Brightness"
        case .lookColour: "Colour"
        case .lookDensity: "Density"
        case .lookTextSize: "Text size"
        case .densityCompact: "Compact"
        case .densityNormal: "Normal"
        case .densityCozy: "Cozy"
        case .lookLanguage: "Language"
        case .languageSystem: "System"
        case .lookNameThisLook: "Name this style"
        case .styleGlass: "Glass"
        case .styleSolid: "Solid"
        case .styleSmoke: "Smoke"
        case .styleGhost: "Ghost"
        case .styleGlassSummary: "Frosted glass"
        case .styleSolidSummary: "Reads over anything"
        case .styleSmokeSummary: "Diffused"
        case .styleGhostSummary: "Barely there"
        case .appearanceAutomatic: "Match the system"
        case .appearanceLight: "Light"
        case .appearanceDark: "Dark"
        case .lookAppearance: "Appearance"
        case .lookStyle: "Style"
        case .lookOwnStyle: "Your own"
        case .lookOwnStyleSummary: "Not saved"
        case .lookSaveStyle: "Save your own"
        case .lookSaveStyleAction: "Save style…"
        case .lookFineTuning: "Fine tuning"
        case .lookFineTuningSummary: "Glass, tint, colours"
        case .lookByState: "By panel state"
        case .lookByStateSame: "The same in every state"
        case .lookByStateDiffers: "Some states differ"
        case .lookSampleDay: "When the Mac is light"
        case .lookSampleEvening: "When the Mac is dark"
        case .lookVariantHintLight: "worn when Appearance is Light, or the Mac is light"
        case .lookVariantHintDark: "worn when Appearance is Dark, or the Mac is dark"
        case .lookByClock: "Change by the clock instead of with the Mac"
        case .lookByClockOnlyAutomatic: "Applies when Appearance is Match the system."
        case .lookStyleIs(let name): "Style: \(name)"
        case .lookByClockCaption(let light, let dark): "By the clock: light from \(light):00, dark from \(dark):00"

        case .sampleTitle: "Disk"
        case .sampleChip: "78 GB free"
        case .sampleBody: "startup volume · of 460 GB"
        case .sampleFooter: "last checked a minute ago"

        // The built-in looks
        // What decides which look
        // Plugins
        case .pluginsInstalled: "Installed"
        case .pluginsOpenFolder: "Open the folder"
        case .pluginsLookAgain: "Look again"
        case .pluginsNothingInstalled:
            "Nothing installed yet. uDeck shows nothing of its own — everything in the panel comes from a plugin."
        case .pluginsStaleness(let seconds, let multiplier):
            "A card with no lifetime of its own is treated as current for \(seconds) s, dimmed after that, and blanked past \(multiplier)× it."
        case .pluginEnabled: "Enabled"
        case .pluginsTabCatalogue: "Catalogue"
        case .pluginsTabSources: "Sources"
        case .pluginsTabDevelopers: "For developers"
        case .pluginsAboutInstalled: "What is installed, what it may do, earlier versions and removal"
        case .pluginsAboutCatalogue: "Plugins from the official catalogue and your sources: install and update"
        case .pluginsAboutSources: "Where else plugins come from: your repositories on GitHub and GitLab"
        case .pluginsAboutDevelopers: "Your own plugins: link a folder, the run log, commands"
        case .pluginsUpdatesOnTab(let count): count == 1 ? "1 update" : "\(count) updates"
        case .pluginStatusFolderGone: "Folder gone"
        case .pluginStatusWontLoad: "Does not load"
        case .pluginStatusAsksPermission: "Waiting for permission"
        case .pluginStatusDeclined: "Declined"
        case .pluginStatusOff: "Off"
        case .pluginStatusFailed: "Last run failed"
        case .pluginStatusUpdate(let version): version.map { "\($0) available" } ?? "Update available"
        case .pluginStatusRuns: "On"
        case .pluginShowInFinder: "Show in Finder"
        case .catalogueUpdateAll(let count): "Update all (\(count))"
        case .catalogueUpdateAllLeft(let names): "Not updated — each warns first, on its own row: \(names)"
        case .pluginSettings: "Settings"
        case .pluginSettingsGeneral: "General"
        case .sectionAllPlugins: "All plugins"
        case .pluginAboutPart: "About the plugin"
        case .pluginMoreActions: "More"
        case .pluginOpenPage: "Settings"
        case .menuPanelDefaults: "Defaults…"
        case .sidePinned: "Pinned"
        case .menuPanelPin: "Pin beside the field"
        case .menuPanelUnpin: "Unpin"
        case .pluginSettingsPreview: "How it looks"
        case .pluginSettingsPreviewWaits: "The plugin shows how it looks while it is running"
        case .pluginEverySeconds(let seconds): "every \(seconds) s"
        case .pluginLastFailure(let reason): "Last failure: \(self(.failureReason(reason)))"
        case .failureReason(let reason):
            // The words `udeck-plugin run` prints, which are the format's own.
            reason.description
        case .pluginLastRun(let at, let reason, let duration, let result):
            "Last run \(at), \(Self.why(reason)), \(Seconds.fixed(duration, places: 2)) s: " + {
                switch result {
                case .card: "a card"
                case .lateCard(let failure): "a card, and a failure: \(self(.failureReason(failure)))"
                case .failure(let failure): "a failure: \(self(.failureReason(failure)))"
                }
            }()
        case .pluginStandardErrorEnd: "The end of its standard error:"
        case .pluginStandardErrorNothing: "Nothing on standard error."
        case .pluginStandardErrorBefore(let bytes):
            bytes == 1 ? "(1 byte came before what uDeck kept)" : "(\(bytes) bytes came before what uDeck kept)"
        case .permissionsAsksNothing: "Asks for nothing"
        case .permissionsAsksTo: "This plugin asks to:"
        case .permissionsDeclared: "Declared"
        case .permissionsDeclaredHelp:
            "uDeck shows you this and will not start the plugin without your agreement, but it cannot hold it against a running program — see the plugin documentation."
        case .permissionsPluginAsksTo(let name): "\(name) asks to:"
        case .permissionsAsksNothingUnverified(let name): "\(name) asks for nothing, but its code is unverified"
        case .permissionsFolderUnreadable(let name): "uDeck could not read every file in \(name)'s folder, so it does not run it"
        case .permissionsUnverifiedSource(let ref, let repository, let changedHere):
            "Nobody verified this code: it comes from \(Self.line(ref)) of \(repository)"
                + (changedHere ? ", changed on this Mac since" : "")
                + ", not from what the repository merged. uDeck asks again whenever it changes."
        case .permissionsUntrustedSource(let address, let changedHere):
            "Nobody verified this code: it comes from the default branch of \(address), a source you have not trusted"
                + (changedHere ? ", and it was changed on this Mac since" : "")
                + ". uDeck asks again whenever it changes."
        case .permissionsTrustedSource(let name, let address, let changedHere):
            "This code comes from the default branch of \(address), a source you trust as \(name). uDeck does not read it: the guarantee is that of whoever can merge into \(address)."
                + (changedHere ? " It was changed on this Mac since it was installed, and nobody vouches for that change." : "")
        case .permissionsSourceUnknown:
            "uDeck cannot read ~/.udeck/installed.json, so nothing says where this code came from: it is asked about by what it is, and again whenever it changes."
        case .permissionsUnsandboxed:
            "uDeck runs this plugin as you, without a sandbox. Allowing it means agreeing to run this program; declining means uDeck never starts it."
        case .permissionsAllowAndRun: "Allow and run"
        case .permissionsTrustUpdates(let name): "Trust \(name)'s updates while it asks for the same"
        case .permissionsTrustUpdatesHelp:
            "An update from the same place that asks for nothing more runs without asking. One that asks for more is asked about."

        // Plugins from a repository
        case .pluginsOfficialCatalogue: "Official catalogue"
        case .pluginsOfficialCatalogueHelp(let source):
            "uDeck reads the list of plugins in \(source) a few seconds after it starts, once a day, when you open this pane and the list is more than an hour old, and when you press Check now — the list and each plugin's manifest; for a plugin installed from a branch or a pull request, also where that branch or pull request is now — a fork's branch asked of the fork — and, once it has moved, its list of files, that plugin's manifest there and one comparison with what is installed. A plugin's files are fetched when you press Install, and when a verified plugin updates itself. Off, uDeck makes no request to the official repository; sources you added are read until you remove them; what is installed keeps running."
        case .catalogueCheckNow: "Check now"
        case .catalogueChecked(let source, let time): "\(source) · checked \(time)"
        case .catalogueNeverRead(let source): "\(source) · not read yet"
        case .catalogueReading: "Reading the catalogue…"
        case .catalogueOff:
            "The official catalogue is off: uDeck makes no request to the official repository, nor to its forks for Install from a link…, and does not look for updates of what was installed from them. Sources you added are still read; installed plugins keep running."
        case .catalogueEmpty: "The repository offers no plugins yet."
        case .catalogueUpdatesWaiting(let count):
            count == 1 ? "1 update is waiting" : "\(count) updates are waiting"
        case .catalogueUpdatesByThemselves: "Update verified and trusted plugins by themselves"
        case .catalogueUpdatesByThemselvesHelp:
            "After each read of its catalogue, a verified plugin, or one from the default branch of a source you trust, whose new version asks for exactly what it asks for now is updated without a press: its window stays, and so does your permission decision. A new version that asks for different permissions, a plugin you changed or put a file of your own into, and one you kept at an earlier version wait here for you to press Update."
        case .catalogueLimited(let readAt, let until):
            "GitHub allows 60 requests an hour from this network without signing in, and they are used up — by uDeck or by something else on the same connection. "
                + (readAt.map { "The list below is from \($0); " } ?? "")
                + "uDeck will look again after \(until)."
        case .catalogueRawLimited(let until):
            "GitHub's file host asked uDeck to wait; no file is fetched from it before \(until)."
        case .catalogueUnreachable(let reason, let readAt, let host):
            "Could not reach \(host): \(reason)." + (readAt.map { " The list below is from \($0)." } ?? "")
        case .catalogueNotFound(let source): "\(source) could not be found, or it is private."
        case .catalogueNotARepository(let source, let branch):
            "\(source) is not a uDeck plugin repository: there is no udeck-plugins.json at the top of \(branch)."
        case .catalogueFutureFormat(let declared):
            "This repository is in format \(declared); this uDeck reads format \(RepositoryPassport.supportedFormat). Update uDeck."
        case .catalogueInvalidPassport(let source, let reason):
            "\(source) has a udeck-plugins.json that uDeck cannot read: \(reason)."
        case .catalogueRefused(let status, let host): "\(host) refused the request (HTTP \(status))."
        case .catalogueBadAnswer(let reason, let host): "\(host) answered with something uDeck could not read: \(reason)."
        case .catalogueArrivedDifferent(let path, let expected, let got):
            "\(path) arrived different from what the repository lists (expected \(expected), got \(got))."
        case .catalogueVerified: "Verified"
        case .catalogueSize(let files, let size): files == 1 ? "1 file · \(size)" : "\(files) files · \(size)"
        case .catalogueFiles(let files): files == 1 ? "1 file" : "\(files) files"
        case .catalogueAsksTo(let list): "Asks to \(list)"
        case .catalogueInstall: "Install"
        case .catalogueUpdate: "Update"
        case .catalogueReplace: "Replace…"
        case .catalogueInstalled: "Installed"
        case .catalogueAvailable(let version): "\(version) available"
        case .catalogueChangedStill(let version): "Changed in the repository, still \(version)"
        case .catalogueAsksDifferently: "asks for different permissions"
        case .catalogueRepositoryNowHas(let version): "The repository now has \(version)"
        case .catalogueSwitchTo(let version): "Switch to \(version)"
        case .catalogueUpdateNeedsAPI(let version, let api): "\(version) needs a newer uDeck (api \(api))"
        case .catalogueUpdateNeedsUDeck(let version, let required): "\(version) needs uDeck \(required)"
        case .catalogueUpdateCannotInstall(let version): "\(version) cannot be installed here"
        case .catalogueGone: "No longer in the repository"
        case .catalogueOwnFolder(let id): "A folder of your own named \(id) is installed"
        case .catalogueMissing(let id, let path): "\(id) is not in \(path)"
        case .catalogueReinstall(let version): "Reinstall \(version)"
        case .catalogueDetails: "Details"
        case .catalogueWhatChanged: "What changed"
        case .catalogueOpenOn(let host): "Open on \(host)"
        case .catalogueEarlierVersions: "Earlier versions…"
        case .catalogueBackTo(let version): "Back to \(version)"
        case .catalogueRemove: "Remove"
        case .catalogueWorking: "Working…"
        case .catalogueReplaceConfirm(let id, let path):
            "A folder of your own named \(id) is in \(path). Installing moves it to the Trash and puts the repository's \(id) in its place."
        case .catalogueReplaceLinkConfirm(let id, let target):
            "\(id) here is a link to \(target). Installing takes the link away — the folder it leads to stays exactly as it is — and puts the repository's \(id) in its place."
        case .catalogueUpdateOverChanges(let id, let version):
            "Your changes to \(id) will be moved to the Trash and replaced with \(version)."
        case .catalogueRemoveConfirm(let id):
            "Remove \(id)? Its folder and its cache are deleted, and your permission decision, its settings and every window of it on every tab go with them."
        case .catalogueRemoveOwnConfirm(let id):
            "Remove \(id)? Its folder is moved to the Trash — it may be your only copy — and its cache, your permission decision, its settings and every window of it go."
        case .catalogueRemoveLinkConfirm(let id, let target):
            "Remove the link \(id)? Only the link goes: the folder it leads to, \(target), stays exactly as it is. What uDeck kept of the plugin goes with the link — its cache and run log, your permission decision, its settings and every window of it."
        case .catalogueSwitchConfirm(let id, let from, let to, let toTrash):
            (toTrash
                ? "\(id) is \(Self.copy(from)), with changes of yours. Your changes to \(id) will be moved to the Trash, and \(Self.copy(to)) installed in its place. "
                : "\(id) is \(Self.copy(from)); installing \(Self.copy(to)) replaces it. ") + Self.staysAfterSwitching(to: to)
        case .catalogueLinkedHere(let id): "\(id) is linked here, to a folder of your own"
        case .catalogueInstalledUnverified(let ref, let fork): "Installed here from \(Self.line(ref, fork: fork)): unverified"
        case .catalogueInstalledFromSource(let address): "Installed here from \(address): unverified"
        case .catalogueInstalledFromTrustedSource(let address, let name): "Installed here from \(address): trusted source \(name)"
        case .catalogueInstalledFromElsewhere(let copy): "Installed here: \(Self.copy(copy))"
        case .catalogueInstallFromHere: "Install from here…"
        case .catalogueSwitchToVerified(let version): "Switch to verified \(version)"
        case .catalogueMergedDiffers: "merged, and the verified version differs"
        case .catalogueClosedUnmerged: "closed without being merged"
        case .catalogueRefusal(let refusal): refusal.message
        case .catalogueFileUnreachable(let path, let reason):
            "\(path) could not be fetched: \(reason); nothing was installed."
        case .catalogueTookTooLong: "The install took more than five minutes and was stopped; nothing was installed."
        case .catalogueCannotWrite(let reason): "uDeck could not write to disk: \(reason)"
        case .catalogueStillRunning(let id):
            "Something \(id) started would not end, so its folder was left as it was. Try again in a moment."
        case .catalogueRecordsBroken(let reason):
            "~/.udeck/installed.json cannot be read, so uDeck installs, updates and removes nothing until it can: \(reason)"
        case .pluginMarkVerified: "Verified"
        case .pluginMarkUnverified: "Unverified"
        case .pluginMarkTrusted(let name): "Trusted source: \(name)"
        case .pluginMarkOwnFolder: "A folder of your own"
        case .pluginMarkModified: "Modified locally"
        case .pluginMarkMissing: "Missing"
        case .pluginFrom(let source, let commit): "From \(source) at \(commit)"
        case .pluginFromPullRequest(let number, let commit): "pull request #\(number) at \(commit)"
        case .pluginFromBranch(let name, let commit, let fork): "branch \(name)\(Self.of(fork)) at \(commit)"
        case .pluginPullRequestMergedDiffers(let number):
            "Pull request #\(number) was merged, and the verified version differs — update"
        case .pluginPullRequestMergedNothingOffered(let number):
            "Pull request #\(number) was merged; no verified version is offered here, and the plugin keeps running"
        case .pluginPullRequestClosed(let number):
            "Pull request #\(number) was closed without being merged; the plugin keeps running"
        case .pluginRefAvailable(let ref, let version, let fork): "\(version) available in \(Self.line(ref, fork: fork))"
        case .pluginRefChangedStill(let ref, let version, let fork): "Changed in \(Self.line(ref, fork: fork)), still \(version)"
        case .pluginRefNowHas(let ref, let version, let fork): "\(Self.line(ref, capitalised: true, fork: fork)) now has \(version)"
        case .pluginRefGone(let ref, let id, let fork):
            "\(id) is no longer in \(Self.line(ref, fork: fork)); the plugin keeps running"
        case .pluginRefRewritten(let ref, let fork):
            "The history of \(Self.line(ref, fork: fork)) was rewritten: its new head does not continue what is installed"
        case .pluginBranchGone(let name, let fork): "Branch \(name)\(Self.of(fork)) no longer exists; the plugin keeps running"
        case .pluginRefNotCheckedSince(let ref, let at, let fork):
            "\(Self.line(ref, capitalised: true, fork: fork)) not checked since \(at)"
        case .pluginPinned: "Kept at this version — newer ones are still shown"
        case .pluginUpdatedByItself(let date): "Updated by itself on \(date)"
        case .pluginUpdateByItselfFailed(let version):
            "Updating to \(version) by itself did not work; uDeck tries again after the next read of the catalogue."
        case .pluginMarkLinked: "Linked"
        case .pluginLinkedTo(let path): "A link to \(path): uDeck runs the plugin from there"
        case .pluginLinkNotFollowed(let destination): "A link to \(destination), which uDeck does not follow"
        case .linkFolder: "Link a folder…"
        case .linkFolderPanelMessage:
            "Choose a plugin's folder — the one with manifest.json in it. uDeck links it in and runs it where it is."
        case .linkFolderLink: "Link"
        case .linkFolderLinked(let id, let target): "Linked \(id) to \(target)."
        case .linkFolderAlready(let id, let target): "\(id) is already linked to \(target)."
        case .linkFolderOverInstalled(let id, let source, let folder, let toTrash):
            toTrash
                ? "\(id) is installed from \(source), and its copy holds changes of yours. Linking \(folder) in its place moves that copy to the Trash; its windows, settings and your permission decision stay."
                : "\(id) is installed from \(source). Linking \(folder) in its place deletes the installed copy — it is exactly what uDeck installed — and keeps its windows, settings and your permission decision."
        case .linkFolderOverOwn(let id, let path, let folder, let toTrash):
            toTrash
                ? "A folder of your own named \(id) is in \(path). Linking \(folder) in its place moves that folder to the Trash."
                : "A folder named \(id) is in \(path). Linking \(folder) in its place deletes it."
        case .linkFolderOverLink(let id, let destination, let folder):
            "\(id) is a link to \(destination) now. Linking points it at \(folder) instead; the folder it leads to now stays exactly as it is."
        case .linkFolderRefused(let refusal): Self.linkRefusal(refusal)
        case .linkInstall: "Install from a link…"
        case .linkHelp(let official):
            "Paste the link of a pull request or a branch of \(official), or of a branch of a fork of it. uDeck asks GitHub about it and lists the plugins there that are not what the catalogue has — new, or changed. Nobody verified them."
        case .linkField: "github.com/…/pull/3 or …/tree/branch"
        case .linkLookUp: "Look up"
        case .linkReading: "Asking GitHub…"
        case .linkClose: "Close"
        case .linkOff:
            "The official catalogue is off, so uDeck makes no request to the official repository, nor to its forks for a link: switch it on to install from a link."
        case .linkRefused(let refusal, let official): Self.linkRefusal(refusal, official: official)
        case .linkNotFound(let link, let official):
            switch link {
            case .pullRequest(let number): "\(official) has no pull request #\(number)."
            case .branch(let name, _): "\(official) has no branch \(name) — it may have been deleted."
            case .forkBranch(let repository, let name, _): "\(repository) has no branch \(name) — it may have been deleted."
            case .forkRepository(let repository): "\(repository) could not be found — or it is private."
            default: "\(official) has nothing at that link."
            }
        case .linkIsTheCatalogue(let official, let plugin):
            plugin.map { "That is \($0) on the default branch of \(official): it is in the catalogue below, verified." }
                ?? "That is the default branch of \(official): its plugins are the catalogue below, verified."
        case .linkHead(let ref, let commit, let fork): "\(Self.line(ref, capitalised: true, fork: fork)) at \(commit)"
        case .linkPullRequestMerged:
            "This pull request was merged. What is listed is its head as it was proposed; what the repository merged is in the catalogue."
        case .catalogueCommitGone(let commit, let host):
            "\(commit) is no longer on \(host) — the history it was on may have been rewritten — so nothing can be installed from it; nothing was changed."
        case .linkPullRequestMergedElsewhere(let base):
            "This pull request was merged into \(base), not the default branch: what is listed is its head, and nothing of it is verified."
        case .linkPullRequestClosed: "This pull request was closed without being merged."
        case .linkNothingDiffers(let ref, let plugin, let fork):
            plugin.map { "\($0) in \(Self.line(ref, fork: fork)) is what the catalogue already has: there is nothing to install from it." }
                ?? "Every plugin in \(Self.line(ref, fork: fork)) is what the catalogue already has: there is nothing to install from it."
        case .linkPluginNotThere(let ref, let plugin, let fork):
            "\(Self.line(ref, capitalised: true, fork: fork)) has no plugins/\(plugin): there is nothing to install from it."
        case .linkUnverifiedNote:
            "Nobody verified what is listed here: it is not what the repository merged. A plugin installed from here asks before it runs — even one that asks for nothing — and again whenever its code changes."

        // Sources of one's own
        case .linkNotAForkAddAsASource(let repository, let official):
            "\(repository) is not a fork of \(official). To install from it, add it as a source of its own."
        case .linkAddAsASource: "Add as a source…"
        case .linkNotGitHubAddAsASource(let host, _): "\(host) is not GitHub. A GitLab project can be added as a source of its own."
        case .sourceLinkRefused(let refusal, let official): Self.sourceLinkRefusal(refusal, official: official)
        case .sourcesBroken(let broken): Self.sourcesBroken(broken)
        case .sourceSkipped(let skipped): Self.sourceSkipped(skipped)
        case .sourceIDTaken(let name): "uDeck cannot add this source: its id would be the same as \(name)'s."
        case .sourceNotFound(let address):
            "\(address) could not be found, or it is private. If it is private, uDeck needs a token for it: Token…"
        case .sourceTokenNotFound(let address):
            "\(address) could not be found with its token: the token may not cover this repository, or the repository is gone."
        case .sourceTokenRejected(let host, let address):
            "\(host) did not accept the token for \(address): it is wrong, has expired or was revoked. uDeck sends nothing more with it; paste a new one under Token…"
        case .sourceTokenScope(let address, let host, let scope):
            "The token for \(address) may not read it: \(host) wants a token with \(scope)."
        case .sourceTokenRefused(let host, let address, let status):
            "\(host) refused the token for \(address) (HTTP \(status))."
        case .sourceMoved(let address):
            "\(address) says it has moved. uDeck does not take a token to another address: remove this source and add it at its new address."
        case .sourceTokenLimited(let address, let readAt, let until):
            "GitHub's hourly limit for the token of \(address) is used up. "
                + (readAt.map { "The list below is from \($0); " } ?? "")
                + "uDeck will look again after \(until)."
        case .sourceKeychainUnavailable(let address, let reason):
            "uDeck could not read the token for \(address) from the Keychain (\(reason)). It does not ask the Keychain again until you press Check now or Token…, or start uDeck again. Allow uDeck when macOS asks, or paste the token again under Token…"
        case .sourceTokenUnbound(let address, let origin):
            "The token for \(address) was checked with \(origin ?? "another address"), and the source now points elsewhere, so uDeck does not send it. If the new address is right, paste the token again under Token…"
        case .sourceTokenMissing(let address):
            "\(address) is read with a token, and uDeck keeps none for it, so nothing was sent. Paste its token again under Token…, or forget it there to read the source without one."
        case .sourceTokenWithdrawn(let address):
            "The token for \(address) was taken back while it was in use, so nothing more was sent with it."
        case .sourceTokenWrongProvider(let host, let looksLikeGitHub):
            looksLikeGitHub ? "This looks like a GitHub token, and \(host) is GitLab: uDeck did not send it."
                : "This looks like a GitLab token, and \(host) is GitHub: uDeck did not send it."
        case .sourceTokenClipboardCleared: "The token was removed from the clipboard."
        case .sourceTokenWriteScope:
            "This classic token has the repo scope: it can also write to every repository you can reach. uDeck only reads; a fine-grained token with Contents read-only is safer."
        case .sourceTokenCollaborator(let owner, let repository, let signIn):
            "A fine-grained token reads only repositories of your own account and of organisations you belong to. If you are only a collaborator on \(owner)/\(repository), "
                + (signIn ? "use Sign in with GitHub once \(owner) installs the uDeck app, or a classic token, which can also write."
                    : "use a classic token, which can also write.")
        case .sourceTokenChooseRepository(let owner, let repository):
            "On the page, choose Only select repositories → \(repository), and check that the resource owner is \(owner)."
        case .sourceTokenGitLabScopeHelp:
            "read_api lets this token read every project you can; on your own GitLab, a project access token (the project's Settings → Access tokens, role Reporter, scope read_api) reads only this project."
        case .sourceToken: "Token…"
        case .sourceMakeToken(let host): "Make a token on \(host)"
        case .sourceLookUpWithToken: "Look up with the token"
        case .sourceTokenField: "Paste the token"
        case .sourceForgetToken: "Forget the token"
        case .sourceSignIn(let provider): provider == SourceLink.gitlab ? "Sign in with GitLab" : "Sign in with GitHub"
        case .sourceSignInEnterCode(let host): "Enter this code on \(host). uDeck checks by itself and goes on once you have."
        case .sourceSignInCopyAndOpen(let page): "Copy the code and open \(page)"
        case .sourceSignInExpired: "The code expired; start again."
        case .sourceSignInDeclined: "Sign-in was declined."
        case .sourceSignedOut(let host): "Signed out of \(host): sign in again."
        case .sourceSignInAppNotInstalled(let owner, let repository):
            "Signed in, but the uDeck app is not installed for \(owner), so it cannot read \(repository). Install it on \(owner), choosing \(repository)."
        case .sourceSignInInstallApp(let owner): "Install the uDeck app on \(owner)…"
        case .sourceSignInApplicationField(let host): "Application ID on \(host)"
        case .sourceSignInApplicationHelp(let host):
            "To sign in to \(host), uDeck needs an application registered there: not confidential, with the read_api scope, by you (User settings → Applications) or by its admin. Paste its Application ID here."
        case .sourceSignInRefused(let host, let status, let code):
            "\(host) refused the sign-in (HTTP \(status)\(code.map { ", \($0)" } ?? ""))."
        case .sourceSignInRedirected(let host, let status):
            "\(host) answered the sign-in with a redirect (HTTP \(status)); uDeck never follows one with a secret."
        case .sourceSignInBadAnswer(let host, let status, let field):
            "\(host) answered the sign-in with something uDeck could not read (HTTP \(status), no \(field))."
        case .sourceSignInLookUpAgain: "Look up again"
        case .sourceSignOut: "Sign out"
        case .sourceSignedIn(let host): "Signed in to \(host)."
        case .sourceNoLongerAdded(let address): "From \(address) — a source no longer added"
        case .sourceRemoveConfirm(let name, let address):
            "Remove \(name) (\(address))? uDeck stops reading it and forgets its token. What was installed from it stays and keeps running; if you trusted it, those plugins become Unverified and ask again before they next run, and nothing updates or reinstalls them until you add it again."
        case .catalogueNotASourceAnyMore(let address): "\(address) is not a source any more"
        case .catalogueOfficialRepositoryChanged:
            "The address of the official catalogue now belongs to a different repository. uDeck stopped reading it, and nothing updates by itself; installed plugins keep running."
        case .sourcesAdd: "Add a source…"
        case .sourcesAddField: "github.com/owner/repo or gitlab.com/group/project"
        case .sourcesAddConfirm: "Add"
        case .sourcesAsking(let host): "Asking \(host)…"
        case .sourceNotTrusted:
            "Not trusted: nobody vouches for these plugins — each asks again whenever its code changes."
        case .sourceRemove: "Remove…"
        case .sourceTrust: "Trust…"
        case .sourceTrustConfirm(let name, let address):
            "Trust \(name) (\(address))? Plugins from its default branch will be marked Trusted source, keep your permission decision for each version, and update themselves like verified ones when they ask for nothing new. Those that ask for nothing run as soon as they are installed, with no question. uDeck does not read their code: the guarantee is that of whoever can merge into \(address)."
        case .sourceTrustConfirmButton: "Trust"
        case .sourceStopTrusting: "Stop trusting…"
        case .sourceStopTrustingConfirm(let name):
            "Stop trusting \(name)? Its plugins become Unverified and ask again before they next run, unless you allowed exactly their code before."
        case .sourceStopTrustingConfirmButton: "Stop trusting"
        case .sourcesTestBuild(let host, let base): "Test build: \(host) is read from \(base)."
        case .sourceGitLabLimited(let host, let readAt, let until, let anonymousGitLabCom):
            "\(host) asked uDeck to wait: its limit of requests from this network, or for this token, is used up. "
                + (readAt.map { "The list below is from \($0); " } ?? "")
                + "uDeck will look again after \(until)."
                + (anonymousGitLabCom
                    ? " Without a token gitlab.com allows only a few requests an hour from one network; a token raises the limit." : "")
        case .sourceNotGitLab(let host):
            "\(host) did not answer as GitLab. uDeck reads sources on github.com and on GitLab — gitlab.com or your own."
        case .sourceAlreadyAdded(let name, let address):
            name == address ? "\(address) is added already." : "\(name) (\(address)) is added already."
        case .sourceBranchNotYet:
            "Installing from a branch or a merge request of a source is not possible yet; add the project and install from its default branch."
        case .runLogSwitch: "Keep a run log for linked folders"
        case .runLogHelp(let path):
            "Every run of a linked plugin — when, why, how it ended, how long it took, the end of its standard error — goes into \(path)/<id>.log, at most 2 MB a plugin. Other plugins keep only their last run, in memory."
        case .runLogShow: "Show the logs"
        case .searchPathTitle: "Where to look for commands"
        case .searchPathHelp:
            "A command written without a path (python3) is looked for in these folders, in this order. uDeck does not take PATH from your terminal. A change counts from the next run; nothing needs restarting."
        case .searchPathAdd: "Add a folder…"
        case .searchPathPanelMessage: "Choose a folder for uDeck to look for commands in."
        case .searchPathPanelAdd: "Add"
        case .searchPathRemove: "Remove the folder"
        case .searchPathKeepOne: "At least one folder stays: without one, no command is found."
        case .searchPathUp: "Move up"
        case .searchPathDown: "Move down"
        case .searchPathRestore: "Restore the defaults"
        case .searchPathStanding(let standing):
            switch standing {
            case .lookedIn: "looked in"
            case .notThere: "not there now"
            case .notAFolder: "not a folder"
            case .notAFullPath: "not looked in: not a full path from /"
            }
        case .commandTitle: "The udeck-plugin command"
        case .commandInstall: "Install command"
        case .commandRemove: "Remove command"
        case .commandInstalled(let path):
            "Installed: \(path) leads to the copy inside this uDeck, and updates with it."
        case .commandNotInstalled(let path):
            "Not installed. Install command puts a link at \(path) to the copy inside uDeck — no administrator password — and it updates with uDeck."
        case .commandOtherCopy(let path, let target):
            "\(path) leads to another copy of uDeck: \(target). Install command points it at this one."
        case .commandForeign(let path, let what):
            "\(path) is there already, and is not uDeck's — " + {
                switch what {
                case .file: "a file"
                case .folder: "a folder"
                case .link(let destination): "a link to \(destination)"
                }
            }() + ". uDeck leaves it as it is; move it away to install the command."
        case .commandNoHelper:
            "This copy of uDeck has no command inside it — a development build. The application Scripts/make-app.sh builds has it."
        case .commandNotLasting(let place):
            switch place {
            case .lasting: "This copy of uDeck stays where it is."
            case .translocated:
                "macOS runs this uDeck from a temporary copy — it was opened where it was downloaded — so a link to its command would lead nowhere once uDeck quits. Move uDeck to Applications first, open it from there, and install the command then."
            case .diskImage(let volume):
                "This uDeck runs from the disk image \(volume), so a link to its command would lead nowhere once the image is ejected. Move uDeck to Applications first, open it from there, and install the command then."
            }
        case .commandOnPath(let folder): "Your shell looks in \(folder): type udeck-plugin in a new terminal window."
        case .commandNotOnPath(let folder, let shell, let file):
            "Your shell (\(shell)) does not look in \(folder). Add this line to \(file), then open a new terminal window:"
        case .commandPathUnknown(let folder): "Could not tell whether your shell looks in \(folder)."
        case .commandCouldNot(let reason): "It did not work: \(reason)"
        case .historyTitle(let name): "Earlier versions of \(name)"
        case .historyReading: "Reading the plugin's history…"
        case .historyNone: "The history has no versions of this plugin."
        case .historyInstalledMark: "Installed"
        case .historyInstall: "Install this version"
        case .historyFailed: "The history could not be read:"
        case .windowNotInPluginsFolder(let id, let path): "\(id) is not in \(path)"
        case .windowWillNotRun(let id): "\(id) will not run:"
        case .windowReinstall: "Reinstall"
        // A source's copy says no mark of its own before the sentence's own.
        case .windowReinstallBrings(.sourceDefault(let version, let address, let trustedName?)):
            "Reinstall puts back \(version) from \(address): trusted source \(trustedName)."
        case .windowReinstallBrings(.sourceDefault(let version, let address, nil)):
            "Reinstall puts back \(version) from \(address): code nobody verified."
        case .windowReinstallBrings(let copy): "Reinstall puts back \(Self.copy(copy)): code nobody verified."

        // What a plugin may ask for
        case .capabilityRead(let glob): "read files matching \(glob)"
        case .capabilityWrite(let glob): "write files matching \(glob)"
        case .capabilityExec(let command): "run \(command)"
        case .capabilityNetwork(let host): "reach \(host) over the network"
        case .capabilityScreen: "list and switch between running applications"
        case .capabilitySecret(let name): "be given the secret \"\(name)\" (uDeck does not hand out secrets yet)"

        // About
        case .aboutTitle: "uDeck"
        case .aboutTagline: "A panel at the top edge of the screen. Everything in it is a plugin."
        case .aboutVersion(let version): "Version \(version)"
        case .aboutCheckForUpdates: "Check for updates"
        case .aboutThisBuild: "This build"
        case .aboutNotSigned: "Not signed with a Developer ID and not notarised."
        case .aboutAdHoc:
            "Builds are ad-hoc signed, so macOS will refuse a downloaded copy on first launch — on macOS 15 and later allow it in System Settings → Privacy & Security → Open Anyway, on macOS 14 Control-click it and choose Open. A binary you built yourself is unaffected."
        case .aboutNotSandboxed: "Not sandboxed, and cannot be: plugins run commands."
        case .aboutReadPermissions:
            "Read the permissions section of the plugin documentation before installing a plugin somebody else wrote."
        case .generalStartup: "Login"
        case .generalOpenAtLogin: "Open at Login"
        case .generalOpensWhich(let path, let opens):
            opens ? "Opens: \(path)" : "Would open: \(path)"
        case .generalNotInstalled(let path):
            "This copy is not installed as an application, so it cannot be opened at login: \(path). Build one with Scripts/make-app.sh and run that."
        case .generalRecordVanished: "macOS no longer has this record."
        case .generalDidNotTake: "macOS did not keep this record."
        case .generalAnotherCopy(let path):
            "There is another copy of uDeck on this Mac: \(path) — the record may have gone to it."
        case .generalWaitsForApproval: "macOS is waiting for you to allow it in System Settings."
        case .generalLoginFailed(let reason): "It did not work: \(reason)"
        case .generalOpenLoginItems: "Open Login Items & Extensions"

        case .updatesTitle: "Updates"
        case .updatesCheckNow: "Check now"
        case .updatesCheckAndInstall: "Check and update"
        case .menuCheckAndInstall: "Check and Update uDeck"
        case .updatesAutomatically: "Check for updates automatically"
        case .updatesAutomaticallyHelp:
            "Once an hour, uDeck asks github.com whether there is a newer version. Off, it asks only when you press Check and update."
        case .updatesWhenNew: "When a new version is out"
        case .updatesModeTell: "Only tell me"
        case .updatesModeTellHelp: "Nothing is downloaded until you press Update."
        case .updatesModeDownloadAhead: "Download it ahead and wait for Update"
        case .updatesModeDownloadAheadHelp:
            "It is downloaded and its signature checked at once; Update then only restarts uDeck."
        case .updatesModeInstallByItself: "Download and install it by itself"
        case .updatesModeInstallByItselfHelp:
            "uDeck restarts into the new version when nothing is under way and the panel is away, or you are; your plugins, windows and settings stay."
        case .updatesNotify: "Send a notification about a new version"
        case .updatesNotifyHelp: "One for each version. Clicking it opens this section."
        case .updatesNotifyDenied: "Notifications for uDeck are off in macOS."
        case .updatesOpenNotificationSettings: "Open notification settings"
        case .updatesWhatsNew(let version): "What's new in \(version)"
        case .updatesNeverChecked: "Never checked."
        case .updatesJustChecked: "Checked just now."
        case .updatesLastChecked(let when): "Last checked \(when)."

        case .updatesInstalled: "Installed"
        case .updatesLatest: "Latest"
        case .updatesChecking: "Checking…"
        case .updatesUpToDate: "uDeck is up to date."
        case .updatesAvailable(let version): "Version \(version) is available."
        case .updatesUpdate: "Update"
        case .updatesDownloading: "Downloading…"
        case .updatesReady: "Downloaded and ready."
        case .updatesFailed(let reason): "The check did not finish: \(reason)"

        case .noticeFoundTitle(let version): "uDeck \(version) is out"
        case .noticeFoundBody: "Update now? It downloads and restarts."
        case .noticeDownloadedTitle(let version): "uDeck \(version) is downloaded"
        case .noticeDownloadedBody: "Update now? uDeck restarts in a couple of seconds."
        case .noticeUpdatedTitle(let version): "uDeck updated to \(version)"
        case .noticeUpdatedBody: "Click to see what's new."
        case .noticeUpToDateTitle(let version): "uDeck \(version) is the latest"
        case .noticeUpToDateBody: "There is nothing newer."
        case .noticeLater: "Later"
        case .noticeSend: "Send"

        case .menuBrokenPlugins(let count):
            count == 1 ? "1 plugin will not run" : "\(count) plugins will not run"

        case .aboutProblems: "Problems"

        // The panel
        case .deckNothingPlaced: "Nothing placed yet"
        case .deckNothingOwn: "uDeck shows nothing of its own. Open it and add a plugin."
        case .deckClickToWork: "Click or press a key to work in here"
        case .cardRefreshNow: "Refresh now"
        case .cardRemoveFromTab: "Remove from this tab"
        case .placeShowAs: "Show"
        case .placeName(let place):
            switch place {
            case .card: "As a card"
            case .tab: "As a tab"
            case .window: "In a window"
            case .mini: "In a mini window"
            }
        case .placeMiniNote: "Above everything"
        case .placeAway(let title, let place):
            switch place {
            case .card: title
            case .tab: "\(title) is in a tab of its own"
            case .window: "\(title) is in a window"
            case .mini: "\(title) is in a mini window"
            }
        case .placeAwayNote: "Everything is there now. There is no second copy here"
        case .placeShow(let place):
            switch place {
            case .card: "Show"
            case .tab: "Show the tab"
            case .window: "Show the window"
            case .mini: "Show the mini window"
            }
        case .placeBringBack(let place):
            switch place {
            case .card: "Bring back here"
            case .tab: "Back to the board"
            case .window, .mini: "Back to the panel"
            }
        case .placeShowThing(let name): "Show “\(name)”"
        case .placeBackToBoard: "Back to the board"
        case .placeClose: "Close"
        case .cardDragToMove: "Drag to move this window"
        case .cardDragToResize: "Drag to resize, in whole cells"
        case .cardOwnDrawing: "PLUGIN'S OWN DRAWING"
        case .cardLastRunFailed(let at, let reason): "Last run failed at \(at): \(self(.failureReason(reason)))"
        case .cardShowingValuesFrom(let time): "showing values from \(time)"
        case .cardLastRunFailedDot: "The last run failed"
        case .cardKindNotDrawn(let kind): "\"\(kind)\" is not drawn by this version of uDeck"
        case .feedActions(let count): count == 1 ? "1 action" : "\(count) actions"
        case .feedActionRunning: "running"
        case .feedEarlierMore: "Earlier entries above"
        case .feedEarlier(let count): count == 1 ? "1 more entry above" : "\(count) more entries above"
        case .feedToNewest: "To the newest — and follow it"
        case .feedLinkOpenInEditor: "Open in the Editor"
        case .feedLinkQuickLook: "Quick Look"
        case .feedLinkShowInFinder: "Show in Finder"
        case .feedLinkOpenInFinder: "Open in Finder"
        case .feedLinkCopyPath: "Copy the Path"
        case .feedLinkPutInTheField: "Put the Path in the Field"
        case .feedLinkOpenInBrowser: "Open in My Browser"
        case .feedLinkCopyAddress: "Copy the Address"
        case .feedLinkOpen: "Open"
        case .feedLinkOpenInWindow: "Open in a uDeck Window"
        case .pageOpen: "Open"
        case .pageInBrowser: "In My Browser"
        case .pageReload: "Reload"
        case .pageClose: "Close"
        case .pageGone: "The file is gone"
        case .viewerBack: "Back"
        case .viewerForward: "Forward"
        case .viewerAddress: "Address"
        case .viewerInMyBrowser: "In My Browser"
        case .viewerCopy: "Copy"
        case .viewerInPreview: "In Preview"
        case .viewerInFinder: "In Finder"
        case .viewerOpenInApp: "Open"
        case .viewerCannotShow: "uDeck cannot show this file"
        case .viewerZoom: "The wheel zooms; a double-click fits it"
        case .askMineTitle: "Open in your browser?"
        case .askMineRefusesInside: "This site does not let one sign in inside an app"
        case .askMineOnce: "Just Now"
        case .askMineNo: "No, in uDeck"
        case .sectionLinks: "Links and Browser"
        case .linksWhere: "Where to Open"
        case .linksAllowed: "Allowed in My Browser"
        case .linksAllowedNone: "None yet — «Always for» a site adds it"
        case .linksRemove: "Remove"
        case .viewerInEditor(let name): name.map { "In \($0)" } ?? "In the Editor"
        case .viewerOf(let index, let count): "\(index) of \(count)"
        case .askMineBody(let address, let browser):
            "\(address) will open in \(browser) — your accounts and extensions are there. uDeck does not touch your browser without your leave"
        case .askMineAlways(let site): "Always for \(site)"
        case .linksOpeningChoice(let opening):
            switch opening {
            case .udeck: "uDeck's Browser"
            case .askForMine: "My Browser — Ask"
            }
        case .linksOpeningNote(let opening):
            switch opening {
            case .udeck: "Always, by default: links, pictures, files — in a uDeck window, the panel staying"
            case .askForMine: "Every link asks first: in your browser or in uDeck"
            }
        case .sideDragToWiden: "Drag to widen it into a list; double-click to open or close it"
        case .sideUnfold(let count): "\(count) more — show them"
        case .sideBoardOpen: "All of them on a board"
        case .sideBoardClose: "Close the board"
        case .sideBoardMore(let count): "\(count) more"
        case .colorReset: "Reset"
        case .feedActionFailed: "failed"
        case .feedCopy: "Copy"
        case .feedCopied: "Copied"
        case .inputSend: "Send"
        case .inputStop: "Stop"
        case .inputAttach: "Attach files"
        case .inputRemoveFile: "Remove"
        case .suggestAll: "All"
        case .suggestRecent: "Recent"
        case .suggestSearch: "Search…"
        case .suggestSearching: "Searching…"
        case .suggestNothing: "Nothing found"
        case .suggestKeys: "↑↓ choose · Tab insert · Esc close"
        case .suggestOpen: "Commands, skills and files (⌘/)"
        case .inputDropFiles: "Drop to attach to the message"
        case .cardUnsupportedRow(let kind):
            "this plugin sent a \"\(kind)\" row, which this version of uDeck does not draw"
        case .emptyNoPlugins: "No plugins installed"
        case .emptyTabEmpty: "This tab is empty"
        case .emptyNoPluginsBody(let path):
            "uDeck shows nothing by itself — everything in the panel comes from a plugin. Put one in \(path) to begin."
        case .emptyTabEmptyBody: "Add one of the installed plugins to this tab."
        case .emptyOpenPluginsFolder: "Open the plugins folder"
        case .emptyLookAgain: "Look for plugins again"
        case .emptyAdd: "Add"
        case .islandNothingPlaced: "uDeck, nothing placed yet"
        case .islandWorstState(let state): "uDeck, worst state \(state)"

        // Tabs and the panel's own controls
        case .tabName: "Tab name"
        case .tabAdd: "Add a tab"
        case .tabRename: "Rename"
        case .tabClose: "Close tab"
        case .tabClickAgainToRename: "Click again to rename"
        case .tabShowThis: "Show this tab"
        case .controlRefresh: "Refresh everything now"
        case .controlSettings: "Settings"
        case .controlAddPlugin: "+ Plugin"
        case .controlAddPluginHelp: "Add a plugin to this tab"
        case .controlAddPluginHere: "Add plugin"
        case .controlSendAway: "Send the panel away"

        // Verbs
        case .actionSave: "Save"
        case .actionBack: "Back"
        case .actionDelete: "Delete"
        case .actionAllow: "Allow"
        case .actionDecline: "Decline"
        case .actionRun: "Run"
        case .actionCancel: "Cancel"
        case .actionClear: "Clear"

        // Units
        case .unitMilliseconds(let value): "\(value) ms"
        case .unitPoints(let value): "\(value) pt"
        case .unitSeconds(let value): String(format: "%.1f s", value)
        case .unitPercent(let value): "\(value) %"
        }
    }

    /// Why a run happened, as a sentence about it says it.
    static func why(_ reason: RefreshReason) -> String {
        switch reason {
        case .launch: "at launch"
        case .interval: "on its interval"
        case .manual: "asked for"
        }
    }

    /// A branch or a pull request, as a sentence names it: *pull request #3*,
    /// *branch fix/uptime*, *branch fix of someone/udeck-plugins* — a fork's
    /// branch, `fork` its `owner/repo`.
    static func line(_ ref: PluginRef, capitalised: Bool = false, fork: String? = nil) -> String {
        let said: String
        if let number = ref.pullRequestNumber {
            said = "pull request #\(number)"
        } else if ref.kind == PluginRef.branchKind {
            said = "branch \(ref.name ?? "")" + of(fork)
        } else if ref.isDefault {
            said = "the default branch"
        } else {
            said = [ref.kind, ref.name].compactMap { $0 }.joined(separator: " ")
        }
        guard capitalised, let first = said.first else { return said }
        return first.uppercased() + said.dropFirst()
    }

    /// What stays when a copy from another line of history comes, by the copy
    /// that comes: a verified copy runs on the decision there is, as its
    /// version allows; code nobody verified is held to its tree
    /// (`ConsentBasis`), so it asks before it runs — unless that very code
    /// was allowed before.
    static func staysAfterSwitching(to copy: CopyName) -> String {
        if case .verified = copy { return "Its windows, settings and your permission decision stay." }
        // A trusted source's copy: whose guarantee it is, and a decision held to that source's version (S4-09).
        if case .sourceDefault(_, _, _?) = copy {
            return "Its windows and settings stay. The code that comes is that of a source you trust: it asks before it runs, unless it asks for nothing or you allowed this version from that source before."
        }
        return "Its windows and settings stay. Nobody verified the code that comes: it asks before it runs, unless you allowed exactly that code before."
    }

    /// What follows a fork's branch's name: *of someone/udeck-plugins*;
    /// nothing for the official repository's own.
    static func of(_ fork: String?) -> String {
        fork.map { " of \($0)" } ?? ""
    }

    /// A copy as a warning names it (`CopyName`) — a copy of a source of
    /// one's own with whose guarantee it is.
    static func copy(_ name: CopyName) -> String {
        switch name {
        case .verified(let version, let repository): "the verified \(version) from \(repository)"
        case .sourceDefault(let version, let address, let trustedName):
            "\(version) from \(address)" + (trustedName.map { ": trusted source \($0)" } ?? ": unverified")
        case .pullRequest(let number, let commit, let version): "\(version) from pull request #\(number) at \(commit)"
        case .branch(let branch, let commit, let version, let fork): "\(version) from branch \(branch)\(of(fork)) at \(commit)"
        case .other(let commit, let version): "\(version) at \(commit)"
        }
    }

    /// Why a pasted link is not read (`RepositoryLink.Refusal`).
    static func linkRefusal(_ refusal: RepositoryLink.Refusal, official: String) -> String {
        switch refusal {
        case .empty: "Paste the link of a pull request or a branch of \(official), or of a branch of a fork of it."
        case .notALink:
            "That is not a github.com link. Paste the link of a pull request or a branch of \(official), as the browser shows it."
        case .notGitHub(let host):
            "\(host) is not GitHub. A GitLab project can be added as a source of its own."
        case .commit(let sha):
            "That is the link of one commit" + (sha.isEmpty ? "" : ", \(sha.prefix(7))")
                + ". Installing a single commit is not possible yet: paste the link of its pull request or its branch."
        case .otherRepositoryPullRequest(let repository, let number):
            "Pull request #\(number) of \(repository) is not one of \(official)'s. Paste the link of its branch instead: a branch of a fork of \(official) can be installed from."
        case .notABranch(let name): "\(name) is not a name git allows for a branch."
        case .unsupported:
            "That page names no pull request and no branch. Paste the link of a pull request (…/pull/3) or a branch (…/tree/name)."
        }
    }

    /// Why an address pasted into **Add a source…** is not read (`SourceLink.Refusal`).
    static func sourceLinkRefusal(_ refusal: SourceLink.Refusal, official: String) -> String {
        switch refusal {
        case .empty:
            "Paste the address of a GitHub repository or a GitLab project, as the browser shows it: github.com/owner/repo or gitlab.com/group/project."
        case .notALink:
            "That is not the address of a repository or a project. Paste it as the browser shows it: github.com/owner/repo or gitlab.com/group/project."
        case .notHTTPS: "Sources are read over HTTPS only: paste the address that starts with https://."
        case .ssh: "That is git's address over SSH. Paste the page of the repository or the project instead, as the browser shows it."
        case .login: "That address has a name or a password in it. Paste it without one, as the browser shows it."
        case .notARepository(let page):
            "\(page.contains(".") ? page : "github.com/\(page)") is not a repository's page: paste the repository's own, github.com/owner/repo."
        case .officialCatalogue: "That is \(official), the official catalogue: its plugins are listed above, verified."
        case .notAProject:
            "That is not a project's address: paste the project's page, as gitlab.com/group/project, or with your own host and its groups."
        case .readsAsAnother(let other): "That address reads as \(other)."
        }
    }

    /// Why `~/.udeck/sources.json` cannot be used (`SourceList.Broken`).
    static func sourcesBroken(_ broken: SourceList.Broken) -> String {
        let until = "so uDeck reads, adds and removes none of your sources until the file is put right."
        return switch broken {
        case .unreadable(let detail):
            "~/.udeck/sources.json cannot be read, so uDeck reads, adds and removes none of your sources until it can: \(detail)"
        case .idNotDerived(let id, let named):
            "~/.udeck/sources.json gives \(named) the id \(id ?? "null"), which is not the id uDeck gives that repository, \(until)"
        case .sameID(let id): "~/.udeck/sources.json gives two sources the id \(id), \(until)"
        case .sameRepository(let one, let other):
            "~/.udeck/sources.json lists one repository twice, as \(one) and as \(other), \(until)"
        }
    }

    /// Why an entry of `~/.udeck/sources.json` is left out (`SourceList.Skipped`).
    static func sourceSkipped(_ skipped: SourceList.Skipped) -> String {
        let name = skipped.named ?? "entry \(skipped.position)"
        let why = switch skipped.reason {
        case .notAnEntry: "it is not a source"
        case .unknownProvider(let provider): provider.map { "its provider, \($0), is not one this uDeck reads" } ?? "it names no provider"
        case .noRemoteID: "it has no remoteID, the number its host knows it by"
        case .address(.readsAsAnother(let other)): "it reads as \(other), not as written"
        case .address: "it is not an address uDeck reads a source at"
        }
        return "uDeck leaves out \(name) in ~/.udeck/sources.json: \(why)."
    }

    /// Why **Link a folder…** linked nothing.
    static func linkRefusal(_ refusal: FolderLinkRefusal) -> String {
        switch refusal {
        case .busy: "Another plugin is being installed, updated, removed or linked; try again in a moment."
        case .recordsBroken(let reason):
            "installed.json cannot be read, so uDeck replaces no plugin until it can: \(reason)"
        case .failed(let reason): "The folder could not be linked: \(reason)"
        case .folder(let reason):
            switch reason {
            case .notThere(let folder): "\(folder) is not there."
            case .notAFolder(let folder): "\(folder) is not a folder: choose the plugin's folder, the one with manifest.json in it."
            case .insideUDeck(let folder, let udeck):
                "\(folder) is inside uDeck's own folder, \(udeck), where uDeck writes and deletes. Link a folder of your own."
            case .holdsUDeck(let folder, let udeck): "\(folder) holds uDeck's own folder, \(udeck). Choose the plugin's folder itself."
            case .noManifest(let folder): "\(folder) has no manifest.json, so it is not a plugin's folder."
            case .manifestUnreadable(let manifest, let detail):
                "\(manifest) is not a manifest uDeck can read: \(detail). The link is named after its id."
            case .recordsUnreadable(let file, let detail):
                "\(file) cannot be read, so whether the plugin is installed is not known; nothing was linked"
                    + (detail.map { " (\($0))" } ?? "") + "."
            case .taken(let link): "\(link) is taken."
            case .cannotLink(let link, let detail): "\(link) could not be made: \(detail)"
            }
        }
    }
}
