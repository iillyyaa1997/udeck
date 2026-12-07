"""Plugins from a repository: the catalogue, installing, updating, removing — and saying no.

Fifty-seven checks, one per row of the table in docs/plugin-repository.md ("The
lab's checks") but its last — `smoke.real-pull-request`, against the real GitHub,
is in check_smoke.py — and all of them against the same two things: a release build of
this checkout, and a fake GitHub served inside the guest
(`plugin_repository.FakeGitHub`, `e2e/guest/fake-github.py`) whose content is
the fixture commits in `e2e/fixtures/plugin-repository/` — `c1` with `uptime`
1.0.0 and three plugins uDeck must refuse, `c2` the same with `uptime` 1.1.0,
asking for what 1.0.0 asks, and `c3` with `uptime` 1.2.0, asking for one
command more.
These checks never talk to github.com from the guest; every lab build is pointed
at the fake, and the build step refuses one that is not (`builds.Builder._verify`).
(The lab as a whole does, from the Mac it runs on, for the update checks that take
a published release — `releases`, `updates.github_answers` — and for one of these:
`plugins.source-downgrade-to-0-7-0` fetches the released 0.7.0 that way, and runs
it with the official catalogue off.) The sources of one's own the stage-4 checks
add are the fake's too: repositories of their own in
`e2e/fixtures/plugin-repository/sources/github/`, each with its own number, and
GitLab projects in `…/sources/gitlab/<host>/`, which the same fake answers as two
GitLabs, each on a port of its own (`config.GITLAB_PORTS`), every lab build
pointed at them by its host map (`UDeckPluginsHostMap`).

**Three oracles, and none of them is what uDeck says about itself.** The fake's
access log is the traffic: what uDeck asked for, and what it did not — a check
about "only this plugin's files" or "no request for two minutes" is a sentence
about that log. The guest's `~/.udeck` is what uDeck did to the disk: the
folder, hashed as git would (by the fake's code, in the guest, against the id
the fake gave the fixture — so Python and uDeck's Swift have to agree),
`installed.json`, `layout.json`, `grants.json`. And the screens — Settings →
Plugins and the panel's card — are read through the accessibility API by the
identifiers uDeck gives every control there, and pressed with the machine's
pointer where the API says they are (`ui`), the way the operator presses them.

**What the lab does by hand, and why each is not a shortcut through uDeck.**
Placing a plugin on a tab is writing `layout.json` while uDeck is not running:
the table asks what uDeck does with a window it has, not how a window is made,
and the tab is empty but for it. The consent is given where the operator gives
it, on the card in the panel. A file changed on disk, and a manifest broken and
mended, are changed over SSH, because that is what "changed on disk" means.
Nothing else is written into the guest: every install, update, removal and
switch is a click — but for the updates a verified plugin makes by itself
(`plugins.verified-updates-itself`), where nothing is pressed at all, which is
the point. A check that moves `main` and presses **Update** starts uDeck with
**Update verified plugins by themselves** switched off in `settings.json`
(`_prepare(updates_itself=False)`), so that what it moves `main` to is offered
rather than installed before it can press anything. The plugins the lab writes itself — linked working copies
outside `~/.udeck`, folders of commands — are written over SSH, as an author
writes them, and linked in by hand where the check is not about linking; a
folder chosen in Settings is chosen in the system's folder panel, by typing its
path (`ui.choose_folder`).
"""

import base64
import hashlib
import json
import re
import shlex
import time
import uuid

from udeck_e2e import app, config, panel, plugin_repository, releases, ui, updates
from udeck_e2e.errors import CheckFailed, LabError, NotThere, expect
from udeck_e2e.plugin_repository import FakeGitHub, described

VERSION = ("0.4.1", "6")

UPTIME = "uptime"
FUTURE_API = "future-api"
FUTURE_UDECK = "future-udeck"
LINKED = "linked"
FIXTURE_PLUGINS = (FUTURE_API, FUTURE_UDECK, LINKED, UPTIME)

UDECK_HOME = "~/.udeck"
INSTALLED = f"{UDECK_HOME}/installed.json"
LAYOUT = f"{UDECK_HOME}/layout.json"
GRANTS = f"{UDECK_HOME}/grants.json"
PLUGIN_SETTINGS = f"{UDECK_HOME}/plugin-settings.json"
SETTINGS = f"{UDECK_HOME}/settings.json"

# The spec's own number: on a fresh guest the catalogue is read "within a minute".
# uDeck waits `CatalogueSchedule.launchDelay`, 5 s, after the panel is ready.
CATALOGUE_SECONDS = 60

# From a press to the thing it does being on disk. An install is a handful of
# small files from the guest's own loopback; a minute is room for a busy guest.
OPERATION_SECONDS = 60

# From the plugin being allowed to its card saying so: the first run starts at
# once and is given `timeout` 2 s by the fixture's manifest.
CARD_SECONDS = 30

# "Within seconds", for a file changed on disk: the folder watcher, a re-read and
# a re-hash. Fifteen is several times what that takes.
NOTICED_SECONDS = 15

# From the card first asking to its standing still (`_once_it_stands_still`): ten
# readings half a second apart, its own time rather than what the wait for the card
# left over. Chosen, not measured; every card of run 38320594808 (18) came to rest
# within the shared deadline it had before.
CARD_SETTLES_SECONDS = 5

# How long uDeck with the catalogue switched off is listened to (the table's own
# two minutes).
SILENCE_SECONDS = 120

# How far ahead the fake says the limit resets. The table asks for "no API
# request before the reset", so the check listens until then: short enough to
# listen to whole, long enough for a Check now, an install and a second Check
# now to happen inside it on a busy guest. Each of those is a walk of Settings
# → Plugins or a search through it, and a walk took 40 to 76 s in R3 — with
# R2's uDeck too (.build/e2e/kept/20261011-142556Z…145510Z, walks.txt, 43
# controls and no Install from a link…). From the limit to the install took
# 100 to 115 s on 2026-10-10 and 159 and 205 s on 2026-10-11, so 150 s left the
# install past the reset twice (20261011-160328Z, -222503Z): seven minutes
# holds five walks of the slowest measured, with room.
LIMIT_SECONDS = 420

# What the rows say, in the guest's English (Q43): English.swift.
AVAILABLE_1_1_0 = "1.1.0 available"
# c3's uptime asks for one command more (catalogueAvailable, catalogueAsksDifferently).
AVAILABLE_1_2_0_ASKS = "1.2.0 available, asks for different permissions"
UPDATED_BY_ITSELF = "Updated by itself on "
VERIFIED = "Verified"
MODIFIED = "Modified locally"
LIMIT_USED_UP = "they are used up"
TRASH_WARNING = "Your changes to {id} will be moved to the Trash"
REMOVE_TO_THE_TRASH = "Its folder is moved to the Trash"

# What the fixture's card action writes, in the guest (e2e/fixtures/plugin-repository/*/plugins/uptime/hold.sh).
HOLD_LOG = "/tmp/udeck-e2e-hold.log"
ARRIVED_DIFFERENT = "arrived different from what the repository lists"

# What the fixture's card says, row by row (e2e/fixtures/plugin-repository/*/plugins/uptime/uptime.sh).
RUNS = "runs since install"
VERSION_ROW = "version"

# A linked folder: a plugin of the lab's own, in a working copy outside ~/.udeck,
# linked into the plugins folder (plugins.linked-folder). Its card says the same
# two rows as the fixture's, so that it is read the same way.
LINKED_CARD = "linked-card"
WORK = "~/udeck-e2e-work"

# The working copy written into while the panel is open, as an editor or a build
# writes into one: a file touched every TOUCH_EVERY seconds, TOUCHES times, with
# the plugin polled every TOUCHED_INTERVAL seconds — longer than the touches are
# apart. Each touch reads the plugins folder again; a uDeck that starts every
# interval over on each read runs it not once meanwhile, and one that leaves an
# unchanged plugin's interval alone runs it about every TOUCHED_INTERVAL seconds:
# four times in the 21 s, and at least MINIMUM_RUNS_WHILE_TOUCHED on a busy guest.
TOUCHES = 7
TOUCH_EVERY = 3
TOUCHED_INTERVAL = 5
MINIMUM_RUNS_WHILE_TOUCHED = 3

# What Settings says of a linked folder and of removing it (English.swift:
# pluginMarkLinked, catalogueRemoveLinkConfirm).
LINKED_MARK = "Linked"
ONLY_THE_LINK = "Only the link goes"

# Link a folder… (plugins.link-a-folder): a working copy linked through Settings,
# with an id nothing has, and one with uptime's id over the installed uptime.
LINK_ME = "link-me"
UPTIME_WORK = "uptime-work"
# English.swift: linkFolderLinked, linkFolderOverInstalled (toTrash: false),
# linkFolderOverLink.
LINKED_TO = "Linked {id} to "
OVER_THE_INSTALLED = "{id} is installed from github.com/{repository}. Linking "
DELETES_THE_COPY = "deletes the installed copy"
OVER_A_LINK = "{id} is a link to "

# The run log (plugins.run-log-switch): a linked plugin that says something on
# standard error every run, polled every RUN_LOG_INTERVAL seconds, and how many
# entries its log has to have once the switch is on.
LOGGED = "logged"
LOGGED_SAYS = "said on standard error"
RUN_LOG_INTERVAL = 2
RUN_LOG_ENTRIES = 2
RUN_LOG_SECONDS = 30

# A failed run on a fresh card (plugins.failed-run-on-a-fresh-card): a linked
# plugin whose card lasts FLAKY_TTL seconds, polled every FLAKY_INTERVAL, that
# fails while a file named FAIL is in its folder (English.swift:
# cardLastRunFailed, cardShowingValuesFrom).
FLAKY = "flaky"
FAIL = "fail"
FLAKY_TTL = 300
FLAKY_INTERVAL = 3
FLAKY_SAYS = "ValueError: told to fail"
LAST_RUN_FAILED = "Last run failed at "
EXITED_3 = "the producer exited with status 3"
VALUES_FROM = "showing values from "
# The panel's own buttons (WorkspaceView.swift: controls) — and no density
# button among them since 2026-10-05: density is set in Settings → Look; **+ Plugin**
# among them since 0.8.7.
PANEL_BUTTONS = ("panel.addPlugin", "panel.fullscreen", "panel.refresh", "panel.sendAway", "panel.settings")

# Install command (plugins.install-command): where the link goes in the guest,
# what it leads to, and what the command says.
COMMAND_LINK = "~/.local/bin/udeck-plugin"
COMMAND_IN_THE_BUNDLE = f"{app.GUEST_APPLICATIONS}/{app.APP}/Contents/Helpers/udeck-plugin"
COMMAND_USAGE = "usage: udeck-plugin check"
# English.swift: commandNotInstalled, commandInstalled, commandForeign.
NOT_INSTALLED = "Not installed."
INSTALLED_COMMAND = "Installed: "
NOT_UDECKS = "is there already, and is not uDeck's"
# What the guest's zsh is told to add (ShellPath.advice), or that it finds it.
ZSH_LINE = 'export PATH="$HOME/.local/bin:$PATH"'
SHELL_SAYS = ("Your shell looks in ", "Your shell (zsh) does not look in ")

# Where to look for commands (plugins.search-path-field): a plugin whose command
# is a bare name, found in either of two folders of the lab's own, each of which
# says which one it is.
GREETER = "greeter"
GREET = "lab-greet"
TOOLS = "~/udeck-e2e-tools"

# The same, in uDeck's Russian (Russian.swift: cardLastRunFailed, pluginMarkLinked,
# catalogueRemoveLinkConfirm, linkFolderOverInstalled, commandInstalled), for
# plugins.screens-in-russian.
RU_LAST_RUN_FAILED = "Последний запуск в "
# Why it failed, in Russian too (Russian.swift: failure): the card's line and
# Settings' last run, its seconds with a comma.
RU_EXITED_3 = "программа плагина завершилась с кодом 3"
RU_A_FAILURE = "сбой: "
RU_LINKED_MARK = "Связанная папка"
RU_ONLY_THE_LINK = "Уйдёт только ссылка"
RU_OVER_THE_INSTALLED = f"{UPTIME} установлен из github.com/{config.PLUGINS_REPOSITORY}"
RU_INSTALLED_COMMAND = "Установлена: "
# Link a folder… over a link, and Update over a link (Russian.swift:
# linkFolderOverLink, catalogueReplaceLinkConfirm): where a link leads is
# written from ~, as the folder chosen is.
RU_OVER_A_LINK = "{id} сейчас — ссылка на ~/"
RU_REPLACING_A_LINK = "{id} здесь — ссылка на ~/"
# Updating by themselves (Russian.swift: pluginUpdatedByItself, catalogueUpdatesByThemselvesHelp,
# catalogueAvailable).
RU_UPDATED_BY_ITSELF = "Обновился сам "
RU_UPDATES_BY_THEMSELVES_HELP = "После каждого чтения его каталога проверенный плагин"
RU_AVAILABLE_1_1_0 = "Доступна 1.1.0"
# What stage 3 added, in uDeck's Russian (Russian.swift: pluginMarkUnverified, pluginFromPullRequest, linkHead with
# line(_, capitalised:) and of(_), linkNotAForkAddAsASource, linkUnverifiedNote, catalogueSwitchConfirm with copy(_) and
# staysAfterSwitching(to:), catalogueInstalledUnverified with lineFrom(_), permissionsUnverifiedSource,
# permissionsAsksNothingUnverified, pluginRefRewritten, pluginRefChangedStill with lineIn(_), pluginRefNotCheckedSince,
# pluginPullRequestClosed, catalogueClosedUnmerged, pluginPullRequestMergedDiffers, catalogueMergedDiffers,
# pluginPullRequestMergedNothingOffered), for the second half of plugins.screens-in-russian.
RU_UNVERIFIED = "Не проверен"
RU_FROM_THE_PULL_REQUEST = "запрос на слияние #{number}, коммит {commit}"
RU_PULL_REQUEST_HEAD = "Запрос на слияние #{number}, коммит {commit}"
RU_BRANCH_HEAD = "Ветка {name}, коммит {commit}"
RU_FORK_HEAD = "Ветка {name} репозитория {fork}, коммит {commit}"
RU_NOT_A_FORK = ("github.com/{repository} — не форк github.com/{official}. Чтобы ставить из него, добавьте его как "
                 "отдельный источник.")
RU_NOBODY_VERIFIED_LISTED = ("То, что здесь перечислено, никто не проверял: это не то, что репозиторий влил. Плагин, "
                             "установленный отсюда, спросит перед запуском — даже если ничего не просит — и снова, как "
                             "только его код изменится.")
RU_SWITCH_FROM_VERIFIED = ("Сейчас {id} — проверенная версия {old} из github.com/{repository}. На её место встанет версия "
                           "{new} из запроса на слияние #{number}, коммит {commit}. Окна плагина и его настройки останутся. "
                           "Код, который встанет, никто не проверял: плагин спросит разрешения перед запуском, если только "
                           "вы уже не разрешали именно этот код.")
RU_SWITCH_TO_VERIFIED = ("Сейчас {id} — версия {old} из запроса на слияние #{number}, коммит {commit}. На её место встанет "
                         "проверенная версия {new} из github.com/{repository}. Окна плагина, его настройки и ваше решение о "
                         "разрешениях останутся.")
RU_INSTALLED_HERE_UNVERIFIED = "Здесь установлен из запроса на слияние #{number}: не проверен"
RU_NOBODY_VERIFIED = ("Этот код никто не проверял: он из запроса на слияние #{number} репозитория github.com/{repository}, а "
                      "не из того, что репозиторий влил. uDeck спросит снова, как только он изменится.")
RU_ASKS_NOTHING_UNVERIFIED = "{name} ничего не просит, но его код не проверен"
RU_REWRITTEN = "История запроса на слияние #{number} переписана: новый последний коммит не продолжает установленный"
RU_CHANGED_STILL = "Изменён в запросе на слияние #{number}, всё ещё {version}"
RU_NOT_CHECKED_SINCE = "Запрос на слияние #{number} не проверялся с "
RU_CLOSED_UNMERGED = "Запрос на слияние #{number} закрыт без слияния; плагин продолжает работать"
RU_CATALOGUE_CLOSED = "закрыт без слияния"
RU_MERGED_DIFFERS = "Запрос на слияние #{number} влит, и проверенная версия отличается — обновить"
RU_CATALOGUE_MERGED_DIFFERS = "влит, и проверенная версия отличается"
RU_MERGED_NOTHING_OFFERED = ("Запрос на слияние #{number} влит; проверенной версии здесь не предлагается, плагин продолжает "
                             "работать")

# How long the catalogue is made to look old while uDeck is not running, so that
# the launch reads it again (CatalogueSchedule.refreshesAtLaunch: over a day).
AGED_DAYS = 2
# A minute and a half short of a day: not read at launch (under a day), and due on the
# minute's clock 90 s after it was made so (`CatalogueSchedule.nextDue`, a day after
# the last success) — plugins.source-official-off, the clock running with the switch off.
ALMOST_A_DAY = 1 - 90 / 86400
# From the launch to the tick that reads it: the 60-second Timer's first tick that
# finds it due, at most two ticks after a launch within half a minute of the aging.
CLOCK_SECONDS = 180
# How long uDeck is listened to after a read that must not install anything: an
# update by itself starts as soon as the folders are hashed after the read, a
# second or two, and its download takes a few more on the guest's loopback.
LEFT_ALONE_SECONDS = 20
# How long an update by itself that waited on a card action may take once the
# action has ended: the minute's tick asks again (`DeckModel.startCatalogueSchedule`,
# a 60-second Timer), and then the update itself.
TICK_SECONDS = 60
# What uDeck says, in its own log (`DeckModel.updateVerifiedPlugins`), of a plugin
# that does not update itself or waits: `AutoUpdate.Reason` and `AutoUpdate.Wait`
# as Swift describes them.
DOES_NOT_UPDATE_ITSELF = "{id} does not update itself: {reason}"
UPDATES_ITSELF_LATER = "{id} updates itself later: {wait}"

# Installing from a link (stage 3). Pull request #3 of the fake's repository is
# the fixture pr3, made on c1 — uptime 1.0.1, asking for what 1.0.0 asks, and
# asks-nothing, new, asking for nothing at all — opened from a fork, whose head
# the base serves by commit as GitHub does (e2e/fixtures/plugin-repository/parents);
# the branch fix/uptime is at the same commit.
ASKS_NOTHING = "asks-nothing"
ASKS_NOTHING_NAME = "Asks nothing"
PULL = "3"
FORK = "someone/udeck-plugins"
BRANCH = "fix/uptime"
PULLS = {
    PULL: {"head": "pr3", "head_repo": FORK, "head_ref": "uptime-1.0.1", "state": "open", "merged": False,
           "merge_commit": None, "title": "uptime 1.0.1, and a plugin that asks for nothing"},
}  # fmt: skip
BRANCHES = {BRANCH: "pr3"}
# As a person pastes them: without a scheme, and into a plugin's folder on a
# branch whose name holds a '/'.
PULL_LINK = f"github.com/{config.PLUGINS_REPOSITORY}/pull/{PULL}"
BRANCH_LINK = f"https://github.com/{config.PLUGINS_REPOSITORY}/tree/{BRANCH}/plugins/{UPTIME}"
# What uDeck says of it, in the guest's English (English.swift: pluginMarkUnverified,
# pluginFromPullRequest, pluginFromBranch, linkHead, catalogueSwitchConfirm with what
# stays after it, permissionsAsksNothingUnverified, permissionsUnverifiedSource,
# catalogueInstalledUnverified, catalogueMissing, linkOff).
UNVERIFIED = "Unverified"
FROM_THE_PULL_REQUEST = "pull request #{number} at {commit}"
FROM_THE_BRANCH = "branch {name} at {commit}"
LINK_HEAD = "Pull request #{number} at {commit}"
SWITCH_FROM_VERIFIED = ("{id} is the verified {old} from github.com/{repository}; installing {new} from "
                        "pull request #{number} at {commit} replaces it. Its windows and settings stay. Nobody verified "
                        "the code that comes: it asks before it runs, unless you allowed exactly that code before.")
SWITCH_TO_VERIFIED = ("{id} is {old} from pull request #{number} at {commit}; installing the verified {new} from "
                      "github.com/{repository} replaces it. Its windows, settings and your permission decision stay.")
ASKS_NOTHING_UNVERIFIED = "{name} asks for nothing, but its code is unverified"
INSTALLED_HERE_UNVERIFIED = "Installed here from {line}: unverified"
NOT_IN_THE_PLUGINS_FOLDER = "{id} is not in ~/.udeck/plugins"
LINK_OFF = ("The official catalogue is off, so uDeck makes no request to the official repository, nor to its forks for a "
            "link: switch it on to install from a link.")
# What Official catalogue says under it, off (English.swift: catalogueOff): the official repository alone stops, and its
# forks only as Install from a link… asks them — a fork added as a source of one's own is a source (S4-04).
CATALOGUE_OFF = ("The official catalogue is off: uDeck makes no request to the official repository, nor to its forks for "
                 "Install from a link…, and does not look for updates of what was installed from them. Sources you added are "
                 "still read; installed plugins keep running.")
NOBODY_VERIFIED = "Nobody verified this code: it comes from pull request #{number} of github.com/{repository}"
# What asks-nothing's card says (e2e/fixtures/plugin-repository/pr3/plugins/asks-nothing/run.sh),
# and where it counts its runs.
RAN = "ran {n} times"
# A pull request merged or closed (stage 3: a merged pull request becomes Verified,
# and what else becomes of one). Pull request #3 squash-merged as exactly its head is
# s1, on c1; with a maintainer's change, s2 (uptime 1.0.2); and main moved past s1 is
# m1, s2's content on s1 (e2e/fixtures/plugin-repository/parents). Each a rewrite of
# the fake's state, as GitHub's own merge is one press. NEXT is a branch other than
# the default one, into which a pull request can be merged too: nothing there is verified.
FOLLOWED = f"{UDECK_HOME}/catalogue/official/followed.json"
NEXT = "next"
# What uDeck says of it (English.swift: pluginPullRequestMergedDiffers,
# pluginPullRequestClosed, catalogueMergedDiffers, catalogueClosedUnmerged,
# windowReinstallBrings with the copy's name, catalogueAvailable).
MERGED_DIFFERS = "Pull request #{number} was merged, and the verified version differs — update"
CLOSED_UNMERGED = "Pull request #{number} was closed without being merged; the plugin keeps running"
CATALOGUE_MERGED_DIFFERS = "merged, and the verified version differs"
CATALOGUE_CLOSED = "closed without being merged"
REINSTALL_BRINGS = "Reinstall puts back {version} from branch {name} at {commit}: code nobody verified."
AVAILABLE = "{version} available"
# Following the branch or the pull request a copy came from (stage 3, R5). Pull request #3,
# or the branch fix/uptime, moves on from pr3 to p2 — uptime's script with one paragraph
# more, the same version and the same manifest — or is pushed again as p2x: p2's content
# made on c1, so that it does not continue pr3 (e2e/fixtures/plugin-repository/parents).
# What uDeck says of it (English.swift: pluginRefChangedStill, pluginRefRewritten,
# pluginBranchGone, pluginRefNotCheckedSince, catalogueUpdatesWaiting, catalogueUpdate).
CHANGED_STILL = "Changed in {line}, still {version}"
REWRITTEN = "The history of {line} was rewritten: its new head does not continue what is installed"
BRANCH_GONE = "Branch {name} no longer exists; the plugin keeps running"
NOT_CHECKED_SINCE = "{line} not checked since "
ONE_UPDATE_WAITING = "1 update is waiting"
UPDATE = "Update"
# Two buttons with the same word in the same window are as wide as each other, to the pixel or two.
SAME_WORD_PX = 2
# What the follower writes in uDeck's log of the copies it did not ask about (DeckModel+Repository.swift).
LEFT_AS_THEY_WERE = "left as they were: {ids}"
# uDeck's log of a read of the catalogue that asked nothing: fewer than the reserve left before it began.
LEFT_FOR_LATER = "the official catalogue: leftForLater"
# How many API requests an hour GitHub allows an address without a token, and how many uDeck
# keeps for what the operator presses (RateLimit.swift: reserveForTheOperator) — so that a
# read nobody asked for is left with one fewer than that once the catalogue's own question is
# answered (`_leave_the_reserve`).
HOURLY = 60
RESERVE = 10
# A branch of a fork (stage 3, R7). The fork someone/udeck-plugins — the one pull request #3 comes from — has a branch
# of its own, x, at pr3, which the official repository has none of; the link goes into plugins/uptime on it. A
# repository of its own on the same host, with a branch x at the same commit, is the control: no fork of the official
# repository, so refused once GitHub has said so. Each a key of the fake's `forks` (fake-github.py).
FORK_BRANCH = "x"
NOT_A_FORK = "someone/elsewhere"
FORKS = {FORK: {"branches": {FORK_BRANCH: "pr3"}}, NOT_A_FORK: {"fork": False, "branches": {FORK_BRANCH: "pr3"}}}
FORK_LINK = f"https://github.com/{FORK}/tree/{FORK_BRANCH}/plugins/{UPTIME}"
NOT_A_FORK_LINK = f"github.com/{NOT_A_FORK}/tree/{FORK_BRANCH}/plugins/{UPTIME}"
# What uDeck says of them (English.swift: line and of with a fork, pluginFromBranch, linkHead, linkNotAForkAddAsASource).
OF_THE_FORK = "branch {name} of {fork}"
FROM_THE_FORK = "branch {name} of {fork} at {commit}"
FORK_HEAD = "Branch {name} of {fork} at {commit}"
NOT_A_FORK_SAYS = ("github.com/{repository} is not a fork of github.com/{official}. To install from it, add it as a source "
                   "of its own.")


# --- The checks -------------------------------------------------------------------------


def check_catalogue_on_first_launch(machine, check_dir, lab):
    """On a fresh guest, with nothing pressed, uDeck reads the catalogue within a minute — and only the catalogue.

    The oracle is the fake's log. Within `CATALOGUE_SECONDS` of the launch it has
    to hold the passport and every fixture plugin's `manifest.json`, fetched from
    the raw host by commit, and nothing else from the raw host: no other file of
    any plugin, because building the catalogue downloads no plugin. Nothing is
    opened or pressed until that is judged. Then Settings → Plugins has to list
    all four fixture plugins, which is the same reading seen from the operator's
    side.

    **Red for**: a uDeck that ships with the catalogue off, or does not read it by
    itself at launch (the log stays empty for a minute), and one that fetches
    more than the manifests to build it.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        heard = _the_catalogue_read(scene, since=0, commit="c1")
        raw = [request for request in heard if request.is_raw]
        wanted = _catalogue_files(scene, "c1")
        extra = [request for request in raw if request.raw_file() is None or request.raw_file()[1] not in wanted]
        expect(
            not extra,
            f"building the catalogue, uDeck also fetched {described(extra)} — no plugin is downloaded to build "
            "a catalogue, only the passport and the manifests",
        )
        wrong_commit = [r for r in raw if r.raw_file() and r.raw_file()[0] != scene.github.commit("c1")]
        expect(not wrong_commit, f"uDeck fetched files by something other than the listed commit: {described(wrong_commit)}")
        lab.note(f"   uDeck read the catalogue by itself: {described(heard)}")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        dump = _keep_the_pane(machine, check_dir, lab, "plugins-pane.txt")
        listed = [plugin for plugin in FIXTURE_PLUGINS if _row_of(dump, plugin)]
        expect(
            listed == list(FIXTURE_PLUGINS),
            f"Settings → Plugins lists {listed} of the fixture's {list(FIXTURE_PLUGINS)}: a plugin that silently "
            "does not appear is a support question, and one that cannot be installed is still shown with its reason",
        )
    finally:
        scene.close()


def check_install_fetches_one_folder(machine, check_dir, lab):
    """**Install** fetches that plugin's files at the listed commit and nothing else, and records where it came from.

    Judged three ways. The log, from the click on: only raw requests, each under
    `plugins/uptime/` at the commit the catalogue was built from, every file of
    the folder once, and no API request at all — the listing is already cached.
    The disk: the folder in the guest hashes to the fixture's tree, and
    `installed.json` holds every field docs/plugin-repository.md lists, with the
    values this install has to give them. The screen: the installed row says
    **Verified**.

    **Red for**: an installer that fetches anything outside the plugin's folder,
    or asks the API during an install.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        record, asked = _install(scene, UPTIME)
        commit = scene.github.commit("c1")
        api = [request for request in asked if request.is_api]
        expect(not api, f"installing {UPTIME} asked the API {described(api)}; the listing was already cached, so none was needed")
        files = scene.github.files("c1", f"plugins/{UPTIME}")
        fetched = [request.raw_file() for request in asked if request.is_raw]
        outside = [f for f in fetched if f is None or f[0] != commit or f[1] not in files]
        expect(
            not outside,
            f"installing {UPTIME} fetched {outside}, which is not a file of plugins/{UPTIME} at {commit[:7]}: "
            f"uDeck downloads exactly that plugin's files at that commit",
        )
        missing = sorted(set(files) - {f[1] for f in fetched if f})
        expect(not missing, f"installing {UPTIME} never fetched {missing}, and yet an install says it is complete")

        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{UPTIME}", "hashing the installed folder")
        wanted_tree = scene.github.tree("c1", f"plugins/{UPTIME}")
        expect(
            tree == wanted_tree,
            f"the folder uDeck installed hashes to {tree}, and the fixture's plugins/{UPTIME} is {wanted_tree}",
        )
        _expect_a_whole_record(record, commit=commit, tree=wanted_tree, version="1.0.0", pinned=False, previous=None)

        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said and VERIFIED in said, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "after-the-install.txt")
        expect(mark is not None and VERIFIED in mark, f"the installed row's mark says {mark!r}, not {VERIFIED!r}")
    finally:
        scene.close()


def check_card_reaches_the_panel(machine, check_dir, lab):
    """Placed on an empty tab and allowed, `uptime`'s card appears and says it has run once.

    The whole path from a repository to a card: installed with a click, placed
    (`layout.json`, written while uDeck is not running), allowed where the
    operator allows it — the card's own consent, in the panel — and then read out
    of the panel's accessibility tree. The count is the fixture's own: it lives in
    `UDECK_CACHE_DIR` and says how many times the producer ran.

    **Red for**: a producer that is not handed its `UDECK_CACHE_DIR` — measured
    on 2026-09-29 with that variable renamed in `PollExecutor`: the card said
    `runs since install: unknown` and the check failed on it. An install that
    drops the executable bit is red here too, but earlier and for a better
    reason: the installer's own tree check refuses the folder ("The files of
    uptime do not add up…"), measured the same day.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        card = _allow_and_read_the_card(scene, UPTIME, "placed on an empty tab")
        expect(card.get(RUNS) == "1", f"{UPTIME}'s card says it has run {card.get(RUNS)!r} times, not once: {card}")
        expect(card.get(VERSION_ROW) == "1.0.0", f"{UPTIME}'s card is not 1.0.0's: {card}")
    finally:
        scene.close()


def check_add_to_a_tab(machine, check_dir, lab):
    """On a tab with a card already, **+ Plugin** puts another on it, and a right-click on a free cell puts one there.

    Until 0.8.7 only an empty tab offered a plugin, and the operator could not find how to add a second (2026-11-18).
    `uptime` installed and placed on a tab of its own (`_place`) — the one plugin of the fixture that runs, so each
    add is another window of it. The panel opened; **+ Plugin** pressed with the pointer, and Uptime in the list it
    opens in the panel: `layout.json` then holds two of its windows on the tab. Then a right-click on the free cells at the right end of the cards' row, **Add plugin** ▸ Uptime by keys
    (down, right, `u`, Return): a third window, in the column clicked — the last a 4-wide window fits in, 8 — settled
    where it fits, as every window settles; + Plugin's first gap would have been column 6.

    **Red for**: a tab with cards that offers no way to add one, a menu that adds nothing or adds elsewhere than the
    tab showing, and a right-click that puts the plugin anywhere but where it was clicked.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        tab = (_the_window(machine, UPTIME, "reading the tab uptime is on") or {}).get("tab")
        _open_the_panel(machine, "opening the panel with uptime on its tab")
        button = ui.wait_for(machine, "panel.addPlugin", "waiting for + Plugin on a tab with a card", ui.PANEL)
        machine.screenshot(check_dir, "a tab with a card and + Plugin")
        machine.click(*button.middle, "pressing + Plugin")
        item = ui.wait_for(machine, f"panel.addPlugin.{UPTIME}", "waiting for Uptime in + Plugin's list", ui.PANEL)
        machine.click(*item.middle, "choosing Uptime in + Plugin's list")
        two = _wait_for_disk(machine, lambda: len(_windows_of(_read_json(machine, LAYOUT), UPTIME)) == 2, NOTICED_SECONDS)
        windows = _windows_of(_read_json(machine, LAYOUT, "reading the tab after + Plugin"), UPTIME)
        expect(two and all(w["tab"] == tab for w in windows),
               f"after + Plugin ▸ Uptime, layout.json has {windows}: not two windows of uptime on its tab")
        machine.screenshot(check_dir, "two windows after + Plugin")
        # The free cells right of the two cards, on their row: the panel's right end, at the height of uptime's consent.
        dump = _read_the_screen(machine, "reading the panel after + Plugin", ui.PANEL)
        allow = ui.element(dump, f"consent.{UPTIME}.allow")
        corner = ui.element(dump, "panel.fullscreen")
        if allow is None or corner is None:
            raise LabError("finding a free cell", f"the panel shows no {'consent' if allow is None else 'fullscreen button'} "
                                                  f"to find the cards' row and its right end by: {dump[:300]!r}")
        # The rightmost button ends where the grid does: a little inside it is the last column.
        machine.right_click(corner.x + corner.width - 20, allow.y + allow.height // 2,
                            "right-clicking a free cell at the right end of the cards' row")
        machine.sleep(1)
        for key, what in (("down", "Add plugin"), ("right", "its list"), ("u", "Uptime"), ("return", "taking it")):
            machine.key(key, f"in the right-click's menu: {what}")
            machine.sleep(0.5)
            if key == "u":
                # The menu is AppKit's since 12-07 (SwiftUI's blinked its open list): seen open, in the panel's look.
                machine.screenshot(check_dir, "the right-click's menu with its list open")
        three = _wait_for_disk(machine, lambda: len(_windows_of(_read_json(machine, LAYOUT), UPTIME)) == 3, NOTICED_SECONDS)
        windows = _windows_of(_read_json(machine, LAYOUT, "reading the tab after the right-click"), UPTIME)
        machine.screenshot(check_dir, "three windows after the right-click")
        expect(three, f"after a right-click ▸ Add plugin ▸ Uptime, layout.json has {len(windows)} windows of uptime, not 3")
        placed = [(w.get("column"), w.get("row")) for w in windows]
        # The right end of the row has two free columns, and the window is four wide: it takes the last column it fits
        # in, 8, and settles where it fits — run 44264870082 measured (8, 3) — where + Plugin's first gap is column 6.
        expect(sum(1 for column, _ in placed if column == 8) == 1,
               f"the window added by the right-click is not in the column clicked, 8 for a 4-wide window: {placed}")
        lab.note(f"   + Plugin and a right-click put uptime on its tab again: windows at {sorted(placed)}")
    finally:
        scene.close()


def check_update_keeps_the_window(machine, check_dir, lab):
    """With `main` moved to c2, **Check now** offers 1.1.0, and **Update** keeps the window where it was.

    After the update, `layout.json` has the same window — the same id, on the same
    tab, in the same place — the card shows 1.1.0's output without asking again,
    since 1.1.0 asks for exactly what 1.0.0 asked for and the decision is carried
    to it (`GrantCarry`; `grants.json` says 1.1.0), and the record's `previous`
    holds 1.0.0. uDeck starts with **Update verified plugins by themselves** off,
    so that 1.1.0 is offered and pressed rather than put in place by itself.

    **Red for**: an update that takes the window with it, one that forgets what
    it replaced, and one after which a plugin asking for nothing new stops until
    somebody agrees again.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", updates_itself=False)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "before the update")
        before = _the_window(machine, UPTIME, "reading the window before the update")

        scene.github.tell("moving main to c2", main="c2")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _press(machine, "catalogue.checkNow", "pressing Check now")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE_1_1_0, OPERATION_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-update-offered.txt")
        expect(offer == AVAILABLE_1_1_0, f"after Check now, with main at c2, {UPTIME}'s row says {offer!r} and not {AVAILABLE_1_1_0!r}")

        record = _operate(scene, f"plugin.{UPTIME}.update", "updating uptime", lambda r: r and r.get("version") == "1.1.0")
        expect(record is not None and record.get("version") == "1.1.0", f"after Update, installed.json says {record!r}")
        previous = record.get("previous") or {}
        expect(
            previous.get("version") == "1.0.0" and previous.get("commit") == scene.github.commit("c1"),
            f"after the update, the record's previous is {previous!r}, not 1.0.0 at c1: Back to 1.0.0 would have nothing to go back to",
        )
        after = _the_window(machine, UPTIME, "reading the window after the update")
        expect(
            after == before,
            f"the update moved or replaced {UPTIME}'s window: before it was {before}, after it is {after}",
        )
        card = _the_card_without_asking(scene, UPTIME, "1.1.0", "after the update")
        expect(card.get(VERSION_ROW) == "1.1.0", f"after the update the card is not 1.1.0's: {card}")
        _expect_the_decision_for(machine, UPTIME, "1.1.0", "after the update")
    finally:
        scene.close()


def check_verified_updates_itself(machine, check_dir, lab):
    """With `main` moved to c2 while uDeck was not running, the next launch updates `uptime` to 1.1.0 with nothing pressed.

    `uptime` 1.0.0 is installed, placed and allowed; uDeck is ended, `main` moved
    to c2 — 1.1.0, asking for exactly what 1.0.0 asks — and the catalogue's
    `state.json` made `AGED_DAYS` old, as a Mac that slept through a day leaves
    it. uDeck is started and nothing is pressed. Then: the fake's log has the
    read at c2 and every file of `plugins/uptime` at c2, fetched by uDeck alone;
    the folder hashes to c2's tree; the record says 1.1.0, `previous` 1.0.0 at c1,
    and `automatic: true`; the window is the one it was; the card runs 1.1.0's
    producer without asking — `grants.json` holds the decision for 1.1.0; and
    the row says *Updated by itself on …* and still offers **Back to 1.0.0**.
    The row is read again with uDeck in Russian, for a person to read.

    The control, in the same scene: 1.0.0 chosen under **Earlier versions…** is
    pinned, and **Check now** — a read the log shows — leaves it at 1.0.0, with
    1.1.0 still offered, not one of its files fetched, and uDeck's own log
    saying it does not update itself because it is pinned.

    **Red for**: a uDeck that only ever offers updates (nothing in place after a
    minute); one that updates and then stops the plugin until somebody agrees
    again to what it already agreed to (the card asks); one that loses the
    window or `previous`; and one that updates a plugin the operator kept at an
    earlier version.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "at 1.0.0")
        before = _the_window(machine, UPTIME, "reading the window before the update")

        app.quit_app(machine, "ending uDeck before main moves")
        scene.github.tell("moving main to c2", main="c2")
        _age_the_catalogue(machine, AGED_DAYS)
        heard_from = _count(scene)
        app.launch(machine)
        machine.screenshot(check_dir, "uDeck started again, nothing pressed")
        record = None
        deadline = machine.clock() + CATALOGUE_SECONDS + OPERATION_SECONDS
        while machine.clock() < deadline:
            record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME)
            if record and record.get("version") == "1.1.0":
                break
            machine.sleep(2)
        heard = _since(scene, heard_from, "reading the fake's log")
        expect(
            record is not None and record.get("version") == "1.1.0",
            f"{CATALOGUE_SECONDS + OPERATION_SECONDS}s after a launch with main at c2 and nothing pressed, "
            f"installed.json says {record!r}: 1.1.0 asks for what 1.0.0 asks and was not put in place by itself; "
            f"uDeck asked {described(heard)}",
        )
        c1, c2 = scene.github.commit("c1"), scene.github.commit("c2")
        files = scene.github.files("c2", f"plugins/{UPTIME}")
        fetched = {r.raw_file()[1] for r in heard if r.raw_file() and r.raw_file()[0] == c2 and r.status == 200}
        missing = sorted(set(files) - fetched)
        expect(not missing, f"uDeck put 1.1.0 in place without fetching {missing} at c2: {described(heard)}")
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{UPTIME}", "hashing the folder updated by itself")
        expect(tree == scene.github.tree("c2", f"plugins/{UPTIME}"),
               f"the folder updated by itself hashes to {tree}, not c2's plugins/{UPTIME}")  # fmt: skip
        previous = record.get("previous") or {}
        expect(previous.get("version") == "1.0.0" and previous.get("commit") == c1,
               f"after the update by itself, previous is {previous!r}, not 1.0.0 at c1")  # fmt: skip
        expect(record.get("automatic") is True, f"the record of the update by itself does not say so: {record!r}")
        expect(record.get("commit") == c2 and (record.get("verification") or {}).get("status") == "verified",
               f"the record of the update by itself is not c2's, verified: {record!r}")  # fmt: skip
        after = _the_window(machine, UPTIME, "reading the window after the update by itself")
        expect(after == before, f"the update by itself moved or replaced {UPTIME}'s window: {before} → {after}")

        card = _the_card_without_asking(scene, UPTIME, "1.1.0", "after the update by itself")
        expect(card.get(VERSION_ROW) == "1.1.0", f"after the update by itself the card is not 1.1.0's: {card}")
        _expect_the_decision_for(machine, UPTIME, "1.1.0", "after the update by itself")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        said = _wait_until(machine, f"plugin.{UPTIME}.updatedByItself",
                           lambda said: bool(said) and said.startswith(UPDATED_BY_ITSELF), NOTICED_SECONDS)  # fmt: skip
        dump = _keep_the_pane(machine, check_dir, lab, "updated-by-itself.txt")
        expect(said is not None and said.startswith(UPDATED_BY_ITSELF),
               f"the row of a plugin updated by itself says {said!r}, not {UPDATED_BY_ITSELF!r}…")  # fmt: skip
        expect(ui.element(dump, f"plugin.{UPTIME}.backTo") is not None,
               "after an update by itself the row does not offer Back to 1.0.0")  # fmt: skip
        expect(ui.element(dump, f"plugin.{UPTIME}.offer") is None,
               f"after the update by itself the row still offers {ui.says(ui.element(dump, f'plugin.{UPTIME}.offer'))!r}")  # fmt: skip

        # The same row in uDeck's Russian, for a person to read.
        ru = ui.RUSSIAN
        app.quit_app(machine, "ending uDeck to switch it to Russian")
        settings = _read_json(machine, SETTINGS) or {}
        _write(machine, SETTINGS, {**settings, "language": ru.code}, "setting uDeck's language to Russian")
        app.launch(machine)
        ui.plugins_pane(machine, "opening Settings → Plugins in Russian", language=ru)
        said = _wait_until(machine, f"plugin.{UPTIME}.updatedByItself",
                           lambda said: bool(said) and said.startswith(RU_UPDATED_BY_ITSELF), NOTICED_SECONDS,
                           window=ru.settings_window)  # fmt: skip
        help_ = _wait_until(machine, "catalogue.autoUpdateHelp", lambda said: bool(said), NOTICED_SECONDS,
                            window=ru.settings_window)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "ru-updated-by-itself.txt", window=ru.settings_window)
        expect(said is not None and said.startswith(RU_UPDATED_BY_ITSELF),
               f"in Russian, the row of a plugin updated by itself says {said!r}")  # fmt: skip
        expect(help_ is not None and help_.startswith(RU_UPDATES_BY_THEMSELVES_HELP),
               f"in Russian, the switch's help says {help_!r}")  # fmt: skip

        # The control: kept at 1.0.0, it is left there by a read that offers 1.1.0.
        window = ru.settings_window
        _press(machine, f"plugin.{UPTIME}.earlier", "opening Earlier versions…", window)
        _wait_until(machine, f"plugin.{UPTIME}.history.1.0.0.install", lambda said: said is not None, OPERATION_SECONDS,
                    window=window, present=True)  # fmt: skip
        record = _operate(scene, f"plugin.{UPTIME}.history.1.0.0.install", "choosing 1.0.0",
                          lambda r: r and r.get("version") == "1.0.0", window=window)  # fmt: skip
        expect(record is not None and record.get("pinned") is True, f"1.0.0 chosen from the history is not pinned: {record!r}")
        expect(not record.get("automatic"), f"1.0.0 chosen by a press is recorded as an update by itself: {record!r}")
        looked_from = _count(scene)
        said_from = scene.log.mark("marking uDeck's log before Check now on the pinned 1.0.0")
        _press(machine, "catalogue.checkNow", "pressing Check now on the pinned 1.0.0", window)
        heard = _left_alone(scene, looked_from)
        looked = [r for r in heard if r.is_api and r.path.endswith("/commits/main") and r.status in (200, 304)]
        if not looked:
            raise LabError("pressing Check now on the pinned 1.0.0", f"uDeck did not read the catalogue: {described(heard)}")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == RU_AVAILABLE_1_1_0, NOTICED_SECONDS,
                            window=window)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "ru-pinned-left-alone.txt", window=window)
        downloads = _files_fetched(heard, UPTIME)
        expect(not downloads, f"a read with uptime pinned at 1.0.0 fetched {described(downloads)}")
        record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME) or {}
        expect(record.get("version") == "1.0.0" and record.get("pinned") is True,
               f"pinned at 1.0.0, uptime was replaced after a read: {record!r}")  # fmt: skip
        expect(offer == RU_AVAILABLE_1_1_0, f"pinned at 1.0.0, the row says {offer!r} and not {RU_AVAILABLE_1_1_0!r}")
        # And it was left there for being pinned, not for any other reason.
        _expect_uDeck_said(scene, said_from, DOES_NOT_UPDATE_ITSELF.format(id=UPTIME, reason="pinned"),
                           "after Check now on the pinned 1.0.0")  # fmt: skip
    finally:
        scene.close()


def check_permissions_change_only_offers(machine, check_dir, lab):
    """An update asking for one command more is only offered, saying so; the switch off offers every update.

    `uptime` 1.0.0 installed, placed and allowed. First the switch: **Update
    verified plugins by themselves** clicked off in Settings → Plugins
    (`settings.json` says `autoUpdateVerified: false`), `main` moved to c2 and
    **Check now** pressed — the row offers *1.1.0 available*, and for
    `LEFT_ALONE_SECONDS` no file of `plugins/uptime` but its manifest is
    fetched. Then the card's **Hold** (`hold.sh`) is pressed and left running,
    and the switch clicked on again: the next **Check now** reads the catalogue
    and, for `LEFT_ALONE_SECONDS`, leaves the plugin as it is — no file of it
    fetched, the record at 1.0.0, the action still running and not once seeing
    its folder change, and uDeck's own log saying it updates itself later for
    the action. The lab ends the action, as one that finishes ends, and within
    the minute's tick and an update (`TICK_SECONDS` + `OPERATION_SECONDS`) 1.1.0
    is in place by itself, with no read of the catalogue in between: the
    control, which shows the switch and the action were what held it. Then
    `main` moved to c3, whose 1.2.0 asks for one command more: after **Check
    now** — which the log shows reading c3's manifest — the row says *1.2.0
    available, asks for different permissions*, nothing of 1.2.0 but its
    manifest is fetched, 1.1.0 stays, and uDeck's log says why. **Update**
    pressed puts 1.2.0 in place, and its card asks for consent before it runs.

    **Red for**: an update by itself of a version asking for different
    permissions, a switch that does not hold updates back — or that holds them
    for good — an update by itself that ends a card action or swaps the folder
    under it, one that waits on an action for good, and a row that offers such
    an update without saying why it waits.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "at 1.0.0")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        _switch(machine, "catalogue.autoUpdate", False, "switching updates by themselves off")
        saved = _wait_for_disk(machine, lambda: (_read_json(machine, SETTINGS) or {}).get("autoUpdateVerified") is False,
                               config.SETTINGS_SAVE_SECONDS)  # fmt: skip
        expect(saved, f"the switch was turned off and {SETTINGS} says {(_read_json(machine, SETTINGS) or {})!r}")
        scene.github.tell("moving main to c2", main="c2")
        looked_from = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now with the switch off")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE_1_1_0, OPERATION_SECONDS)
        heard = _left_alone(scene, looked_from)
        _keep_the_pane(machine, check_dir, lab, "switched-off-only-offers.txt")
        expect(offer == AVAILABLE_1_1_0, f"with the switch off and main at c2, the row says {offer!r}, not {AVAILABLE_1_1_0!r}")
        downloads = _files_fetched(heard, UPTIME)
        expect(not downloads, f"with the switch off, uDeck fetched {described(downloads)} after Check now")
        record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME) or {}
        expect(record.get("version") == "1.0.0", f"with the switch off, uptime is {record.get('version')!r} after Check now")

        # A card action running: the update by itself waits for it, and never ends it.
        machine.ssh.run(f"rm -f {HOLD_LOG}", "clearing the action's own log")
        _hold_on_the_card(scene, "with the switch off")
        ui.plugins_pane(machine, "opening Settings → Plugins with Hold running")
        _switch(machine, "catalogue.autoUpdate", True, "switching updates by themselves on again")
        saved = _wait_for_disk(machine, lambda: (_read_json(machine, SETTINGS) or {}).get("autoUpdateVerified") is True,
                               config.SETTINGS_SAVE_SECONDS)  # fmt: skip
        expect(saved, f"the switch was turned on and {SETTINGS} says {(_read_json(machine, SETTINGS) or {})!r}")
        looked_from = _count(scene)
        said_from = scene.log.mark("marking uDeck's log before Check now with Hold running")
        _press(machine, "catalogue.checkNow", "pressing Check now with the switch on and Hold running")
        heard = _left_alone(scene, looked_from)
        looked = [r for r in heard if r.is_api and r.path.endswith("/commits/main") and r.status in (200, 304)]
        if not looked:
            raise LabError("pressing Check now with Hold running", f"uDeck did not read the catalogue: {described(heard)}")
        held = _hold_log(machine)
        _keep(check_dir, "hold-while-it-waited.log", held)
        downloads = _files_fetched(heard, UPTIME)
        expect(not downloads, f"with Hold running, uDeck fetched {described(downloads)} after Check now")
        record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME) or {}
        expect(record.get("version") == "1.0.0", f"with Hold running, uptime is {record.get('version')!r} after Check now")
        expect("changed under it" not in held, f"with Hold running, its folder was replaced under it: {held[:300]!r}")
        expect("ended" not in held and _hold_is_running(machine),
               f"an update by itself ended the card's action: {held[:300]!r}")  # fmt: skip
        _expect_uDeck_said(scene, said_from, UPDATES_ITSELF_LATER.format(id=UPTIME, wait="actionRunning"),
                           "after Check now with Hold running")  # fmt: skip

        # The action ends, and the minute's tick puts 1.1.0 in place with nothing pressed.
        heard_from = _count(scene)
        machine.ssh.run("/usr/bin/pkill -TERM -f hold.sh", "ending the action, as one that finishes ends")
        if not _wait_for_disk(machine, lambda: not _hold_is_running(machine), NOTICED_SECONDS):
            raise LabError("ending the action", f"hold.sh did not end on SIGTERM: {_hold_log(machine)!r}")
        record = None
        deadline = machine.clock() + TICK_SECONDS + OPERATION_SECONDS
        while machine.clock() < deadline:
            record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME)
            if record and record.get("version") == "1.1.0":
                break
            machine.sleep(2)
        heard = _since(scene, heard_from, "reading the fake's log after the action ended")
        held = _hold_log(machine)
        _keep(check_dir, "hold.log", held)
        expect(record is not None and record.get("version") == "1.1.0" and record.get("automatic") is True,
               f"{TICK_SECONDS + OPERATION_SECONDS}s after the action ended, uptime did not update itself to 1.1.0: "
               f"{record!r}; uDeck asked {described(heard)}")  # fmt: skip
        read = [r for r in heard if r.is_api and r.path.endswith("/commits/main")]
        expect(not read, f"the update that waited on the action came after another read, not on the tick: {described(read)}")
        expect("changed under it" not in held, f"the folder was replaced while the action ran in it: {held[:300]!r}")

        scene.github.tell("moving main to c3", main="c3")
        looked_from = _count(scene)
        said_from = scene.log.mark("marking uDeck's log before Check now with main at c3")
        _press(machine, "catalogue.checkNow", "pressing Check now with main at c3")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE_1_2_0_ASKS, OPERATION_SECONDS)
        heard = _left_alone(scene, looked_from)
        _keep_the_pane(machine, check_dir, lab, "asks-for-different-permissions.txt")
        c3 = scene.github.commit("c3")
        read = [r for r in heard if r.raw_file() == (c3, f"plugins/{UPTIME}/manifest.json") and r.status == 200]
        if not read:
            raise LabError("pressing Check now with main at c3", f"uDeck never read c3's manifest: {described(heard)}")
        expect(offer == AVAILABLE_1_2_0_ASKS, f"with main at c3, the row says {offer!r}, not {AVAILABLE_1_2_0_ASKS!r}")
        downloads = _files_fetched(heard, UPTIME)
        expect(not downloads, f"1.2.0 asks for one command more, and uDeck fetched {described(downloads)} by itself")
        record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME) or {}
        expect(record.get("version") == "1.1.0", f"1.2.0 asks for one command more, and uptime is {record.get('version')!r}")
        _expect_uDeck_said(scene, said_from, DOES_NOT_UPDATE_ITSELF.format(id=UPTIME, reason="asksDifferently"),
                           "after Check now with main at c3")  # fmt: skip

        record = _operate(scene, f"plugin.{UPTIME}.update", "updating to 1.2.0", lambda r: r and r.get("version") == "1.2.0")
        expect(record is not None and not record.get("automatic"), f"after Update, installed.json says {record!r}")
        card = _allow_and_read_the_card(scene, UPTIME, "after the update to 1.2.0", version="1.2.0")
        expect(card.get(VERSION_ROW) == "1.2.0", f"after the update to 1.2.0 the card is not 1.2.0's: {card}")
        grant = _expect_the_decision_for(machine, UPTIME, "1.2.0", "after allowing 1.2.0")
        expect(any(g.get("scope") == "uname" for g in grant.get("granted") or []),
               f"1.2.0 was allowed and its decision does not hold uname: {grant!r}")  # fmt: skip
    finally:
        scene.close()


def check_earlier_version(machine, check_dir, lab):
    """**Earlier versions…** lists 1.1.0 and 1.0.0; choosing 1.0.0 installs it, pinned, still offered 1.1.0.

    `main` is at c2 from the start, so **Install** puts 1.1.0 in place and the
    history — the commits that changed `plugins/uptime`, read from the fake — has
    two versions in it.

    Before 1.0.0 is chosen, a `.env` is put into the installed folder over SSH, as
    an operator keeps a token beside a plugin. The folder's hash does not see it,
    so the row still says **Verified** — and the copy still goes to the Trash with
    it, so **Install this version** has to say so first (Q118), and the `.env` has
    to be in the guest's Trash afterwards, not gone.

    **Red for**: an earlier version installed without being pinned, a history
    that is not read from the repository, and a replacement that sends the
    operator's file to the Trash without a word.
    """
    scene = _prepare(machine, check_dir, lab, main="c2")
    try:
        _the_catalogue_read(scene, since=0, commit="c2")
        record, _ = _install(scene, UPTIME)
        expect(record.get("version") == "1.1.0", f"Install with main at c2 put {record.get('version')!r} in place, not 1.1.0")

        before = _count(scene)
        _press(machine, f"plugin.{UPTIME}.earlier", "opening Earlier versions…")
        lines = {}
        for version in ("1.1.0", "1.0.0"):
            lines[version] = _wait_until(machine, f"plugin.{UPTIME}.history.{version}", lambda said: bool(said), OPERATION_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "earlier-versions.txt")
        expect(all(lines.values()), f"Earlier versions… lists {lines}; the history has 1.1.0 and 1.0.0")
        history = [r for r in _since(scene, before, "reading the fake's log")
                   if r.is_api and r.path.endswith("/commits") and "path=plugins%2Fuptime" in r.query.replace("/", "%2F")]
        expect(history, "Earlier versions… listed versions without asking the repository for the folder's history")

        token = _keep_a_dot_env(machine, "before choosing 1.0.0")
        _press(machine, f"plugin.{UPTIME}.history.1.0.0.install", "choosing 1.0.0")
        warning = _wait_until(machine, f"plugin.{UPTIME}.history.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-warning.txt")
        expect(
            warning is not None and TRASH_WARNING.format(id=UPTIME) in warning and "1.0.0" in warning,
            f"with a .env in {UPTIME}'s folder, Install this version said {warning!r} before replacing it; it has to "
            f"say {TRASH_WARNING.format(id=UPTIME)!r}… and name 1.0.0",
        )
        record = _operate(scene, f"plugin.{UPTIME}.history.confirm", "confirming 1.0.0",
                          lambda r: r and r.get("version") == "1.0.0")  # fmt: skip
        expect(record is not None and record.get("version") == "1.0.0", f"after choosing 1.0.0, installed.json says {record!r}")
        expect(record.get("commit") == scene.github.commit("c1"), f"1.0.0 was installed from {record.get('commit')}, not c1")
        expect(record.get("pinned") is True, f"1.0.0 chosen from the history is not pinned: {record!r}")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE_1_1_0, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "after-the-earlier-version.txt")
        expect(offer == AVAILABLE_1_1_0, f"pinned at 1.0.0, the row says {offer!r} and not {AVAILABLE_1_1_0!r}")
        _expect_it_in_the_trash(machine, token, "1.0.0 replaced it")
    finally:
        scene.close()


def check_remove_leaves_nothing(machine, check_dir, lab):
    """After **Remove**, nothing of the plugin is left; installed again, it asks again and counts from one.

    The folder, `cache/uptime`, its entries in `grants.json`, `plugin-settings.json`
    and `installed.json`, and its window. The plugin's setting value is the one
    thing the lab puts there itself — `uptime` declares no setting the panel can
    change — and it is put there while uDeck is not running, so that the removal
    has something in that file to take away. Each of the three is read before
    **Remove** is pressed: an entry that was never there proves nothing about
    the removal. Then the plugin is installed and placed again: the card asks
    for consent again, and says it has run once.

    **Red for**: a removal that leaves the cache behind (the count goes on from
    where it was), the grant (the card runs without asking), or the setting value
    (`PluginSettings.forget` doing nothing).
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME, setting_value=True)
        _allow_and_read_the_card(scene, UPTIME, "before the removal")
        for path, what in ((f"{UDECK_HOME}/cache/{UPTIME}", "its cache"),):
            if not _exists(machine, path):
                raise LabError("before the removal", f"{UPTIME} ran and there is no {path} ({what}) to remove")
        if UPTIME not in ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}):
            raise LabError("before the removal", f"{UPTIME} was allowed and {GRANTS} has no decision for it")
        # The lab wrote it and uDeck has run since, and saves this file whenever
        # a setting changes: it has to be there still for its going to mean anything.
        kept = ((_read_json(machine, PLUGIN_SETTINGS) or {}).get("values") or {}).get(UPTIME)
        if not kept:
            raise LabError("before the removal", f"the lab left a setting value for {UPTIME} and {PLUGIN_SETTINGS} has none: {kept!r}")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        _press(machine, f"plugin.{UPTIME}.remove", "pressing Remove")
        _press(machine, f"plugin.{UPTIME}.confirm", "confirming the removal")
        gone = _wait_for_disk(machine, lambda: not _exists(machine, f"{UDECK_HOME}/plugins/{UPTIME}"), OPERATION_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "after-the-removal.txt")
        expect(gone, f"after Remove, ~/.udeck/plugins/{UPTIME} is still there")
        left = []
        if _exists(machine, f"{UDECK_HOME}/cache/{UPTIME}"):
            left.append(f"cache/{UPTIME}")
        for path, key in ((GRANTS, "byPlugin"), (PLUGIN_SETTINGS, "values"), (INSTALLED, "plugins")):
            if UPTIME in ((_read_json(machine, path) or {}).get(key) or {}):
                left.append(f"{path} {key}[{UPTIME}]")
        if UPTIME in ((_read_json(machine, PLUGIN_SETTINGS) or {}).get("disabled") or []):
            left.append(f"{PLUGIN_SETTINGS} disabled")
        if _windows_of(_read_json(machine, LAYOUT), UPTIME):
            left.append("a window in layout.json")
        expect(not left, f"after Remove, {UPTIME} left {', '.join(left)} behind")

        _press(machine, f"catalogue.{UPTIME}.install", "installing it again")
        _wait_for_disk(machine, lambda: _exists(machine, f"{UDECK_HOME}/plugins/{UPTIME}/manifest.json"), OPERATION_SECONDS)
        _place(scene, UPTIME)
        card = _allow_and_read_the_card(scene, UPTIME, "installed again")
        expect(card.get(RUNS) == "1", f"installed again, {UPTIME}'s card says it has run {card.get(RUNS)!r} times, not once: {card}")
    finally:
        scene.close()


def check_refuses_what_it_cannot_run(machine, check_dir, lab):
    """`api: 2` and `minUDeck: 99.0.0` are listed with their reasons and no **Install**, and nothing but the manifest is fetched.

    **Red for**: a catalogue that offers either to be installed, and one that
    downloads more of a plugin it will not install than the manifest it read to
    say so.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        heard = _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        dump = _keep_the_pane(machine, check_dir, lab, "plugins-pane.txt")
        for plugin, reason in (
            (FUTURE_API, "is written for plugin contract api 2; this uDeck speaks api 1"),
            (FUTURE_UDECK, f"needs uDeck 99.0.0 or later; this is uDeck {VERSION[0]}"),
        ):
            said = ui.says(ui.element(dump, f"catalogue.{plugin}.state"))
            expect(reason in said, f"{plugin}'s row says {said!r}; it has to say why it cannot be installed: '…{reason}…'")
            expect(
                ui.element(dump, f"catalogue.{plugin}.install") is None,
                f"{plugin} is offered Install although it cannot run here",
            )
        # The whole run so far: nothing of theirs but the manifest, ever.
        everything = plugin_repository.uDecks(scene.github.read_log("reading the fake's log"))
        for plugin in (FUTURE_API, FUTURE_UDECK):
            theirs = [r for r in everything if r.raw_file() and r.raw_file()[1].startswith(f"plugins/{plugin}/")]
            beyond = [r for r in theirs if r.raw_file()[1] != f"plugins/{plugin}/manifest.json"]
            expect(not beyond, f"uDeck fetched {described(beyond)} of {plugin}, which it cannot run")
        lab.note(f"   uDeck read the catalogue: {described(heard)}")
    finally:
        scene.close()


def check_refuses_changed_files(machine, check_dir, lab):
    """With one file altered on the way, **Install** is refused with the "arrived different" message and leaves nothing.

    The fake answers `plugins/uptime/uptime.sh` with a line more than the listing
    says. The row has to say so; there is no `plugins/uptime` afterwards, and
    nothing in `staging/`.

    **Red for**: an installer that does not check each file against its blob id.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", alter=[f"plugins/{UPTIME}/uptime.sh"])
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _press(machine, f"catalogue.{UPTIME}.install", f"installing {UPTIME}")
        problem = _wait_until(
            machine, f"catalogue.{UPTIME}.problem", lambda said: said and ARRIVED_DIFFERENT in said, OPERATION_SECONDS
        )
        dump = _keep_the_pane(machine, check_dir, lab, "after-the-refusal.txt")
        if problem is None:
            problem = " | ".join(ui.says(row) for row in ui.controls(dump) if row.identifier.startswith(f"catalogue.{UPTIME}"))
        expect(
            ARRIVED_DIFFERENT in (problem or "") and f"plugins/{UPTIME}/uptime.sh" in (problem or ""),
            f"with plugins/{UPTIME}/uptime.sh altered on the way, the row says {problem!r}; it has to say the file "
            f"arrived different from what the repository lists",
        )
        expect(not _exists(machine, f"{UDECK_HOME}/plugins/{UPTIME}"), f"a refused install left ~/.udeck/plugins/{UPTIME}")
        staged = machine.ssh.ask(f"ls -A {UDECK_HOME}/staging 2>/dev/null || true", "looking in staging/").stdout.split()
        expect(not staged, f"a refused install left {staged} in ~/.udeck/staging")
    finally:
        scene.close()


def check_refuses_a_link(machine, check_dir, lab):
    """A plugin whose listing has a symbolic link is listed as not installable, naming the path.

    **Red for**: a catalogue that offers it.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        dump = _keep_the_pane(machine, check_dir, lab, "plugins-pane.txt")
        said = ui.says(ui.element(dump, f"catalogue.{LINKED}.state"))
        expect(
            f"plugins/{LINKED}/lib is a symbolic link" in said,
            f"{LINKED}'s row says {said!r}; it has to name plugins/{LINKED}/lib as a symbolic link",
        )
        expect(ui.element(dump, f"catalogue.{LINKED}.install") is None, f"{LINKED} is offered Install although it holds a link")
    finally:
        scene.close()


def check_limit_is_explained(machine, check_dir, lab):
    """With the limit used up, **Check now** says so and when it ends; no API request comes before the reset; an install still works.

    The fake answers every API request 403 with `remaining: 0` and a reset
    `LIMIT_SECONDS` ahead. **Check now** has to say why the list is old and when
    uDeck will look again — that reset, in the guest's own clock. A second
    **Check now**, and installing a plugin already listed — which needs the raw
    host only — then follow, and the fake is listened to until the reset: no API
    request in all that time. After the reset, **Check now** has to reach the API
    again and be answered, which is what tells a uDeck that waited from one that
    stopped asking for good.

    **Red for**: a uDeck that does not read the limit from the answer: it keeps
    asking, and says a plain refusal instead of the limit; and one that never
    asks again once the limit is over.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        now = int(machine.ssh.run("/bin/date +%s", "reading the guest's clock").stdout.strip())
        until = now + LIMIT_SECONDS
        # The reset in the lab's own clock, to listen by without asking the guest each time.
        reset_at = machine.clock() + LIMIT_SECONDS
        scene.github.tell("using the limit up", limit_until=until)
        at = machine.ssh.run(f"/bin/date -r {until} +%H:%M", "the reset in the guest's clock").stdout.strip()

        ui.plugins_pane(machine, "opening Settings → Plugins")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now")
        trouble = _wait_until(machine, "catalogue.trouble", lambda said: said and LIMIT_USED_UP in said, OPERATION_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-limit-explained.txt")
        refused = [r for r in _since(scene, before, "reading the fake's log") if r.is_api]
        if not any(r.status == 403 for r in refused):
            raise LabError("pressing Check now", f"the fake never refused uDeck, so no limit was met: {described(refused)}")
        expect(
            trouble is not None and LIMIT_USED_UP in trouble and at in trouble,
            f"with the limit used up until {at}, the catalogue says {trouble!r}; it has to say the limit is used "
            f"up and that uDeck will look again after {at}",
        )

        again = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now again")
        record, during = _install(scene, UPTIME, pane_open=True)
        expect(record.get("version") == "1.0.0", f"installing under a used-up limit put {record!r} in place")
        api = [r for r in during if r.is_api]
        expect(not api, f"installing under a used-up limit asked the API {described(api)}")

        if machine.clock() >= reset_at - 5:
            raise LabError("listening until the reset", f"Check now and the install took past the reset at {at}, so nothing was listened to")
        asked = []
        while machine.clock() < reset_at - 1 and not asked:
            machine.sleep(min(5, max(0.5, reset_at - 1 - machine.clock())))
            asked = [r for r in _since(scene, again, "listening until the reset") if r.is_api]
        expect(
            not asked,
            f"with the limit used up until {at}, uDeck asked the API before the reset: {described(asked)}",
        )
        lab.note(f"   no API request from the second Check now to the reset at {at}")

        while machine.clock() < reset_at + 2:
            machine.sleep(1)
        after = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the reset")
        answered = []
        deadline = machine.clock() + OPERATION_SECONDS
        while not answered and machine.clock() < deadline:
            machine.sleep(1)
            answered = [r for r in _since(scene, after, "reading the fake's log") if r.is_api and r.status in (200, 304)]
        _keep_the_pane(machine, check_dir, lab, "after-the-reset.txt")
        expect(
            bool(answered),
            f"after the reset at {at}, Check now did not reach the API: uDeck asked "
            f"{described(_since(scene, after, 'reading the fake log'))} — it stopped asking for good",
        )
    finally:
        scene.close()


def check_catalogue_off_means_no_network(machine, check_dir, lab):
    """Switched off and relaunched, uDeck makes no request to the fake for two minutes.

    The control comes first, on the same machine: switched on, as it ships, the
    fake heard uDeck read the catalogue at launch. Then the switch is turned off
    in Settings → Plugins, the file is read for it, **Install from a link…**
    says why it does nothing, uDeck is ended, its catalogue
    cache is taken away — so that a uDeck that ignored the switch would read the
    catalogue at launch again, rather than stay quiet because it read it a minute
    ago — and uDeck is started and listened to for `SILENCE_SECONDS`. A silence
    counts only if the fake still answers at the end of it.

    **Red for**: a switch that is not saved, **Install from a link…** that does
    not say it is off with it, and a uDeck that reads the catalogue at launch
    whatever the switch says.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        switch = ui.element(_read_the_screen(machine, "reading the switch"), "catalogue.enabled")
        if switch is None or switch.value != "1":
            raise LabError("reading the switch", f"the Official catalogue switch is {switch}, not on as it ships")
        machine.click(*switch.middle, "switching the official catalogue off")
        # Read back as `ui.press` does, through the quicker walk: a click that did
        # not land is the lab's, and the file below would be judged for nothing.
        now = _wait_until(machine, "catalogue.enabled", lambda said: said == "0", config.UI_CHANGE_SECONDS)
        if now != "0":
            raise LabError("switching the official catalogue off", f"the lab clicked {switch} and it reads {now!r}")
        saved = _wait_for_disk(machine, lambda: (_read_json(machine, SETTINGS) or {}).get("officialCatalogue") is False,
                               config.SETTINGS_SAVE_SECONDS)  # fmt: skip
        expect(saved, f"the switch was turned off and {SETTINGS} says {(_read_json(machine, SETTINGS) or {}).get('officialCatalogue')!r}")
        said = _wait_until(machine, "link.off", lambda said: said == LINK_OFF, config.UI_CHANGE_SECONDS)
        expect(said == LINK_OFF, f"with the official catalogue off, Install from a link… says {said!r} of why it does nothing")

        app.quit_app(machine, "ending uDeck")
        machine.ssh.run(f"rm -rf {UDECK_HOME}/catalogue", "taking away the catalogue uDeck read")
        before = _count(scene)
        began = machine.clock()
        app.launch(machine)
        machine.screenshot(check_dir, "uDeck running with the catalogue off")
        asked = []
        while machine.clock() - began < SILENCE_SECONDS and not asked:
            machine.sleep(5)
            asked = _since(scene, before, "listening")
        if not asked and not scene.github.answers_now("asking whether the fake is still there"):
            raise LabError("listening", "the fake no longer answers, so its silence says nothing about uDeck")
        expect(
            not asked,
            f"with the official catalogue switched off, uDeck asked {described(asked)} "
            f"{asked[0].at - scene.started_at if asked else 0:.0f}s into its run",
        )
        lab.note(f"   uDeck made no request about plugins for {SILENCE_SECONDS}s with the catalogue off")
    finally:
        scene.close()


def check_modified_locally(machine, check_dir, lab):
    """A line appended to an installed file over SSH makes the row say **Modified locally** within seconds.

    Two oracles, one after the other. uDeck noticing is read on the disk — its
    record's verification turns `modified` within `NOTICED_SECONDS`, to the
    millisecond by the file's time (0.7 to 0.9 s in R3's six runs,
    `walks.txt`) — and the row is read once that has happened. The order is
    the fix for the lab's own race, measured in R3 (.build/e2e/kept/, the runs
    of 2026-10-11): one walk of Settings → Plugins took 40 to 60 s, longer
    than the deadline, and a walk that crossed the change returned the row
    without its mark, with the old mark, or with the mark several times —
    the next walk read the truth each time (`race.txt`). R2's "mark None
    within 15 s", 2 runs of 6 while the screen and the record said Modified
    locally, was the first of those. A walk begun after the record says so
    starts after the change, and `_wait_until` judges only by a walk begun
    after its deadline.

    **Red for**: a uDeck that does not hash the folder again when it changes, or
    keeps the **Verified** mark on a folder that is no longer what was merged.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said and VERIFIED in said, NOTICED_SECONDS)
        if mark is None or VERIFIED not in mark:
            raise LabError("before the change", f"the installed row's mark is {mark!r}, not {VERIFIED!r}, before anything changed")
        changed = _guest_time_after(
            machine, f"printf '# a line the operator added\\n' >> {UDECK_HOME}/plugins/{UPTIME}/uptime.sh",
            "changing an installed file",
        )
        noticed = _wait_for_disk(machine, lambda: _status(machine, UPTIME) == "modified", NOTICED_SECONDS)
        took = _mtime_of(machine, INSTALLED) - changed
        _keep(check_dir, "noticed.txt", f"installed.json written {took:+.3f}s after the change; status {_status(machine, UPTIME)!r}\n")
        expect(noticed, f"{NOTICED_SECONDS}s after a line was added to uptime.sh, installed.json still says "
                        f"{_status(machine, UPTIME)!r}: uDeck did not hash the folder again")
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said and MODIFIED in said, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "after-the-change.txt")
        expect(
            mark is not None and MODIFIED in mark and VERIFIED not in mark,
            f"uDeck recorded uptime as modified {took:.1f}s after a line was added to uptime.sh, and its row's mark "
            f"says {mark!r}, not {MODIFIED!r}",
        )
    finally:
        scene.close()


def check_install_from_a_pull_request(machine, check_dir, lab):
    """A fork's pull request pasted as `github.com/<official>/pull/3`: only its plugins' files, through the base, and Unverified everywhere.

    Pull request #3 comes from a fork, `someone/udeck-plugins`, and uDeck reads
    it through the official repository by commit, never from the fork. The
    log, from **Look up**: one request for the pull request and one for its
    listing, then the manifests of the plugins there that differ from the
    catalogue's head — asks-nothing and uptime, not the two the head has
    alike — at the head's commit; from **Install** on uptime, every file of
    `plugins/uptime/` once, from the base's raw host at the head's commit, and
    no API request. The disk: the folder hashes to pr3's tree, and
    `installed.json` says `ref {pr, "3"}`, `unverified`, by nobody. The screen:
    the link sheet, the row — *Unverified · pull request #3 at …* — and, placed
    on a tab, the card's header saying **Unverified** and its question saying
    where the code comes from.

    **Red for**: a pull request read from the fork, a copy fetched beyond its
    folder, a pull request's copy recorded as the default branch's or as
    Verified, and a card that does not say it is unverified.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        head = scene.github.commit("pr3")
        looked, dump = _look_up(scene, PULL_LINK, "the pull request")
        said = ui.says(ui.element(dump, "link.head"))
        expect(said == LINK_HEAD.format(number=PULL, commit=head[:7]),
               f"the link sheet says {said!r} of {PULL_LINK}, not {LINK_HEAD.format(number=PULL, commit=head[:7])!r}")  # fmt: skip
        listed = sorted(row.identifier.split(".")[1] for row in ui.controls(dump) if row.identifier.endswith(".install")
                        and row.identifier.startswith("link."))  # fmt: skip
        expect(listed == [ASKS_NOTHING, UPTIME],
               f"the link sheet offers {listed} to install: pr3 differs from c1 in {ASKS_NOTHING} and {UPTIME} only")
        _expect_only(looked, head,
                     api={f"/api/repos/{config.PLUGINS_REPOSITORY}/pulls/{PULL}",
                          f"/api/repos/{config.PLUGINS_REPOSITORY}/git/trees/{head}"},
                     raw={f"plugins/{ASKS_NOTHING}/manifest.json", f"plugins/{UPTIME}/manifest.json"},
                     what="looking up the pull request")  # fmt: skip

        record, asked = _install_from_the_link(scene, UPTIME, "the pull request")
        files = scene.github.files("pr3", f"plugins/{UPTIME}")
        _expect_only(asked, head, api=set(), raw=set(files), what=f"installing {UPTIME} from the pull request",
                     every=True)
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{UPTIME}", "hashing the installed folder")
        expect(tree == scene.github.tree("pr3", f"plugins/{UPTIME}"),
               f"the folder uDeck installed hashes to {tree}, not pr3's plugins/{UPTIME}")
        _expect_an_unverified_record(record, ref={"kind": "pr", "name": PULL}, commit=head, version="1.0.1")

        _close_the_link_sheet(scene, "after installing")
        _expect_the_row_says(scene, UPTIME, FROM_THE_PULL_REQUEST.format(number=PULL, commit=head[:7]), "the row")

        _place(scene, UPTIME)
        _the_card_says_unverified(scene, UPTIME, "placed on an empty tab")
    finally:
        scene.close()


def check_install_from_a_branch(machine, check_dir, lab):
    """A branch of the official repository, linked into a plugin's folder: its head, its listing and that plugin's files — nothing else.

    The link goes into `plugins/uptime` on `fix/uptime`, a branch whose name
    holds a `/`, so the sheet lists uptime alone. The log, from **Look up**
    to the end of the install, holds the branch's head, by `refs/heads/`,
    its listing, and files of `plugins/uptime/` at that commit — and nothing
    else at all: not the default branch, not another plugin's manifest. The
    record says `ref {branch, "fix/uptime"}`, `unverified`, by nobody, and the
    row *Unverified · branch fix/uptime at …*. Then its folder is taken away
    over SSH: the catalogue row of uptime still says the copy here is the
    branch's, unverified, and that it is gone, and offers **Switch to
    verified** — on the plugin's own row too — which puts the verified copy
    where nothing is, without a warning, the branch's copy becoming
    `previous`. Before that, its window on a tab says beside **Reinstall**
    what that puts back — *Reinstall puts back 1.0.1 from branch fix/uptime
    at …: code nobody verified* — and Settings does not say *Nothing
    installed yet* above its **Missing** row.

    **Red for**: a branch read as anything but `refs/heads/<name>`, a name with
    a `/` cut at the wrong place, a branch's copy recorded as verified, a gone
    copy's catalogue row that says only that it is missing — under its
    **Verified** — with a **Reinstall** that puts the branch's code back, and a
    window that offers that code back without saying whose it is.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", branches=BRANCHES)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        head = scene.github.commit("pr3")
        looked, dump = _look_up(scene, BRANCH_LINK, "the branch")
        listed = sorted(row.identifier.split(".")[1] for row in ui.controls(dump) if row.identifier.endswith(".install")
                        and row.identifier.startswith("link."))  # fmt: skip
        expect(listed == [UPTIME], f"a link into plugins/{UPTIME} on {BRANCH} lists {listed}, not {UPTIME} alone")
        record, asked = _install_from_the_link(scene, UPTIME, "the branch")
        files = scene.github.files("pr3", f"plugins/{UPTIME}")
        _expect_only(looked + asked, head,
                     api={f"/api/repos/{config.PLUGINS_REPOSITORY}/commits/refs/heads/{BRANCH}",
                          f"/api/repos/{config.PLUGINS_REPOSITORY}/git/trees/{head}"},
                     raw=set(files), what="looking up the branch and installing from it")  # fmt: skip
        _expect_an_unverified_record(record, ref={"kind": "branch", "name": BRANCH}, commit=head, version="1.0.1")
        _close_the_link_sheet(scene, "after installing")
        _expect_the_row_says(scene, UPTIME, FROM_THE_BRANCH.format(name=BRANCH, commit=head[:7]), "the row")
        _place(scene, UPTIME)

        machine.ssh.run(f"rm -rf {UDECK_HOME}/plugins/{UPTIME}", "taking the branch's copy away")
        # uDeck reads the folder again within a second; a walk begun before that
        # would cross the change and only cost another walk (`_wait_until`).
        machine.sleep(config.SETTLE_SECONDS)
        _open_the_panel(machine, "opening the panel on the window of the gone copy")
        brings = REINSTALL_BRINGS.format(version="1.0.1", name=BRANCH, commit=head[:7])
        said = f"window.{UPTIME}.reinstallSays"
        walk, texts = _wait_for_the_card(machine, lambda found, texts: ui.says(found.get(said)) == brings, NOTICED_SECONDS)
        machine.screenshot(check_dir, "the window of the gone copy")
        _keep(check_dir, "window-of-the-gone-copy.txt", "\n".join(texts) + "\n\n" + walk)
        _put_the_panel_away(machine, "after reading the window of the gone copy")
        window = ui.says(ui.element(walk, said))
        expect(window == brings, f"the window of the branch's gone copy says {window!r} beside Reinstall, not {brings!r}")
        ui.plugins_pane(machine, "opening Settings → Plugins with the copy gone")
        gone = f"{INSTALLED_HERE_UNVERIFIED.format(line=f'branch {BRANCH}')} — {NOT_IN_THE_PLUGINS_FOLDER.format(id=UPTIME)}"
        state = _wait_until(machine, f"catalogue.{UPTIME}.state", lambda said: said == gone, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "the-folder-gone.txt")
        expect(state == gone, f"with the branch's copy gone, {UPTIME}'s catalogue row says {state!r}, not {gone!r}")
        expect(ui.element(dump, "plugins.nothingInstalled") is None and ui.element(dump, f"plugin.{UPTIME}.mark") is not None,
               "with the branch's copy gone, Settings says Nothing installed yet above its Missing row, or has no such row")
        offered = [f"{row}.{UPTIME}.switchToVerified" for row in ("catalogue", "plugin")]
        expect(all(ui.element(dump, button) is not None for button in offered),
               f"with the branch's copy gone, Switch to verified is not offered on both rows: "
               f"{[row.identifier for row in ui.controls(dump) if UPTIME in row.identifier]}")  # fmt: skip
        expect(ui.element(dump, f"catalogue.{UPTIME}.reinstall") is None,
               f"the catalogue row of {UPTIME}, the branch's copy gone, offers Reinstall")
        verified = _operate(scene, f"catalogue.{UPTIME}.switchToVerified", "Switch to verified, the folder gone",
                            lambda r: r is not None and (r.get("ref") or {}).get("kind") == "default")
        expect(verified is not None and (verified.get("verification") or {}).get("status") == "verified"
               and ((verified.get("previous") or {}).get("ref") or {}).get("kind") == "branch",
               f"Switch to verified, the branch's copy gone, left {_read_json(machine, INSTALLED)!r}: no verified copy "
               f"over the branch's record, or no warning-free install where nothing was")  # fmt: skip
    finally:
        scene.close()


def check_install_from_a_fork_branch(machine, check_dir, lab):
    """A branch of a fork of the official repository: asked of the fork — whether it is one, its head, its listing, its files — recorded as the fork's, named with it, and followed in it; a repository that is no fork is refused after one question.

    The control first: a link into `plugins/uptime` on `x` of `someone/elsewhere`,
    a repository of its own, is refused with what it is — *… is not a fork of
    …* — and the log holds that repository's description and nothing else: no
    head, no listing, no file. Then the link into `plugins/uptime` on `x` of
    `someone/udeck-plugins`, a fork: from **Look up** to the end of the
    install the log holds the fork's description, the head of its `x` by
    `refs/heads/`, its listing, and files of `plugins/uptime/` at that commit
    from the fork's raw host — nothing of the official repository at all,
    which has no branch `x`. The sheet says *Branch x of someone/udeck-plugins
    at …*; the record says `repository` the fork, `ref {branch, "x"}`,
    `unverified`, by `null`; the row **Unverified** · *branch x of
    someone/udeck-plugins at …*. The fork moves `x` on to `p2`: **Check now**
    asks the fork for `x` with the commit installed, lists `p2` there and
    compares there once, and the row says *Changed in branch x of
    someone/udeck-plugins, still 1.0.1*, with **Update** and *What changed*;
    **Update** takes every file of the folder at `p2`, once, from the fork.

    **Red for**: a fork's branch asked of the official repository, a
    repository that is no fork read past its description, a fork's copy
    recorded as the official repository's, a row that does not name the fork,
    and a fork's branch never followed or updated from anywhere else.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", forks=FORKS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        pr3, p2 = scene.github.commit("pr3"), scene.github.commit("p2")
        fork_api = f"/api/repos/{FORK}"

        heard, dump = _look_up(scene, NOT_A_FORK_LINK, "a repository that is no fork", came_to="link.refused")
        said = ui.says(ui.element(dump, "link.refused"))
        refused = NOT_A_FORK_SAYS.format(repository=NOT_A_FORK, official=config.PLUGINS_REPOSITORY)
        expect(said == refused, f"{NOT_A_FORK_LINK} is refused with {said!r}, not {refused!r}")
        expect([r.path for r in heard] == [f"/api/repos/{NOT_A_FORK}"],
               f"{NOT_A_FORK} is no fork, and uDeck asked {described(heard)}: its description, and nothing after it")
        _close_the_link_sheet(scene, "after the refusal")

        looked, dump = _look_up(scene, FORK_LINK, "the fork's branch")
        said = ui.says(ui.element(dump, "link.head"))
        head = FORK_HEAD.format(name=FORK_BRANCH, fork=FORK, commit=pr3[:7])
        expect(said == head, f"the link sheet says {said!r} of {FORK_LINK}, not {head!r}")
        listed = sorted(row.identifier.split(".")[1] for row in ui.controls(dump) if row.identifier.endswith(".install")
                        and row.identifier.startswith("link."))  # fmt: skip
        expect(listed == [UPTIME], f"a link into plugins/{UPTIME} on {FORK_BRANCH} of {FORK} lists {listed}, not {UPTIME} alone")
        record, asked = _install_from_the_link(scene, UPTIME, "the fork's branch")
        files = scene.github.files("pr3", f"plugins/{UPTIME}")
        _expect_only(looked + asked, pr3,
                     api={fork_api, f"{fork_api}/commits/refs/heads/{FORK_BRANCH}", f"{fork_api}/git/trees/{pr3}"},
                     raw=set(files), what="looking up the fork's branch and installing from it", repository=FORK)
        _expect_only(asked, pr3, api=set(), raw=set(files), what=f"installing {UPTIME} from the fork's branch", every=True,
                     repository=FORK)
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{UPTIME}", "hashing the installed folder")
        expect(tree == scene.github.tree("pr3", f"plugins/{UPTIME}"),
               f"the folder uDeck installed hashes to {tree}, not pr3's plugins/{UPTIME}")
        _expect_an_unverified_record(record, ref={"kind": "branch", "name": FORK_BRANCH}, commit=pr3, version="1.0.1",
                                     repository=FORK)
        _close_the_link_sheet(scene, "after installing")
        _expect_the_row_says(scene, UPTIME, FROM_THE_FORK.format(name=FORK_BRANCH, fork=FORK, commit=pr3[:7]), "the row")

        scene.github.tell("moving the fork's branch on to p2", forks={**FORKS, FORK: {"branches": {FORK_BRANCH: "p2"}}})
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the fork's branch moved on")
        changed = CHANGED_STILL.format(line=OF_THE_FORK.format(name=FORK_BRANCH, fork=FORK), version="1.0.1")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == changed, CATALOGUE_SECONDS)
        heard = _since(scene, before)
        dump = _keep_the_pane(machine, check_dir, lab, "offered-along-the-fork.txt")
        expect(offer == changed, f"the fork's branch moved on to p2, and uptime's row says {offer!r}, not {changed!r}; "
                                 f"uDeck asked {described(heard)}")
        asked = [r for r in heard if r.is_api and r.path.startswith(fork_api + "/")]
        expect([r.path for r in asked] == [f"{fork_api}/commits/refs/heads/{FORK_BRANCH}", f"{fork_api}/git/trees/{p2}",
                                          f"{fork_api}/compare/{pr3}...{p2}"]
               and asked[0].status == 200 and asked[0].if_none_match == f'"{pr3}"',
               f"the fork's branch moved on, and uDeck asked the fork {described(asked)}: not its head with the commit "
               f"installed, p2's listing and one comparison")  # fmt: skip
        official = f"/api/repos/{config.PLUGINS_REPOSITORY}/"
        astray = [r for r in heard if r.is_api and r.path.startswith(official)
                  and (f"refs/heads/{FORK_BRANCH}" in r.path or "/compare/" in r.path or p2 in r.path)]  # fmt: skip
        expect(not astray, f"the fork's branch was asked of the official repository: {described(astray)}")
        expect(ui.element(dump, f"plugin.{UPTIME}.update") is not None and ui.element(dump, f"plugin.{UPTIME}.whatChanged") is not None,
               "the row offers the fork's head without Update and What changed")

        before = _count(scene)
        updated = _operate(scene, f"plugin.{UPTIME}.update", "Update along the fork's branch",
                           lambda r: r is not None and r.get("commit") == p2)
        asked = _since(scene, before)
        expect(updated is not None, f"Update along the fork's branch left {_read_json(machine, INSTALLED)!r}; uDeck asked "
                                    f"{described(asked)}")  # fmt: skip
        _expect_an_unverified_record(updated, ref={"kind": "branch", "name": FORK_BRANCH}, commit=p2, version="1.0.1",
                                     repository=FORK)
        _expect_only(asked, p2, api=set(), raw=set(scene.github.files("p2", f"plugins/{UPTIME}")),
                     what="updating along the fork's branch", every=True, repository=FORK)
        _expect_the_row_says(scene, UPTIME, FROM_THE_FORK.format(name=FORK_BRANCH, fork=FORK, commit=p2[:7]), "updated")
    finally:
        scene.close()


def check_unverified_asks_even_for_nothing(machine, check_dir, lab):
    """The pull request's plugin that asks for nothing does not run until **Allow**, which is held to its tree; a line added asks again.

    asks-nothing, installed from pull request #3 and placed on a tab, asks on
    its card — *Asks nothing asks for nothing, but its code is unverified*,
    with where the code comes from — and its count of runs, kept in uDeck's
    cache of it, is not there: it has not run. **Allow** runs it, and
    `grants.json` holds the decision for its version and for the tree its
    folder hashes to. A line appended to `run.sh` over SSH is new content:
    the card asks again, and **Decline** on it switches it off — a decision
    with nothing in it would let it run (`plugin-settings.json`) — and its
    count of runs, read with the panel away before the edit, is what it was:
    the edited code never ran on the decision made for the code before it.
    Switched on again in Settings, its card asks the same —
    *Asks nothing asks for nothing, but its code is unverified*; **Decline**
    there switches it off as the card's does, the count still what it was.
    Switched on once more, the row asks again; **Allow** there records the
    decision for the edited tree, and it runs.

    **Red for**: a gate that lets code nobody verified run because it asks
    for nothing, a decision not held to the tree, an edit that runs on the
    decision made before it, and **Allow** or **Decline** in Settings that do
    not do what they do on the card.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _look_up(scene, PULL_LINK, "the pull request")
        record, _ = _install_from_the_link(scene, ASKS_NOTHING, "the pull request")
        _expect_an_unverified_record(record, ref={"kind": "pr", "name": PULL}, commit=scene.github.commit("pr3"),
                                     version="1.0.0", plugin=ASKS_NOTHING)
        _place(scene, ASKS_NOTHING)
        runs = f"{UDECK_HOME}/cache/{ASKS_NOTHING}/runs"

        found, texts = _the_card_asks(scene, ASKS_NOTHING, "before anything was allowed")
        question = ASKS_NOTHING_UNVERIFIED.format(name=ASKS_NOTHING_NAME)
        expect(any(question in text for text in texts), f"{ASKS_NOTHING}'s card does not say {question!r}: {texts}")
        source = ui.says(found.get(f"consent.{ASKS_NOTHING}.source"))
        expect(NOBODY_VERIFIED.format(number=PULL, repository=config.PLUGINS_REPOSITORY) in source,
               f"{ASKS_NOTHING}'s card says {source!r} of where its code comes from")
        expect(not _exists(machine, runs), f"{ASKS_NOTHING} has run before anybody allowed it: {runs} is there")

        machine.click(*found[f"consent.{ASKS_NOTHING}.allow"].middle, f"allowing {ASKS_NOTHING}")
        ran = _wait_for_disk(machine, lambda: _exists(machine, runs), CARD_SECONDS)
        expect(ran, f"{ASKS_NOTHING} was allowed and did not run within {CARD_SECONDS}s")
        tree = scene.github.tree("pr3", f"plugins/{ASKS_NOTHING}")
        grant = ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(ASKS_NOTHING) or {}
        expect(grant.get("decidedForTree") == tree and grant.get("decidedForVersion") == "1.0.0",
               f"after Allow, {GRANTS} holds {grant!r} for {ASKS_NOTHING}: the decision is held to its version "
               f"and to the tree it was made for, {tree}")
        _, texts = _wait_for_the_card(machine, lambda found, texts: any(RAN.format(n=1) in t for t in texts), CARD_SECONDS)
        machine.screenshot(scene.check_dir, f"{ASKS_NOTHING} allowed")
        expect(any(RAN.format(n=1) in t for t in texts), f"after Allow, {ASKS_NOTHING}'s card says {texts}")
        _put_the_panel_away(machine, "after Allow")
        # With the panel away nothing runs (the switch to keep plugins running
        # is off, as it ships), so this is the count the edited code must not move.
        counted = _count_of_runs(machine, runs)
        expect(counted is not None and counted >= 1, f"after Allow, {runs} says {counted!r}, not a count of its runs")

        machine.ssh.run(f"printf '# a line the operator added\\n' >> {UDECK_HOME}/plugins/{ASKS_NOTHING}/run.sh",
                        "changing the plugin's code")
        found, _ = _the_card_asks(scene, ASKS_NOTHING, "after a line was added")
        machine.click(*found[f"consent.{ASKS_NOTHING}.decline"].middle, f"declining {ASKS_NOTHING} on its card")
        off = _wait_for_disk(machine, lambda: ASKS_NOTHING in (((_read_json(machine, PLUGIN_SETTINGS) or {}).get("disabled")) or []),
                             NOTICED_SECONDS)  # fmt: skip
        expect(off, f"Decline on the card of {ASKS_NOTHING}, which asks for nothing, left it switched on: "
                    f"{_read_json(machine, PLUGIN_SETTINGS)!r}")
        after = _count_of_runs(machine, runs)
        expect(after == counted, f"{ASKS_NOTHING}'s code was changed and nobody allowed it again, and it ran: its count went "
                                 f"from {counted} to {after!r} between the edit and Decline on the card")
        _put_the_panel_away(machine, "after Decline on the card")

        # The same question in Settings, on its card — and its Decline and Allow.
        ui.plugins_pane(machine, "opening Settings → Plugins after the edit")
        _switch(machine, f"plugin.{ASKS_NOTHING}.enabled", True, f"switching {ASKS_NOTHING} on in Settings")
        asks = _wait_until(machine, f"plugin.{ASKS_NOTHING}.asksNothing", lambda said: said == question, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "settings-asks-after-the-edit.txt")
        expect(asks == question, f"after the edit, {ASKS_NOTHING}'s row in Settings says {asks!r}, not {question!r}")
        _press(machine, f"plugin.{ASKS_NOTHING}.decline", f"declining {ASKS_NOTHING} in Settings")
        off = _wait_for_disk(machine, lambda: ASKS_NOTHING in (((_read_json(machine, PLUGIN_SETTINGS) or {}).get("disabled")) or []),
                             NOTICED_SECONDS)  # fmt: skip
        expect(off, f"Decline in Settings of {ASKS_NOTHING}, which asks for nothing, left it switched on: "
                    f"{_read_json(machine, PLUGIN_SETTINGS)!r}")
        after = _count_of_runs(machine, runs)
        expect(after == counted, f"{ASKS_NOTHING}'s code was changed and nobody allowed it again, and it ran: its count went "
                                 f"from {counted} to {after!r} between the edit and Decline in Settings")

        _switch(machine, f"plugin.{ASKS_NOTHING}.enabled", True, f"switching {ASKS_NOTHING} on again")
        asks = _wait_until(machine, f"plugin.{ASKS_NOTHING}.asksNothing", lambda said: said == question, NOTICED_SECONDS)
        expect(asks == question, f"switched on again, {ASKS_NOTHING}'s row in Settings says {asks!r}, not {question!r}")
        _press(machine, f"plugin.{ASKS_NOTHING}.allow", f"allowing {ASKS_NOTHING} in Settings")
        edited = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{ASKS_NOTHING}", "hashing the edited folder")
        held = _wait_for_disk(machine, lambda: (((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(ASKS_NOTHING)
                                                or {}).get("decidedForTree") == edited, NOTICED_SECONDS)  # fmt: skip
        grant = ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(ASKS_NOTHING) or {}
        expect(held and grant.get("decidedForVersion") == "1.0.0",
               f"after Allow in Settings, {GRANTS} holds {grant!r}: the decision for the edited tree, {edited}")
        ran = _wait_for_disk(machine, lambda: (_count_of_runs(machine, runs) or 0) > counted, CARD_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "settings-allowed.txt")
        expect(ran, f"allowed in Settings, {ASKS_NOTHING} did not run within {CARD_SECONDS}s: its count is "
                    f"{_count_of_runs(machine, runs)!r}, as it was before, {counted}")
    finally:
        scene.close()


def check_switch_to_verified_names_both(machine, check_dir, lab):
    """A pull request's copy over the verified one, and back with **Switch to verified**: each warning names both, nothing changes until it is confirmed.

    The verified uptime 1.0.0 is installed from the catalogue, placed with a
    setting value, and allowed. **Install** on uptime listed from pull request
    #3 warns first — *uptime is the verified 1.0.0 from github.com/…;
    installing 1.0.1 from pull request #3 at … replaces it* — and while the
    warning is up the folder and the record are what they were. Confirmed, the
    record is the pull request's and its `previous` the verified copy.
    **Switch to verified 1.0.0** on its row warns the other way round, and
    again nothing changes until it is confirmed. Then the row says
    **Verified**, the record is the default branch's at c1, the window is the
    one it was, the setting value is kept, and the card runs 1.0.0 without
    asking — the decision made for that version holds again.

    **Red for**: a switch of source made without a word, or with a warning
    that names one copy only, a button that acts before it is confirmed, and a
    switch that loses the window, the settings or the decision.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME, setting_value=True)
        _allow_and_read_the_card(scene, UPTIME, "the verified copy")
        window = _the_window(machine, UPTIME, "reading the window before the switches")
        values = ((_read_json(machine, PLUGIN_SETTINGS) or {}).get("values") or {}).get(UPTIME)
        head = scene.github.commit("pr3")
        c1 = scene.github.commit("c1")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        _look_up(scene, PULL_LINK, "the pull request")
        _expect_a_warning_that_changes_nothing(
            scene, f"link.{UPTIME}", "Install on the pull request's uptime",
            SWITCH_FROM_VERIFIED.format(id=UPTIME, old="1.0.0", repository=config.PLUGINS_REPOSITORY, new="1.0.1",
                                        number=PULL, commit=head[:7]),
            tree=scene.github.tree("c1", f"plugins/{UPTIME}"))  # fmt: skip
        record = _operate(scene, f"link.{UPTIME}.confirm", "confirming the switch to the pull request",
                          lambda r: r is not None and (r.get("ref") or {}).get("kind") == "pr")
        expect(record is not None, f"the switch to the pull request was confirmed and installed.json says {_read_json(machine, INSTALLED)!r}")
        previous = record.get("previous") or {}
        expect(previous.get("commit") == c1 and (previous.get("ref") or {}).get("kind") == "default"
               and previous.get("version") == "1.0.0",
               f"after the switch, the record's previous is {previous!r}, not the verified 1.0.0 at c1")  # fmt: skip
        _close_the_link_sheet(scene, "after the switch")
        _keep_the_pane(machine, check_dir, lab, "the-pull-requests-copy.txt")

        _expect_a_warning_that_changes_nothing(
            scene, f"plugin.{UPTIME}", "Switch to verified",
            SWITCH_TO_VERIFIED.format(id=UPTIME, old="1.0.1", number=PULL, commit=head[:7], new="1.0.0",
                                      repository=config.PLUGINS_REPOSITORY),
            tree=scene.github.tree("pr3", f"plugins/{UPTIME}"), button=f"plugin.{UPTIME}.switchToVerified")  # fmt: skip
        record = _operate(scene, f"plugin.{UPTIME}.confirm", "confirming Switch to verified",
                          lambda r: r is not None and (r.get("ref") or {}).get("kind") == "default")
        expect(record is not None and record.get("commit") == c1
               and (record.get("verification") or {}).get("status") == "verified",
               f"after Switch to verified, installed.json says {record!r}")  # fmt: skip
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said == VERIFIED, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "verified-again.txt")
        expect(mark == VERIFIED, f"after Switch to verified, the row's mark says {mark!r}")
        expect(_the_window(machine, UPTIME, "reading the window after the switches") == window,
               f"the switches moved or replaced {UPTIME}'s window")
        kept = ((_read_json(machine, PLUGIN_SETTINGS) or {}).get("values") or {}).get(UPTIME)
        expect(kept == values and values, f"the switches lost {UPTIME}'s setting values: {values!r} before, {kept!r} after")
        _the_card_without_asking(scene, UPTIME, "1.0.0", "verified again")
    finally:
        scene.close()


def check_back_from_a_pull_request_updates_itself(machine, check_dir, lab):
    """**Back to** the verified copy from a pull request's copy puts it back unpinned, and it goes on updating itself.

    The verified uptime 1.0.0 is installed, placed and allowed; uptime from
    pull request #3 is installed over it, warned of and confirmed. **Back to
    1.0.0** on the pull request's row — another line of history — warns, and
    once confirmed `installed.json` says the default branch's 1.0.0 at c1,
    Verified, and `pinned: false`: the copy comes back as it was. Then, as in
    `plugins.verified-updates-itself`, uDeck is ended, `main` moved to c2 and
    the catalogue made two days old, and the launch puts 1.1.0 in place with
    nothing pressed — `automatic: true`.

    **Red for**: a verified copy that a tried pull request leaves pinned, and so
    never updates itself again; and a Back to that puts the copy back as
    anything but the verified copy it was.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "the verified copy")
        head = scene.github.commit("pr3")
        c1, c2 = scene.github.commit("c1"), scene.github.commit("c2")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        _look_up(scene, PULL_LINK, "the pull request")
        _press(machine, f"link.{UPTIME}.install", "pressing Install on the pull request's uptime")
        _wait_until(machine, f"link.{UPTIME}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        record = _operate(scene, f"link.{UPTIME}.confirm", "confirming the switch to the pull request",
                          lambda r: r is not None and (r.get("ref") or {}).get("kind") == "pr" and r.get("commit") == head)
        expect(record is not None, f"the switch to the pull request was confirmed and installed.json says {_read_json(machine, INSTALLED)!r}")
        _close_the_link_sheet(scene, "after the switch")

        _press(machine, f"plugin.{UPTIME}.backTo", "pressing Back to 1.0.0 on the pull request's copy")
        warning = _wait_until(machine, f"plugin.{UPTIME}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "back-to-the-verified-copy.txt")
        expect(warning is not None, "Back to the verified copy, from another line of history, did not warn first")
        record = _operate(scene, f"plugin.{UPTIME}.confirm", "confirming Back to 1.0.0",
                          lambda r: r is not None and (r.get("ref") or {}).get("kind") == "default" and r.get("commit") == c1)
        expect(record is not None and (record.get("verification") or {}).get("status") == "verified",
               f"Back to 1.0.0 was confirmed and installed.json says {record!r}: the verified 1.0.0 at c1")  # fmt: skip
        expect(record is not None and record.get("pinned") is False,
               f"Back to the verified copy from the pull request's left it pinned: {record!r}")  # fmt: skip

        app.quit_app(machine, "ending uDeck before main moves")
        scene.github.tell("moving main to c2", main="c2")
        _age_the_catalogue(machine, AGED_DAYS)
        heard_from = _count(scene)
        app.launch(machine)
        record = None
        deadline = machine.clock() + CATALOGUE_SECONDS + OPERATION_SECONDS
        while machine.clock() < deadline:
            record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(UPTIME)
            if record and record.get("version") == "1.1.0":
                break
            machine.sleep(2)
        expect(record is not None and record.get("version") == "1.1.0" and record.get("automatic") is True
               and record.get("commit") == c2,
               f"{CATALOGUE_SECONDS + OPERATION_SECONDS}s after a launch with main at c2, the verified copy put back from "
               f"the pull request's is {record!r}, not updated by itself to 1.1.0; uDeck asked "
               f"{described(_since(scene, heard_from))}")  # fmt: skip
    finally:
        scene.close()


def check_a_merged_pull_request_becomes_verified(machine, check_dir, lab):
    """Pull request #3 squash-merged as exactly its head: **Check now**, and its copy is **Verified** — nothing downloaded, nothing swapped, nothing asked.

    uptime installed from pull request #3, placed and allowed, runs as 1.0.1;
    what **Look up** heard of the pull request — open, at pr3 — is in
    `followed.json` from the install on, and GitHub was asked about it once,
    by **Look up**. The fake then merges it the way GitHub squash-merges: `main` moves to s1,
    a new commit on c1 whose every plugin folder has pr3's tree, and the pull
    request is closed and merged as s1. After **Check now**: `installed.json`
    says the default branch's `main` at s1, Verified by the official source,
    the tree and version it had; the row says **Verified**; the folder is the
    very one that was there, every file's inode and time unchanged; the log
    holds no file of uptime and no question about the pull request — the head
    having its tree is the whole proof — and what uDeck had heard of the pull
    request is gone; the window is the one it was, the decision is as it was,
    and the card runs 1.0.1 without asking and without **Unverified** in its
    header.

    **Red for**: a merged copy left Unverified, adopted by downloading it again
    or by swapping its folder, a question asked again about code that did not
    change, and a merge that costs a request when the head says it all.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        head = scene.github.commit("pr3")
        _look_up(scene, PULL_LINK, "the pull request")
        record, _ = _install_from_the_link(scene, UPTIME, "the pull request")
        _expect_an_unverified_record(record, ref={"kind": "pr", "name": PULL}, commit=head, version="1.0.1")
        _close_the_link_sheet(scene, "after installing")
        _place(scene, UPTIME)
        _the_card_says_unverified(scene, UPTIME, "the pull request's copy")
        window = _the_window(machine, UPTIME, "reading the window before the merge")
        grant = _expect_the_decision_for(machine, UPTIME, "1.0.1", "before the merge")
        folder = _identity(machine, UPTIME, "before the merge")
        # What Look up heard, kept at install: the only question about the pull request so far is Look up's.
        _wait_for_disk(machine, lambda: _followed(machine, UPTIME) is not None, NOTICED_SECONDS)
        seeded = _followed(machine, UPTIME) or {}
        asked = [r for r in _since(scene, 0) if r.is_api and r.path == f"/api/repos/{config.PLUGINS_REPOSITORY}/pulls/{PULL}"]
        expect((seeded.get("number"), seeded.get("state"), seeded.get("merged"), seeded.get("head")) == (int(PULL), "open", False, head)
               and len(asked) == 1,
               f"what Look up heard of pull request #3 was not kept at install: {FOLLOWED} holds {_read_json(machine, FOLLOWED)!r}, "
               f"and uDeck asked about the pull request {len(asked)} times")  # fmt: skip

        _merge(scene, "s1", "squash-merging pull request #3 as exactly its head")
        ui.plugins_pane(machine, "opening Settings → Plugins after the merge")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the merge")
        adopted = _wait_for_disk(machine, lambda: ((_record(machine, UPTIME) or {}).get("ref") or {}).get("kind") == "default",
                                 OPERATION_SECONDS)  # fmt: skip
        heard = _since(scene, before)
        record = _record(machine, UPTIME) or {}
        expect(adopted, f"pull request #3 was merged as exactly uptime's copy, and after Check now installed.json still says "
                        f"{record!r}: the copy was not recorded as what was merged")
        s1 = scene.github.commit("s1")
        _expect_a_whole_record(record, commit=s1, tree=scene.github.tree("pr3", f"plugins/{UPTIME}"), version="1.0.1",
                               pinned=False, previous=None)
        expect(not _files_fetched(heard, UPTIME), f"the merged copy was adopted by fetching {described(_files_fetched(heard, UPTIME))}")
        asked = [r for r in heard if r.is_api and "/pulls/" in r.path]
        expect(not asked, f"the head has uptime's tree, and uDeck still asked {described(asked)}")
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said == VERIFIED, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "verified-by-the-merge.txt")
        expect(mark == VERIFIED, f"uptime's copy is what was merged, and its row says {mark!r}")
        expect(_identity(machine, UPTIME, "after the merge") == folder,
               "adopting the merged copy replaced its folder or a file in it: an inode or a time changed")
        expect(UPTIME not in ((_read_json(machine, FOLLOWED) or {}).get("pulls") or {}),
               f"uptime is the default branch's now, and {FOLLOWED} still follows its pull request: {_read_json(machine, FOLLOWED)!r}")
        expect(_the_window(machine, UPTIME, "reading the window after the merge") == window, "the merge moved or replaced uptime's window")
        expect(_expect_the_decision_for(machine, UPTIME, "1.0.1", "after the merge") == grant,
               "adopting the merged copy changed the permission decision")
        _the_card_without_asking(scene, UPTIME, "1.0.1", "verified by the merge")
        _the_card_header_says_nothing(scene, UPTIME, "verified by the merge")
    finally:
        scene.close()


def check_merged_with_changes_offers_the_verified(machine, check_dir, lab):
    """Pull request #3 merged with a maintainer's change: the row says *the verified version differs — update*, and **Update** makes it Verified.

    uptime 1.0.1 installed from pull request #3; the fake then squash-merges
    it as s2, where a maintainer made uptime 1.0.2 — the head and the commit it
    was merged as have another tree than the copy. After **Check now**: the
    log holds the question about pull request #3, and no file of uptime; the
    copy is as it was, the pull request's, Unverified; its row says *Pull
    request #3 was merged, and the verified version differs — update* with
    **Update**, the catalogue row of uptime that it was merged, and Settings
    counts one update waiting. **Update** first names both copies — the pull
    request's going, the verified 1.0.2 coming — and changes nothing until it
    is confirmed; then the record is `main`'s at s2, Verified, 1.0.2, with the
    pull request's copy as `previous`.

    **Red for**: a merge with changes made by itself — what comes is not what
    was allowed — or adopted as if it were the copy, an offer nobody can see,
    and one press called two names — the catalogue row's button says
    **Update**, as the plugin's row does.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        head = scene.github.commit("pr3")
        _look_up(scene, PULL_LINK, "the pull request")
        installed, _ = _install_from_the_link(scene, UPTIME, "the pull request")
        _close_the_link_sheet(scene, "after installing")

        _merge(scene, "s2", "squash-merging pull request #3 with uptime made 1.0.2")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the merge")
        said = _wait_until(machine, f"plugin.{UPTIME}.pullRequest", lambda said: said == MERGED_DIFFERS.format(number=PULL),
                           CATALOGUE_SECONDS)  # fmt: skip
        heard = _since(scene, before)
        dump = _keep_the_pane(machine, check_dir, lab, "merged-with-changes.txt")
        expect(said == MERGED_DIFFERS.format(number=PULL),
               f"pull request #3 was merged as something else, and uptime's row says {said!r}; uDeck asked {described(heard)}")
        asked = [r for r in heard if r.is_api and r.path == f"/api/repos/{config.PLUGINS_REPOSITORY}/pulls/{PULL}"]
        expect(len(asked) == 1, f"after Check now uDeck asked about pull request #3 {len(asked)} times: {described(heard)}")
        expect(not _files_fetched(heard, UPTIME), f"the merge with changes fetched {described(_files_fetched(heard, UPTIME))} by itself")
        expect(_the_copy(_record(machine, UPTIME)) == _the_copy(installed) and _status(machine, UPTIME) == "unverified",
               f"the merge with changes changed the copy's record: {_record(machine, UPTIME)!r}")
        state = ui.says(ui.element(dump, f"catalogue.{UPTIME}.state"))
        wanted = f"{INSTALLED_HERE_UNVERIFIED.format(line=f'pull request #{PULL}')} — {CATALOGUE_MERGED_DIFFERS}"
        expect(state == wanted, f"uptime's catalogue row says {state!r}, not {wanted!r}")
        waiting = ui.says(ui.element(dump, "catalogue.updateAll"))
        expect(waiting == "1 update is waiting", f"Settings says {waiting!r} of the updates waiting, not that one is")
        expect(ui.element(dump, f"plugin.{UPTIME}.update") is not None, "the row says to update, and offers no Update")
        # One press, one name: the catalogue row's button for the verified copy says what the plugin's row's says,
        # **Update**. The walk reads no button's words — a SwiftUI button lists neither AXTitle nor AXDescription,
        # and the helper reads what System Events reads (e2e/guest/ax.swift) — so the word is told by the button's
        # width, which is the plugin row's Update's: *Switch to verified 1.0.2* is more than twice as wide (69
        # against 159 to 161 px, run 38318972153). A screenshot of the row is kept for a person to read.
        button = ui.element(dump, f"catalogue.{UPTIME}.switchToVerified")
        update = ui.element(dump, f"plugin.{UPTIME}.update")
        expect(button is not None and update is not None and abs(button.width - update.width) <= SAME_WORD_PX,
               f"the plugin's row says to update, and the catalogue row's button for the same press is "
               f"{button.width if button else 'not there'} px wide against the {update.width if update else '?'} px of "
               f"{UPDATE}: not the same word")  # fmt: skip
        _show_the_catalogue_row(scene, f"catalogue.{UPTIME}.switchToVerified", "the catalogue row merged with changes")

        _expect_a_warning_that_changes_nothing(
            scene, f"plugin.{UPTIME}", "Update to the verified version",
            SWITCH_TO_VERIFIED.format(id=UPTIME, old="1.0.1", number=PULL, commit=head[:7], new="1.0.2",
                                      repository=config.PLUGINS_REPOSITORY),
            tree=scene.github.tree("pr3", f"plugins/{UPTIME}"), button=f"plugin.{UPTIME}.update")  # fmt: skip
        record = _operate(scene, f"plugin.{UPTIME}.confirm", "confirming the update to the verified version",
                          lambda r: r is not None and (r.get("ref") or {}).get("kind") == "default")
        s2 = scene.github.commit("s2")
        expect(record is not None, f"the update to the verified version was confirmed, and installed.json says {_read_json(machine, INSTALLED)!r}")
        previous = record.get("previous") or {}
        _expect_a_whole_record(record, commit=s2, tree=scene.github.tree("s2", f"plugins/{UPTIME}"), version="1.0.2",
                               pinned=False, previous=previous)
        expect((previous.get("ref") or {}) == {"kind": "pr", "name": PULL} and previous.get("commit") == head,
               f"after the update, previous is {previous!r}, not pull request #3's copy")
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said == VERIFIED, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-verified-version.txt")
        expect(mark == VERIFIED, f"after the update to the verified version, the row's mark says {mark!r}")
    finally:
        scene.close()


def check_merged_then_moved_on_becomes_verified(machine, check_dir, lab):
    """Pull request #3 merged as exactly its head, and `main` moved past it: the copy is recorded at the commit it was merged as, and the head's version offered.

    uptime 1.0.1 installed from pull request #3, uDeck started with **Update
    verified plugins by themselves** off. The fake squash-merges it as s1 and
    moves `main` on to m1, where uptime is 1.0.2: the head has another tree,
    the commit the pull request was merged as has the copy's. After **Check
    now** the log holds the question about pull request #3 and the listing of
    s1, and no file of uptime; `installed.json` says `main` at s1, Verified,
    1.0.1, the tree it had; the row says **Verified** and *1.0.2 available* —
    the update the head has, as for any verified copy — and what uDeck had
    heard of the pull request is gone. Then **Update verified plugins by
    themselves** is clicked on, and after the next **Check now** the copy
    updates itself to m1's 1.0.2, with nothing pressed for it, the copy
    recorded at s1 as its `previous`.

    **Red for**: a merge missed because the default branch moved before uDeck
    looked, a copy recorded at a commit that does not have it, and an adopted
    copy that does not go on as any verified copy does.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", updates_itself=False, pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _look_up(scene, PULL_LINK, "the pull request")
        _install_from_the_link(scene, UPTIME, "the pull request")
        _close_the_link_sheet(scene, "after installing")
        folder = _identity(machine, UPTIME, "before the merge")

        _merge(scene, "s1", "squash-merging pull request #3 as exactly its head, and main moving on to m1", main="m1")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the merge")
        adopted = _wait_for_disk(machine, lambda: ((_record(machine, UPTIME) or {}).get("ref") or {}).get("kind") == "default",
                                 CATALOGUE_SECONDS)  # fmt: skip
        heard = _since(scene, before)
        record = _record(machine, UPTIME) or {}
        expect(adopted, f"pull request #3 was merged as exactly uptime's copy at s1, and after Check now installed.json says "
                        f"{record!r}; uDeck asked {described(heard)}")
        s1 = scene.github.commit("s1")
        _expect_a_whole_record(record, commit=s1, tree=scene.github.tree("pr3", f"plugins/{UPTIME}"), version="1.0.1",
                               pinned=False, previous=None, against=scene.github.commit("m1"))
        api = f"/api/repos/{config.PLUGINS_REPOSITORY}"
        expect(any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in heard),
               f"uDeck knew the pull request was merged as s1 without asking about it: {described(heard)}")
        expect(any(r.is_api and r.path == f"{api}/git/trees/{s1}" for r in heard),
               f"uDeck recorded the copy at s1 without listing s1: {described(heard)}")
        expect(not _files_fetched(heard, UPTIME), f"the merged copy was adopted by fetching {described(_files_fetched(heard, UPTIME))}")
        expect(_identity(machine, UPTIME, "after the merge") == folder, "adopting the merged copy replaced its folder or a file in it")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE.format(version="1.0.2"),
                            NOTICED_SECONDS)  # fmt: skip
        dump = _keep_the_pane(machine, check_dir, lab, "verified-at-the-merge.txt")
        mark = ui.says(ui.element(dump, f"plugin.{UPTIME}.mark"))
        expect(mark == VERIFIED and offer == AVAILABLE.format(version="1.0.2"),
               f"recorded at s1, uptime's row says {mark!r} · {offer!r}, not {VERIFIED!r} · {AVAILABLE.format(version='1.0.2')!r}")
        expect(UPTIME not in ((_read_json(machine, FOLLOWED) or {}).get("pulls") or {}),
               f"uptime is the default branch's now, and {FOLLOWED} still follows its pull request: {_read_json(machine, FOLLOWED)!r}")

        # A verified copy like any other: switched on, the next read updates it by itself.
        _switch(machine, "catalogue.autoUpdate", True, "switching Update verified plugins by themselves on")
        _press(machine, "catalogue.checkNow", "pressing Check now with updates by themselves on")
        m1 = scene.github.commit("m1")
        updated = _wait_for_disk(machine, lambda: (_record(machine, UPTIME) or {}).get("commit") == m1, OPERATION_SECONDS)
        record = _record(machine, UPTIME) or {}
        _keep_the_pane(machine, check_dir, lab, "updated-by-itself.txt")
        expect(updated and record.get("automatic") is True and record.get("version") == "1.0.2",
               f"the copy adopted at s1 did not update itself to m1's 1.0.2: installed.json says {record!r}")
        previous = record.get("previous") or {}
        expect(previous.get("commit") == s1 and (previous.get("ref") or {}).get("kind") == "default",
               f"after updating itself, previous is {previous!r}, not the copy recorded at s1")
    finally:
        scene.close()


def check_merged_into_another_branch_stays_unverified(machine, check_dir, lab):
    """Pull request #3 merged as exactly its head, but into `next`, not `main`: its copy stays **Unverified**, and that merge is never listed.

    uptime 1.0.1 installed from pull request #3. The fake merges the pull
    request into `next` — a branch other than the default one — as s1, whose
    uptime is exactly the pull request's, and `main` stays at c1. After
    **Check now** `followed.json` keeps that it was merged into `next`, with
    no commit and no tree; the log holds the question about pull request #3,
    no listing of s1 and no file of uptime, and in the twenty seconds after,
    the record stays the pull request's, Unverified, as it was installed. The
    row says **Unverified** and nothing of the pull request, **Switch to
    verified** is there, and the catalogue row says only *Installed here from
    pull request #3: unverified*.

    **Red for**: a merge into a branch nobody verifies taken for a merge into
    the default branch — the copy recorded as `main`'s at a commit `main` does
    not have, and shown **Verified** — and a merge said that verified nothing.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _look_up(scene, PULL_LINK, "the pull request")
        installed, _ = _install_from_the_link(scene, UPTIME, "the pull request")
        _close_the_link_sheet(scene, "after installing")

        _merge(scene, "s1", f"merging pull request #3 into {NEXT} as exactly its head, main staying at c1", main="c1", into=NEXT)
        before = _count(scene)
        _press(machine, "catalogue.checkNow", f"pressing Check now after the merge into {NEXT}")
        heard_of = _wait_for_disk(machine, lambda: (_followed(machine, UPTIME) or {}).get("merged") is True, CATALOGUE_SECONDS)
        followed = _followed(machine, UPTIME) or {}
        expect(heard_of and followed.get("base") == NEXT and "mergeCommit" not in followed and "mergeTree" not in followed,
               f"pull request #3 was merged into {NEXT}, and {FOLLOWED} keeps {followed!r}: not that it was merged there, "
               f"with nothing of the commit")  # fmt: skip
        # An adoption follows the asking within a second or two, when the folders are hashed after the read.
        heard = _left_alone(scene, before)
        record = _record(machine, UPTIME)
        expect(_the_copy(record) == _the_copy(installed) and _status(machine, UPTIME) == "unverified",
               f"pull request #3 was merged into {NEXT}, not main, and installed.json says {record!r}")
        api = f"/api/repos/{config.PLUGINS_REPOSITORY}"
        s1 = scene.github.commit("s1")
        expect(any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in heard),
               f"after Check now uDeck did not ask about pull request #3: {described(heard)}")
        listed = [r for r in heard if r.is_api and r.path == f"{api}/git/trees/{s1}"]
        expect(not listed, f"uDeck listed s1, the commit pull request #3 was merged into {NEXT} as: {described(listed)}")
        expect(not _files_fetched(heard, UPTIME), f"the merge into {NEXT} fetched {described(_files_fetched(heard, UPTIME))}")
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said == UNVERIFIED, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "merged-into-next.txt")
        expect(mark == UNVERIFIED, f"pull request #3 was merged into {NEXT}, and uptime's row says {mark!r}")
        said = ui.element(dump, f"plugin.{UPTIME}.pullRequest")
        expect(said is None, f"a merge into {NEXT} verified nothing, and uptime's row says {ui.says(said)!r} of it")
        expect(ui.element(dump, f"plugin.{UPTIME}.switchToVerified") is not None,
               f"the copy is Unverified and is not offered Switch to verified: "
               f"{[c.identifier for c in ui.controls(dump) if UPTIME in c.identifier]}")  # fmt: skip
        state = ui.says(ui.element(dump, f"catalogue.{UPTIME}.state"))
        wanted = INSTALLED_HERE_UNVERIFIED.format(line=f"pull request #{PULL}")
        expect(state == wanted, f"uptime's catalogue row says {state!r}, not {wanted!r}")
    finally:
        scene.close()


def check_a_closed_pull_request_keeps_running(machine, check_dir, lab):
    """Pull request #3 closed without being merged: its row says so, the plugin keeps running, nothing is removed; opened again, it is not said.

    uptime installed from pull request #3, placed and allowed, has run. The
    fake closes the pull request, unmerged. After **Check now** the row says
    *Pull request #3 was closed without being merged; the plugin keeps
    running*, the catalogue row says it was closed, and **Switch to verified**
    and **Remove** are there; the folder, the record, the window and the
    decision are as they were, and the card runs again, its count of runs
    going up. Opened again, and **Check now**: uDeck asks about it again,
    `followed.json` says it is open, and the row says **Unverified** and
    nothing more.

    **Red for**: a closed pull request's copy removed, stopped or switched
    without a press, a warning nobody sees, and one that outlives the pull
    request being opened again.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _look_up(scene, PULL_LINK, "the pull request")
        installed, _ = _install_from_the_link(scene, UPTIME, "the pull request")
        _close_the_link_sheet(scene, "after installing")
        _place(scene, UPTIME)
        card = _the_card_says_unverified(scene, UPTIME, "the pull request's copy")
        window = _the_window(machine, UPTIME, "reading the window before the pull request was closed")
        grant = _expect_the_decision_for(machine, UPTIME, "1.0.1", "before the pull request was closed")
        folder = _identity(machine, UPTIME, "before the pull request was closed")

        scene.github.tell("closing pull request #3 without merging it", pulls={PULL: {**PULLS[PULL], "state": "closed"}})
        ui.plugins_pane(machine, "opening Settings → Plugins after the pull request was closed")
        _press(machine, "catalogue.checkNow", "pressing Check now after the pull request was closed")
        said = _wait_until(machine, f"plugin.{UPTIME}.pullRequest", lambda said: said == CLOSED_UNMERGED.format(number=PULL),
                           CATALOGUE_SECONDS)  # fmt: skip
        dump = _keep_the_pane(machine, check_dir, lab, "closed.txt")
        expect(said == CLOSED_UNMERGED.format(number=PULL), f"pull request #3 was closed, and uptime's row says {said!r}")
        state = ui.says(ui.element(dump, f"catalogue.{UPTIME}.state"))
        wanted = f"{INSTALLED_HERE_UNVERIFIED.format(line=f'pull request #{PULL}')} — {CATALOGUE_CLOSED}"
        expect(state == wanted, f"uptime's catalogue row says {state!r}, not {wanted!r}")
        offered = [f"plugin.{UPTIME}.switchToVerified", f"plugin.{UPTIME}.remove"]
        expect(all(ui.element(dump, button) is not None for button in offered),
               f"a closed pull request's copy is not offered {offered}: {[c.identifier for c in ui.controls(dump) if UPTIME in c.identifier]}")
        expect(_the_copy(_record(machine, UPTIME)) == _the_copy(installed) and _status(machine, UPTIME) == "unverified",
               f"closing the pull request changed the copy's record: {_record(machine, UPTIME)!r}")
        expect(_identity(machine, UPTIME, "after the pull request was closed") == folder, "closing the pull request touched the copy")
        expect(_the_window(machine, UPTIME, "reading the window after the pull request was closed") == window,
               "closing the pull request moved or removed uptime's window")
        expect(_expect_the_decision_for(machine, UPTIME, "1.0.1", "after the pull request was closed") == grant,
               "closing the pull request changed the permission decision")
        runs = int(card[RUNS])
        _open_the_panel(machine, "opening the panel after the pull request was closed")
        later = _read_the_card(scene, UPTIME, "after the pull request was closed",
                               lambda card: card.get(RUNS, "").isdigit() and int(card[RUNS]) > runs,
                               f"it had run more than {runs} times")  # fmt: skip
        _put_the_panel_away(machine, "after the pull request was closed")
        expect(int(later[RUNS]) > runs, f"the closed pull request's copy stopped: its card says {later!r}")

        scene.github.tell("opening pull request #3 again", pulls=PULLS)
        ui.plugins_pane(machine, "opening Settings → Plugins after the pull request was opened again")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the pull request was opened again")
        reopened = _wait_for_disk(machine, lambda: (_followed(machine, UPTIME) or {}).get("state") == "open", CATALOGUE_SECONDS)
        heard = _since(scene, before)
        asked = [r for r in heard if r.is_api and r.path == f"/api/repos/{config.PLUGINS_REPOSITORY}/pulls/{PULL}"]
        expect(reopened and asked, f"pull request #3 was opened again, and after Check now {FOLLOWED} keeps "
                                   f"{_followed(machine, UPTIME)!r}; uDeck asked {described(heard)}")
        _wait_until(machine, f"plugin.{UPTIME}.pullRequest", lambda said: said is None, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "opened-again.txt")
        # The row itself is there, and says no more than it is Unverified.
        mark = ui.says(ui.element(dump, f"plugin.{UPTIME}.mark"))
        said = ui.element(dump, f"plugin.{UPTIME}.pullRequest")
        expect(mark == UNVERIFIED and said is None,
               f"pull request #3 was opened again, and uptime's row says {mark!r} · {ui.says(said) if said else None!r}, "
               f"not {UNVERIFIED!r} and nothing of the pull request")  # fmt: skip
    finally:
        scene.close()


def check_unverified_only_offers(machine, check_dir, lab):
    """Pull request #3 moves on: its copy is offered **Update** and *What changed*, by **Check now** and by a read at launch — never installed by itself.

    uptime 1.0.1 installed from pull request #3, placed and allowed. The fake
    moves the pull request's head from pr3 to p2 — the same version, the same
    manifest, one paragraph more in its script. After **Check now** the log
    holds the question about the pull request, the listing of p2 and one
    comparison of pr3 with p2, and not one request to the raw host — nothing
    of p2 is new to uDeck but its listing; the record and the folder are as
    they were; the row says *Changed in pull request #3, still 1.0.1* with
    **Update** and *What changed*, and nothing of a rewritten history, and
    Settings counts one update waiting. Then uDeck is ended and started again
    with the catalogue two days old and all but nine of the hour's requests
    spent elsewhere on the connection (the fake's `spent`): the read at launch
    reads the catalogue and does not ask about the pull request — the reserve
    is the operator's — and its row says *Pull request #3 not checked since …*
    and still offers **Update**; **Check now**, a read asked for, asks again,
    the comparison not repeated, and that line goes. Ended and started again
    with the catalogue two days old once more, nothing spent elsewhere, the read
    at launch asks about the pull request by itself, and the row offers
    **Update** and *What changed*. **Update**, pressed: the record is the pull
    request's at p2, unverified, with pr3's copy as `previous`, and the card
    asks before it runs. Last, a read left for later whole: **Check now** with
    all but nine of the hour's requests spent elsewhere leaves fewer than the
    reserve, uDeck is ended and started again with the catalogue two days old,
    and the read at launch asks nothing at all — not even the catalogue's head
    — uDeck's log says the catalogue was left for later and the pull request
    left as it was, and `followed.json` says since when; Settings → Plugins
    opened with the hour's requests all spent, its own read refused by the
    limit, the row says *Pull request #3 not checked since …*.

    **Red for**: an unverified copy updated without a press, an offer only
    **Check now** finds, an offer said against the catalogue's head instead of
    its own line's, a read that spends the reserve on what nobody asked for and
    one that does not say so — whether it stopped at the pull request or before
    the catalogue — and an update that runs new code on the old decision.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        pr3, p2 = scene.github.commit("pr3"), scene.github.commit("p2")
        _look_up(scene, PULL_LINK, "the pull request")
        installed, _ = _install_from_the_link(scene, UPTIME, "the pull request")
        _close_the_link_sheet(scene, "after installing")
        _place(scene, UPTIME)
        _the_card_says_unverified(scene, UPTIME, "the pull request's copy")
        folder = _identity(machine, UPTIME, "before the pull request moved on")

        _move_the_pull_request(scene, "p2", "moving pull request #3 on to p2")
        ui.plugins_pane(machine, "opening Settings → Plugins after the pull request moved on")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the pull request moved on")
        changed = CHANGED_STILL.format(line=f"pull request #{PULL}", version="1.0.1")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == changed, CATALOGUE_SECONDS)
        heard = _since(scene, before)
        dump = _keep_the_pane(machine, check_dir, lab, "offered-along-the-pull-request.txt")
        expect(offer == changed, f"pull request #3 moved on to p2, and after Check now uptime's row says {offer!r}, "
                                 f"not {changed!r}; uDeck asked {described(heard)}")
        api = f"/api/repos/{config.PLUGINS_REPOSITORY}"
        compared = [r for r in heard if r.is_api and r.path == f"{api}/compare/{pr3}...{p2}"]
        expect(any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in heard)
               and any(r.is_api and r.path == f"{api}/git/trees/{p2}" for r in heard) and len(compared) == 1,
               f"after Check now uDeck did not ask about pull request #3, list p2 and compare pr3 with p2 once: "
               f"{described(heard)}")  # fmt: skip
        raw = [r for r in heard if r.is_raw]
        expect(not raw, f"nothing of p2 is new to uDeck but its listing, and it fetched {described(raw)}")
        expect(ui.element(dump, f"plugin.{UPTIME}.update") is not None and ui.element(dump, f"plugin.{UPTIME}.whatChanged") is not None,
               f"the row offers {changed!r} without Update and What changed: "
               f"{[c.identifier for c in ui.controls(dump) if UPTIME in c.identifier]}")  # fmt: skip
        expect(ui.element(dump, f"plugin.{UPTIME}.rewritten") is None,
               f"p2 continues pr3, and the row says {ui.says(ui.element(dump, f'plugin.{UPTIME}.rewritten'))!r}")
        waiting = ui.says(ui.element(dump, "catalogue.updateAll"))
        expect(waiting == ONE_UPDATE_WAITING, f"Settings says {waiting!r} of the updates waiting, not {ONE_UPDATE_WAITING!r}")
        _expect_the_copy_as_it_was(scene, installed, folder, "after the pull request moved on")
        followed = _followed(machine, UPTIME) or {}
        expect(followed.get("head") == p2 and (followed.get("history") or {}).get("rewritten") is False
               and (followed.get("history") or {}).get("from") == pr3,
               f"{FOLLOWED} keeps {followed!r} of pull request #3: not its head at p2, continuing pr3")  # fmt: skip

        # The reserve: a read nobody asked for leaves the pull request unasked, and says so.
        app.quit_app(machine, "ending uDeck before the reserve is all that is left")
        _age_the_catalogue(machine, AGED_DAYS)
        before = _count(scene)
        _leave_the_reserve(scene, "all but nine of the hour's requests spent elsewhere")
        mark = scene.log.mark("marking the launch with the reserve all that is left")
        app.launch(machine)
        heard = _the_launch_read(scene, before)
        asked = [r for r in heard if r.is_api and r.path == f"{api}/pulls/{PULL}"]
        expect(not asked, f"the read at launch, nobody asking, with the reserve all that was left, asked {described(asked)}")
        _expect_uDeck_said(scene, mark, LEFT_AS_THEY_WERE.format(ids=UPTIME), "after the read at launch within the reserve")
        expect(UPTIME in ((_read_json(machine, FOLLOWED) or {}).get("notCheckedSince") or {}),
               f"{FOLLOWED} does not say uptime's pull request was not checked: {_read_json(machine, FOLLOWED)!r}")
        ui.plugins_pane(machine, "opening Settings → Plugins after the read within the reserve")
        unchecked = NOT_CHECKED_SINCE.format(line=f"Pull request #{PULL}")
        said = _wait_until(machine, f"plugin.{UPTIME}.notChecked", lambda said: (said or "").startswith(unchecked),
                           NOTICED_SECONDS)  # fmt: skip
        dump = _keep_the_pane(machine, check_dir, lab, "not-checked-since.txt")
        expect((said or "").startswith(unchecked), f"the read at launch did not ask about pull request #3, and its row says "
                                                    f"{said!r}, not {unchecked!r}…")
        expect(ui.says(ui.element(dump, f"plugin.{UPTIME}.offer")) == changed and ui.element(dump, f"plugin.{UPTIME}.update"),
               "not checked, the row no longer offers what was heard before")

        # Asked for, a read asks within the reserve; what was found of p2 is not asked again.
        scene.github.tell("nothing spent elsewhere any more", spent=0)
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now within the reserve")
        gone = _wait_until(machine, f"plugin.{UPTIME}.notChecked", lambda said: said is None, CATALOGUE_SECONDS)
        heard = _since(scene, before)
        expect(gone is None and any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in heard),
               f"Check now, a read asked for, did not ask about pull request #3, or its row still says {gone!r}: "
               f"{described(heard)}")  # fmt: skip
        again = [r for r in heard if r.is_api and ("/compare/" in r.path or r.path == f"{api}/git/trees/{p2}")]
        expect(not again, f"p2 was compared with pr3 and listed before, and uDeck asked {described(again)} again")

        # By itself: the read at launch asks about the pull request, and the row offers it.
        app.quit_app(machine, "ending uDeck before a read at launch")
        _age_the_catalogue(machine, AGED_DAYS)
        before = _count(scene)
        app.launch(machine)
        heard = _the_launch_read(scene, before)
        expect(any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in heard) and not [r for r in heard if r.is_raw],
               f"the read at launch, nobody asking, did not ask about pull request #3, or fetched files: {described(heard)}")
        ui.plugins_pane(machine, "opening Settings → Plugins after the read at launch")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == changed, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "offered-after-a-read-at-launch.txt")
        expect(offer == changed and ui.element(dump, f"plugin.{UPTIME}.update") is not None
               and ui.element(dump, f"plugin.{UPTIME}.whatChanged") is not None,
               f"after the read at launch uptime's row says {offer!r}, with "
               f"{[c.identifier for c in ui.controls(dump) if UPTIME in c.identifier]}")  # fmt: skip
        _expect_the_copy_as_it_was(scene, installed, folder, "after the read at launch")

        before = _count(scene)
        record = _operate(scene, f"plugin.{UPTIME}.update", "pressing Update along the pull request",
                          lambda r: r is not None and r.get("commit") == p2)
        heard = _since(scene, before)
        expect(record is not None, f"Update was pressed, and installed.json says {_read_json(machine, INSTALLED)!r}")
        _expect_an_unverified_record(record, ref={"kind": "pr", "name": PULL}, commit=p2, version="1.0.1")
        previous = record.get("previous") or {}
        expect((previous.get("ref") or {}) == {"kind": "pr", "name": PULL} and previous.get("commit") == pr3,
               f"after the update, previous is {previous!r}, not pull request #3's copy at pr3")
        _expect_only(heard, p2, api=set(), raw=set(scene.github.files("p2", f"plugins/{UPTIME}")),
                     what="updating uptime along the pull request", every=True)
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{UPTIME}", "hashing the folder after the update")
        expect(tree == scene.github.tree("p2", f"plugins/{UPTIME}"), f"after the update the folder hashes to {tree}, not p2's")
        _the_card_asks(scene, UPTIME, "after the update along the pull request")
        _put_the_panel_away(machine, "after the card asked")

        # Left for later whole: fewer than the reserve left before the read at launch begins — it asks nothing at all.
        ui.plugins_pane(machine, "opening Settings → Plugins before the reserve is all that is left")
        _leave_the_reserve(scene, "all but nine of the hour's requests spent elsewhere once more")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now, which leaves less than the reserve")
        asked = _wait_for_disk(machine, lambda: any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in _since(scene, before)),
                               CATALOGUE_SECONDS)  # fmt: skip
        expect(asked, f"Check now did not ask about pull request #3: {described(_since(scene, before))}")
        _left_alone(scene, before)
        app.quit_app(machine, "ending uDeck with less than the reserve left")
        _age_the_catalogue(machine, AGED_DAYS)
        before = _count(scene)
        mark = scene.log.mark("marking the launch with less than the reserve left before it")
        app.launch(machine)
        unchecked_kept = _wait_for_disk(
            machine, lambda: UPTIME in ((_read_json(machine, FOLLOWED) or {}).get("notCheckedSince") or {}), CATALOGUE_SECONDS
        )
        heard = [r for r in _left_alone(scene, before) if r.is_api]
        expect(not heard, f"the read at launch, less than the reserve left before it began, asked {described(heard)}")
        _expect_uDeck_said(scene, mark, LEFT_FOR_LATER, "after the read at launch was left for later")
        _expect_uDeck_said(scene, mark, LEFT_AS_THEY_WERE.format(ids=UPTIME), "after the read at launch was left for later")
        expect(unchecked_kept, f"the read at launch was left for later, and {FOLLOWED} does not say uptime's pull request "
                               f"was not checked: {_read_json(machine, FOLLOWED)!r}")  # fmt: skip
        scene.github.tell("the hour's requests all spent elsewhere", spent=HOURLY)
        before = _count(scene)
        ui.plugins_pane(machine, "opening Settings → Plugins with the hour's requests all spent")
        refused = _wait_for_disk(machine, lambda: any(r.is_api and r.status == 403 for r in _since(scene, before)),
                                 NOTICED_SECONDS)  # fmt: skip
        if not refused:
            # The minute's clock was reading as Settings opened, and Settings' own read did not start: Check now.
            _press(machine, "catalogue.checkNow", "pressing Check now with the hour's requests all spent")
            refused = _wait_for_disk(machine, lambda: any(r.is_api and r.status == 403 for r in _since(scene, before)),
                                     CATALOGUE_SECONDS)  # fmt: skip
        said = _wait_until(machine, f"plugin.{UPTIME}.notChecked", lambda said: (said or "").startswith(unchecked),
                           NOTICED_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "not-checked-since-a-read-left-for-later.txt")
        expect(refused, f"Settings → Plugins opened with the hour's requests all spent, and no read was refused: "
                        f"{described(_since(scene, before))}")  # fmt: skip
        expect((said or "").startswith(unchecked), f"the read at launch was left for later and the next one refused, and "
                                                    f"uptime's row says {said!r}, not {unchecked!r}…")
    finally:
        scene.close()


def check_force_push_is_said(machine, check_dir, lab):
    """Pull request #3 pushed again with its history rewritten: the row says so, with **Update** offered and nothing installed.

    uptime 1.0.1 installed from pull request #3, placed and allowed. First the
    control: `main` moves on alone, to c2 — **Check now** asks about the pull
    request, whose head is still the commit installed, and compares nothing.
    Then the fake moves the pull request's head to p2x, which was made on c1
    and does not continue pr3. After **Check now** the log holds one comparison
    of pr3 with p2x, and no file of uptime; the record and the folder are as
    they were; the row says *The history of pull request #3 was rewritten: its
    new head does not continue what is installed* and *Changed in pull request
    #3, still 1.0.1*, with **Update**. **Update**, pressed: the record is the
    pull request's at p2x, unverified, and the card asks before it runs.

    **Red for**: a rewritten history said of nothing, or not said; a head that
    does not continue the copy installed by itself; a comparison with the
    default branch, against which every squash merge goes another way too.
    """
    # main moves on in the control: nothing of this copy updates itself, and every check that moves main starts so.
    scene = _prepare(machine, check_dir, lab, main="c1", updates_itself=False, pulls=PULLS)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        pr3, p2x = scene.github.commit("pr3"), scene.github.commit("p2x")
        _look_up(scene, PULL_LINK, "the pull request")
        installed, _ = _install_from_the_link(scene, UPTIME, "the pull request")
        _close_the_link_sheet(scene, "after installing")
        _place(scene, UPTIME)
        _the_card_says_unverified(scene, UPTIME, "the pull request's copy")
        folder = _identity(machine, UPTIME, "before the push")
        api = f"/api/repos/{config.PLUGINS_REPOSITORY}"

        # The control: main moves on alone; the pull request's head is the commit installed.
        scene.github.tell("moving main on to c2 alone", main="c2")
        ui.plugins_pane(machine, "opening Settings → Plugins after main moved on")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after main moved on alone")
        asked = _wait_for_disk(machine, lambda: any(r.is_api and r.path == f"{api}/pulls/{PULL}" for r in _since(scene, before)),
                               NOTICED_SECONDS)  # fmt: skip
        heard = _left_alone(scene, before)
        compared = [r for r in heard if r.is_api and "/compare/" in r.path]
        expect(asked and not compared, f"main moved on alone, and after Check now uDeck asked {described(heard)}: "
                                       f"the pull request's head did not move, and nothing is compared")
        dump = _keep_the_pane(machine, check_dir, lab, "main-moved-on-alone.txt")
        expect(ui.element(dump, f"plugin.{UPTIME}.rewritten") is None and ui.element(dump, f"plugin.{UPTIME}.offer") is None,
               f"main moved on alone, and uptime's row says "
               f"{[ui.says(c) for c in ui.controls(dump) if c.identifier in (f'plugin.{UPTIME}.rewritten', f'plugin.{UPTIME}.offer')]}")

        _move_the_pull_request(scene, "p2x", "pushing pull request #3 again as p2x, made on c1")
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the push")
        rewritten = REWRITTEN.format(line=f"pull request #{PULL}")
        said = _wait_until(machine, f"plugin.{UPTIME}.rewritten", lambda said: said == rewritten, CATALOGUE_SECONDS)
        heard = _since(scene, before)
        dump = _keep_the_pane(machine, check_dir, lab, "history-rewritten.txt")
        expect(said == rewritten, f"pull request #3 was pushed again as p2x, which does not continue pr3, and uptime's row "
                                  f"says {said!r}; uDeck asked {described(heard)}")
        compared = [r for r in heard if r.is_api and "/compare/" in r.path]
        expect([r.path for r in compared] == [f"{api}/compare/{pr3}...{p2x}"],
               f"uDeck compared {described(compared)}, not pr3 with p2x once")
        expect(not _files_fetched(heard, UPTIME), f"the push fetched {described(_files_fetched(heard, UPTIME))} by itself")
        changed = CHANGED_STILL.format(line=f"pull request #{PULL}", version="1.0.1")
        offer = ui.says(ui.element(dump, f"plugin.{UPTIME}.offer"))
        expect(offer == changed and ui.element(dump, f"plugin.{UPTIME}.update") is not None,
               f"the row says {offer!r} beside the rewritten history, not {changed!r} with Update")
        _expect_the_copy_as_it_was(scene, installed, folder, "after the push")
        followed = _followed(machine, UPTIME) or {}
        expect((followed.get("history") or {}).get("rewritten") is True and followed.get("head") == p2x,
               f"{FOLLOWED} keeps {followed!r}: not that p2x rewrote the history of what is installed")

        record = _operate(scene, f"plugin.{UPTIME}.update", "pressing Update after the push",
                          lambda r: r is not None and r.get("commit") == p2x)
        expect(record is not None, f"Update was pressed, and installed.json says {_read_json(machine, INSTALLED)!r}")
        _expect_an_unverified_record(record, ref={"kind": "pr", "name": PULL}, commit=p2x, version="1.0.1")
        _the_card_asks(scene, UPTIME, "after the update to the pushed head")
        _put_the_panel_away(machine, "after the card asked")
    finally:
        scene.close()


def check_a_branch_is_followed(machine, check_dir, lab):
    """The branch a copy came from: asked with the commit installed, a `304` while it stays; moved on, offered; deleted, said; made again and installed from, not said.

    uptime 1.0.1 installed from the branch fix/uptime, at pr3, placed and
    allowed. **Check now**: the log holds the branch's head by `refs/heads/`,
    asked with `If-None-Match` and pr3, answered `304`, and nothing more about
    it. The fake moves the branch on to p2: after **Check now** the head is
    answered p2, p2 is listed and compared with pr3 once, and the row says
    *Changed in branch fix/uptime, still 1.0.1* with **Update** and *What
    changed*. The fake deletes the branch: after **Check now** the head is
    answered `422`, the row says *Branch fix/uptime no longer exists; the plugin
    keeps running*, offers **Switch to verified** and **Remove** and no
    **Update**, the record and the folder are as they were, and the card runs
    again, its count of runs going up. The fake makes the branch again, at p2,
    and uptime is installed from it through **Look up**: the record is the
    branch's at p2, `followed.json` keeps the head **Look up** heard, and — no
    read having asked about the branch since — the row says nothing of a branch
    gone and offers nothing.

    **Red for**: a branch never asked about, asked about by name in a way
    GitHub cannot answer with `304`, a moved head offered against the catalogue
    instead of the branch, a deleted branch that removes, stops or says
    nothing, and a branch installed from again that its row still says is gone.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", branches=BRANCHES)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        pr3, p2 = scene.github.commit("pr3"), scene.github.commit("p2")
        _look_up(scene, BRANCH_LINK, "the branch")
        installed, _ = _install_from_the_link(scene, UPTIME, "the branch")
        _close_the_link_sheet(scene, "after installing")
        _place(scene, UPTIME)
        found, _ = _the_card_asks(scene, UPTIME, "the branch's copy")
        machine.click(*found[f"consent.{UPTIME}.allow"].middle, "allowing uptime: the branch's copy")
        card = _read_the_card(scene, UPTIME, "the branch's copy", lambda card: RUNS in card and card[RUNS] not in ("", "unknown"))
        _put_the_panel_away(machine, "the branch's copy")
        ui.plugins_pane(machine, "opening Settings → Plugins after the card ran")
        folder = _identity(machine, UPTIME, "before the branch moved")
        api = f"/api/repos/{config.PLUGINS_REPOSITORY}"
        head = f"{api}/commits/refs/heads/{BRANCH}"

        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now with the branch where it was")
        _wait_for_disk(machine, lambda: any(r.is_api and r.path == head for r in _since(scene, before)), CATALOGUE_SECONDS)
        heard = _left_alone(scene, before)
        asked = [r for r in heard if r.is_api and r.path == head]
        expect(len(asked) == 1 and asked[0].status == 304 and asked[0].if_none_match == f'"{pr3}"',
               f"Check now asked about the branch {described(asked)}: not once, with the commit installed, answered 304")
        more = [r for r in heard if r.is_api and (f"/git/trees/{pr3}" in r.path or "/compare/" in r.path)]
        expect(not more, f"the branch did not move, and uDeck asked {described(more)}")

        scene.github.tell("moving the branch on to p2", branches={BRANCH: "p2"})
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the branch moved on")
        changed = CHANGED_STILL.format(line=f"branch {BRANCH}", version="1.0.1")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == changed, CATALOGUE_SECONDS)
        heard = _since(scene, before)
        dump = _keep_the_pane(machine, check_dir, lab, "offered-along-the-branch.txt")
        expect(offer == changed, f"the branch moved on to p2, and uptime's row says {offer!r}, not {changed!r}; "
                                 f"uDeck asked {described(heard)}")
        asked = [r for r in heard if r.is_api and r.path == head]
        expect(len(asked) == 1 and asked[0].status == 200
               and any(r.is_api and r.path == f"{api}/git/trees/{p2}" for r in heard)
               and [r.path for r in heard if r.is_api and "/compare/" in r.path] == [f"{api}/compare/{pr3}...{p2}"],
               f"the branch moved on, and uDeck asked {described(heard)}: not its head, p2's listing and one comparison")  # fmt: skip
        expect(ui.element(dump, f"plugin.{UPTIME}.update") is not None and ui.element(dump, f"plugin.{UPTIME}.whatChanged") is not None,
               "the row offers the branch's head without Update and What changed")
        expect(ui.says(ui.element(dump, "catalogue.updateAll")) == ONE_UPDATE_WAITING,
               f"Settings says {ui.says(ui.element(dump, 'catalogue.updateAll'))!r} of the updates waiting")
        _expect_the_copy_as_it_was(scene, installed, folder, "after the branch moved on")

        scene.github.tell("deleting the branch", branches={})
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now after the branch was deleted")
        gone = BRANCH_GONE.format(name=BRANCH)
        said = _wait_until(machine, f"plugin.{UPTIME}.branchGone", lambda said: said == gone, CATALOGUE_SECONDS)
        heard = _since(scene, before)
        dump = _keep_the_pane(machine, check_dir, lab, "branch-deleted.txt")
        expect(said == gone, f"the branch was deleted, and uptime's row says {said!r}; uDeck asked {described(heard)}")
        asked = [r for r in heard if r.is_api and r.path == head]
        expect(len(asked) == 1 and asked[0].status == 422, f"the branch was deleted, and uDeck asked {described(asked)}")
        offered = {c.identifier for c in ui.controls(ui.showing(dump, f"plugin.{UPTIME}.remove")) if UPTIME in c.identifier}
        expect({f"plugin.{UPTIME}.switchToVerified", f"plugin.{UPTIME}.remove"} <= offered
               and f"plugin.{UPTIME}.update" not in offered and f"plugin.{UPTIME}.offer" not in offered,
               f"the branch's copy, its branch gone, is offered {sorted(offered)}: Switch to verified and Remove, "
               f"and no Update")  # fmt: skip
        _expect_the_copy_as_it_was(scene, installed, folder, "after the branch was deleted")
        runs = int(card[RUNS])
        _open_the_panel(machine, "opening the panel after the branch was deleted")
        later = _read_the_card(scene, UPTIME, "after the branch was deleted",
                               lambda card: card.get(RUNS, "").isdigit() and int(card[RUNS]) > runs,
                               f"it had run more than {runs} times")  # fmt: skip
        _put_the_panel_away(machine, "after the branch was deleted")
        expect(int(later[RUNS]) > runs, f"the deleted branch's copy stopped: its card says {later!r}")

        # Made again at p2, and installed from: what Look up heard stands, and nothing of a branch gone is said.
        scene.github.tell("making the branch again, at p2", branches={BRANCH: "p2"})
        ui.plugins_pane(machine, "opening Settings → Plugins after the branch was made again")
        _look_up(scene, BRANCH_LINK, "the branch made again")
        before = _count(scene)
        record = _operate(scene, f"link.{UPTIME}.install", "installing uptime from the branch made again",
                          lambda r: r is not None and r.get("commit") == p2)
        expect(record is not None, f"Install was pressed on the branch made again, and installed.json says "
                                   f"{_read_json(machine, INSTALLED)!r}")
        _expect_an_unverified_record(record, ref={"kind": "branch", "name": BRANCH}, commit=p2, version="1.0.1")
        _close_the_link_sheet(scene, "after installing from the branch made again")
        kept = _wait_for_disk(machine, lambda: (((_read_json(machine, FOLLOWED) or {}).get("branches") or {}).get(UPTIME)
                                                or {}).get("head") == p2, NOTICED_SECONDS)  # fmt: skip
        expect(kept, f"uptime was installed from the branch made again at p2, and {FOLLOWED} keeps "
                     f"{((_read_json(machine, FOLLOWED) or {}).get('branches') or {}).get(UPTIME)!r} of it")
        said = _wait_until(machine, f"plugin.{UPTIME}.branchGone", lambda said: said is None, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "installed-from-the-branch-made-again.txt")
        heard = _since(scene, before)
        asked = [r for r in heard if r.is_api and r.path == head]
        expect(not asked, f"a read asked about the branch after the install, so the row says what it heard: {described(asked)}")
        offered = {c.identifier for c in ui.controls(ui.showing(dump, f"plugin.{UPTIME}.remove")) if UPTIME in c.identifier}
        expect(said is None and f"plugin.{UPTIME}.offer" not in offered and f"plugin.{UPTIME}.update" not in offered,
               f"uptime was installed from the branch made again, and its row says {said!r} and offers "
               f"{sorted(offered)}: nothing of a branch gone, nothing along it")  # fmt: skip
    finally:
        scene.close()


def check_trusted_updates_run_without_asking(machine, check_dir, lab):
    """Trust in a branch copy's updates: new content asking for the same runs without asking; the switch in Settings takes the trust back.

    uptime 1.0.1 installed from the branch fix/uptime at pr3 and placed: its
    card asks, and **Trust uptime's updates while it asks for the same** is
    ticked before **Allow** — `grants.json` holds the decision for pr3's tree,
    trusting the updates of the copy from that branch. The fake moves the
    branch on to p2 — the same manifest, its script changed, so another tree —
    and **Update** puts p2 in place: within `NOTICED_SECONDS` the decision is
    for p2's tree, trust and all, and the card runs as 1.0.1 without asking.
    The trust switch in Settings → Plugins, unticked, takes the trust back:
    `grants.json` no longer says it, the decision standing.

    **Red for**: a checkbox that is not there or decides nothing, a branch's
    new content that asks again although its updates are trusted, a carried
    decision that drops the trust, and a switch that cannot take it back.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", branches=BRANCHES)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        p2 = scene.github.commit("p2")
        _look_up(scene, BRANCH_LINK, "the branch")
        installed, _ = _install_from_the_link(scene, UPTIME, "the branch")
        _close_the_link_sheet(scene, "after installing")
        _place(scene, UPTIME)
        found, texts = _the_card_asks(scene, UPTIME, "the branch's copy")
        trust = found.get(f"consent.{UPTIME}.trust")
        expect(trust is not None, f"uptime's card asks without the trust checkbox: {texts}")
        machine.click(trust.x + 7, trust.y + trust.height // 2, "ticking the trust in uptime's updates")
        machine.click(*found[f"consent.{UPTIME}.allow"].middle, "allowing uptime, its updates trusted")
        _read_the_card(scene, UPTIME, "the branch's copy", lambda card: RUNS in card and card[RUNS] not in ("", "unknown"))
        _put_the_panel_away(machine, "the branch's copy")
        grant = ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(UPTIME) or {}
        expect(grant.get("trustsUpdates") is True and grant.get("decidedForOrigin") == f"tree official branch {BRANCH}"
               and grant.get("decidedForTree") == installed.get("tree"),
               f"uptime was allowed with its updates trusted, and {GRANTS} holds {grant!r}")  # fmt: skip

        scene.github.tell("moving the branch on to p2", branches={BRANCH: "p2"})
        ui.plugins_pane(machine, "opening Settings → Plugins after the branch moved on")
        _press(machine, "catalogue.checkNow", "pressing Check now after the branch moved on")
        changed = CHANGED_STILL.format(line=f"branch {BRANCH}", version="1.0.1")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == changed, CATALOGUE_SECONDS)
        expect(offer == changed, f"the branch moved on to p2, and uptime's row says {offer!r}, not {changed!r}")
        record = _operate(scene, f"plugin.{UPTIME}.update", "updating uptime along the branch",
                          lambda r: r is not None and r.get("commit") == p2)
        expect(record is not None and record.get("tree") != installed.get("tree"),
               f"Update was pressed with the branch at p2, and installed.json says {record!r}")

        def carried():
            now = ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(UPTIME) or {}
            return now.get("decidedForTree") == record.get("tree") and now.get("trustsUpdates") is True

        expect(_wait_for_disk(machine, carried, NOTICED_SECONDS),
               f"uptime's updates are trusted and p2 asks for what pr3 asked, and {GRANTS} holds "
               f"{((_read_json(machine, GRANTS) or {}).get('byPlugin') or {}).get(UPTIME)!r}, not a decision for p2's tree")
        _the_card_without_asking(scene, UPTIME, "1.0.1", "after the trusted update")

        ui.plugins_pane(machine, "opening Settings → Plugins to take the trust back")
        _press(machine, f"plugin.{UPTIME}.trust", "unticking the trust in uptime's updates")

        def taken_back():
            now = ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(UPTIME) or {}
            return "trustsUpdates" not in now and now.get("decidedForTree") == record.get("tree")

        expect(_wait_for_disk(machine, taken_back, NOTICED_SECONDS),
               f"the trust switch was unticked, and {GRANTS} holds "
               f"{((_read_json(machine, GRANTS) or {}).get('byPlugin') or {}).get(UPTIME)!r}")
    finally:
        scene.close()


def check_window_survives_a_broken_manifest(machine, check_dir, lab):
    """A placed plugin's manifest broken over SSH keeps its window, which says what is wrong; mended, the card comes back.

    **Red for**: a uDeck that drops the window of a plugin it cannot read.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "before the manifest is broken")
        before = _the_window(machine, UPTIME, "reading the window")
        manifest = f"{UDECK_HOME}/plugins/{UPTIME}/manifest.json"
        machine.ssh.run(
            f"cp {manifest} /tmp/udeck-e2e-manifest.json && printf '{{ \"id\": \"uptime\",' > {manifest}.new && mv {manifest}.new {manifest}",
            "breaking the manifest",
        )
        _open_the_panel(machine, "opening the panel on the broken manifest")
        said = _wait_until(machine, f"window.{UPTIME}.missing", lambda text: text is not None, NOTICED_SECONDS, window=ui.PANEL,
                           present=True)  # fmt: skip
        texts = _panel_texts(machine, "reading the panel with the manifest broken")
        machine.screenshot(check_dir, "the manifest broken")
        try:
            (check_dir / "panel-with-the-manifest-broken.txt").write_text("\n".join(texts))
        except OSError:
            pass
        after = _the_window(machine, UPTIME, "reading the window with the manifest broken")
        expect(after == before, f"with {UPTIME}'s manifest broken, its window is {after} where it was {before}")
        expect(
            said is not None and any(f"{UPTIME} will not run" in text for text in texts),
            f"with {UPTIME}'s manifest broken, its window does not say so; the panel says {texts}",
        )
        # The card's rows are gone while it cannot run, so seeing them again below
        # is the card coming back and not a card that never left.
        expect(RUNS not in texts, f"with {UPTIME}'s manifest broken, its card still shows its rows: {texts}")
        machine.ssh.run(f"cp /tmp/udeck-e2e-manifest.json {manifest}.new && mv {manifest}.new {manifest}", "mending the manifest")
        card = _read_the_card(scene, UPTIME, "after the manifest was mended", lambda card: RUNS in card)
        expect(RUNS in card, f"with the manifest mended, {UPTIME}'s card did not come back: {card}")
        again = _the_window(machine, UPTIME, "reading the window after the manifest was mended")
        expect(again == before, f"after the manifest was mended, the window is {again} where it was {before}")
    finally:
        scene.close()


def check_every_replacement_warns_first(machine, check_dir, lab):
    """Reinstall, Update on the catalogue row, Back to and Remove, each over a folder with a `.env`, each warns first.

    `plugins.earlier-version` asks this of **Install this version**; the other
    buttons that replace or remove the folder ask the same rule (Q118), and each
    is pressed here in turn, in one scene: every time a fresh `.env` is put into
    the installed folder over SSH, the button is pressed, the warning has to be
    on the screen before anything happens, and once it is confirmed the `.env`
    has to be in the guest's Trash and no longer in the folder.

    **Reinstall** is offered only on a folder that is not what was installed, so
    for it `uptime.sh` gets a line of the operator's as well; **Back to 1.0.0**
    follows the update to 1.1.0 that **Update** on the catalogue row made.

    **Red for**: a button that replaces or removes a folder holding the
    operator's `.env` without saying first that it goes to the Trash, and a
    `.env` that does not reach the Trash.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", updates_itself=False)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said and VERIFIED in said, NOTICED_SECONDS)
        if mark is None or VERIFIED not in mark:
            raise LabError("before the first .env", f"the installed row's mark is {mark!r}, not {VERIFIED!r}")

        # Reinstall, on a folder changed by the operator and holding a .env.
        token = _keep_a_dot_env(machine, "before Reinstall")
        machine.ssh.run(f"printf '# a line the operator added\\n' >> {UDECK_HOME}/plugins/{UPTIME}/uptime.sh",
                        "changing an installed file")  # fmt: skip
        _wait_until(machine, f"plugin.{UPTIME}.reinstall", lambda said: said is not None, NOTICED_SECONDS, present=True)
        before = (_read_json(machine, INSTALLED) or {}).get("plugins", {}).get(UPTIME, {}).get("installedAt")
        _warned_then_confirmed(scene, f"plugin.{UPTIME}.reinstall", f"plugin.{UPTIME}", "Reinstall", "1.0.0",
                               lambda r: r and r.get("installedAt") != before and r.get("version") == "1.0.0")  # fmt: skip
        _expect_it_in_the_trash(machine, token, "Reinstall")

        # Update, on the catalogue row, with main moved to c2.
        scene.github.tell("moving main to c2", main="c2")
        _press(machine, "catalogue.checkNow", "pressing Check now")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE_1_1_0, OPERATION_SECONDS)
        if offer != AVAILABLE_1_1_0:
            raise CheckFailed(f"after Check now, with main at c2, {UPTIME}'s row says {offer!r}, not {AVAILABLE_1_1_0!r}")
        token = _keep_a_dot_env(machine, "before Update")
        _warned_then_confirmed(scene, f"catalogue.{UPTIME}.update", f"catalogue.{UPTIME}", "Update on the catalogue row",
                               "1.1.0", lambda r: r and r.get("version") == "1.1.0")  # fmt: skip
        _expect_it_in_the_trash(machine, token, "Update on the catalogue row")

        # Back to 1.0.0: along the copy's own line, an update undone — pinned, as an earlier version is.
        token = _keep_a_dot_env(machine, "before Back to")
        back = _warned_then_confirmed(scene, f"plugin.{UPTIME}.backTo", f"plugin.{UPTIME}", "Back to 1.0.0", "1.0.0",
                                      lambda r: r and r.get("version") == "1.0.0")  # fmt: skip
        expect(back is not None and back.get("pinned") is True, f"Back to 1.0.0 after the update left it unpinned: {back!r}")
        _expect_it_in_the_trash(machine, token, "Back to 1.0.0")

        # Remove.
        token = _keep_a_dot_env(machine, "before Remove")
        _press(machine, f"plugin.{UPTIME}.remove", "pressing Remove")
        said = _wait_until(machine, f"plugin.{UPTIME}.confirmText", lambda text: bool(text), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-warning-before-remove.txt")
        expect(
            said is not None and REMOVE_TO_THE_TRASH in said,
            f"with a .env in {UPTIME}'s folder, Remove said {said!r} before removing it; it has to say "
            f"{REMOVE_TO_THE_TRASH!r}",
        )
        _press(machine, f"plugin.{UPTIME}.confirm", "confirming the removal")
        gone = _wait_for_disk(machine, lambda: not _exists(machine, f"{UDECK_HOME}/plugins/{UPTIME}"), OPERATION_SECONDS)
        expect(gone, f"after Remove was confirmed, ~/.udeck/plugins/{UPTIME} is still there")
        _expect_it_in_the_trash(machine, token, "Remove")
    finally:
        scene.close()


def check_an_update_ends_a_running_action(machine, check_dir, lab):
    """An update pressed while the card's action runs ends the action first, and only then replaces the folder.

    The fixture's card has one action, **Hold** (`hold.sh`), which runs until it
    is ended and writes down, five times a second, whether the manifest at its
    plugin's place is still the one it started with — and, on `SIGTERM`, that it
    was ended. It is pressed on the card, and then **Update** is pressed in
    Settings while it runs. uDeck quiets the plugin (Q117): the action is given
    as long as a poll could take, then its process group is ended, and the
    folder is swapped after that (`DeckModel.quiet`, `PluginQuiet.quiet`).

    **Red for**: an update that swaps the folder while the action is still
    running in it (the action writes "changed under it"), and one that never
    ends the action (it is still running afterwards, or the update does not
    happen).
    """
    scene = _prepare(machine, check_dir, lab, main="c1", updates_itself=False)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        machine.ssh.run(f"rm -f {HOLD_LOG}", "clearing the action's own log")
        _allow_and_read_the_card(scene, UPTIME, "before the action")

        scene.github.tell("moving main to c2", main="c2")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        _press(machine, "catalogue.checkNow", "pressing Check now")
        offer = _wait_until(machine, f"plugin.{UPTIME}.offer", lambda said: said == AVAILABLE_1_1_0, OPERATION_SECONDS)
        if offer != AVAILABLE_1_1_0:
            raise CheckFailed(f"after Check now, with main at c2, {UPTIME}'s row says {offer!r}, not {AVAILABLE_1_1_0!r}")

        _hold_on_the_card(scene, "before the update")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        record = _operate(scene, f"plugin.{UPTIME}.update", "updating uptime while Hold runs",
                          lambda r: r and r.get("version") == "1.1.0")  # fmt: skip
        # The action looks at its folder five times a second, so it is given
        # time to have seen a swap made under it — and it ends within that time
        # only if something ended it, which is the other half of the verdict.
        # Read at once, a swap under it 0.3 s before could go unwritten
        # (measured: a uDeck that swapped without ending it read as "started"
        # and nothing more, .build/e2e/20260929-122337Z).
        _wait_for_disk(machine, lambda: not _hold_is_running(machine), NOTICED_SECONDS)
        said = _hold_log(machine)
        try:
            (check_dir / "hold.log").write_text(said)
        except OSError:
            pass
        expect(record is not None, f"with Hold running, Update did not put 1.1.0 in place; the action's log: {said[:300]!r}")
        expect(
            "changed under it" not in said,
            f"the folder was replaced while the action was still running in it: {said[:300]!r}",
        )
        expect("ended" in said, f"the update replaced the folder and the action was never ended: {said[:300]!r}")
        expect(not _hold_is_running(machine), f"the action is still running after the update: {said[:300]!r}")
    finally:
        scene.close()


def check_linked_folder(machine, check_dir, lab):
    """A link in `~/.udeck/plugins` to a working copy elsewhere is a plugin: its card comes, an edit there reaches it, writing into it does not stop its polls, and **Remove** takes the link alone.

    In Settings its row is marked **Linked** and says where the link leads, and
    **Remove** says first that only the link goes (Q125).

    The lab makes a plugin of its own in `~/udeck-e2e-work/linked-card` — a
    working copy beside a `.git`, a `.env` with a token of its own, files named
    like uDeck's `installed.json` and `cache/`, and a link inside it — and links
    it in while uDeck is not running, as `udeck-plugin link` would. Placed on an
    empty tab and allowed, its card has to come and say `first`. Then the
    manifest *in the working copy* is changed to run another producer, which
    says `second`: only a uDeck that watches where the link leads reads the
    manifest again, so the card saying `second` is the watch working, not just
    the next run. Then, the panel still open and the plugin polled every
    `TOUCHED_INTERVAL` seconds, a file in the working copy is touched every
    `TOUCH_EVERY` seconds for `TOUCHES` touches: the plugin's own count of its
    runs, in uDeck's cache of it, has to go up by `MINIMUM_RUNS_WHILE_TOUCHED`
    at least. Then **Remove**, and the oracle is the disk: the link gone,
    uDeck's own cache of the plugin gone, and the working copy — every name,
    every byte, the link inside it — exactly as it was, and its `.env` not in
    the Trash.

    **Red for**: a uDeck that skips a link (no card), that does not watch the
    folder a link leads to (the card keeps saying `first`), that starts a
    plugin's interval over on every change in the working copy (no run while
    it is touched), that does not say a plugin is linked or warns of a folder
    deleted where only a link goes, or whose removal goes through the link (the
    working copy changed, emptied or in the Trash).
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        token = _a_working_copy(machine)
        machine.ssh.run(
            f"mkdir -p {UDECK_HOME}/plugins && ln -s {WORK}/{LINKED_CARD} {UDECK_HOME}/plugins/{LINKED_CARD}",
            "linking the working copy into uDeck",
        )
        _place(scene, LINKED_CARD)
        card = _allow_and_read_the_card(scene, LINKED_CARD, "through the link")
        expect(card.get(VERSION_ROW) == "first", f"{LINKED_CARD}'s card, through the link, says {card}, not version first")

        _write_into_the_working_copy(machine, "run2.sh", _card_script("second"), executable=True)
        _write_into_the_working_copy(machine, "manifest.json", _linked_manifest("./run2.sh"))
        # Open, so that the plugin is polled: a panel out of sight runs nothing.
        _open_the_panel(machine, "opening the panel after the edit")
        card = _read_the_card(scene, LINKED_CARD, "after the edit", lambda card: card.get(VERSION_ROW) == "second")
        expect(card.get(VERSION_ROW) == "second", f"after its manifest was changed in the working copy, the card says {card}")

        _write_into_the_working_copy(machine, "manifest.json", _linked_manifest("./run2.sh", interval=TOUCHED_INTERVAL))
        before = _runs_counted(machine, "before the touches")
        machine.ssh.run(
            f"for i in $(seq {TOUCHES}); do touch {WORK}/{LINKED_CARD}/touched; sleep {TOUCH_EVERY}; done",
            "touching the working copy while the panel is open",
            seconds=TOUCHES * TOUCH_EVERY + 60,
        )
        after = _runs_counted(machine, "after the touches")
        # Still open, or the count says nothing: a panel out of sight polls nothing.
        _panel_texts(machine, "reading the panel after the touches")
        try:
            (check_dir / "runs-while-touched.txt").write_text(
                f"interval {TOUCHED_INTERVAL} s, touched every {TOUCH_EVERY} s {TOUCHES} times: runs {before} -> {after}\n"
            )
        except OSError:
            pass
        expect(
            after - before >= MINIMUM_RUNS_WHILE_TOUCHED,
            f"polled every {TOUCHED_INTERVAL} s, the plugin ran {after - before} times while its working copy was "
            f"touched every {TOUCH_EVERY} s for {TOUCHES * TOUCH_EVERY} s",
        )
        _put_the_panel_away(machine, "after the edit")

        before = _fingerprint(machine, "before the removal")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        # Settings says it is a link and where it leads (Q125), and Remove says
        # first that only the link goes.
        mark = _wait_until(machine, f"plugin.{LINKED_CARD}.mark", lambda said: said == LINKED_MARK, NOTICED_SECONDS)
        leads = ui.reads(machine, f"plugin.{LINKED_CARD}.linkedTo", "reading where the link leads")
        _keep_the_pane(machine, check_dir, lab, "the-linked-row.txt")
        expect(mark == LINKED_MARK, f"the linked plugin's row is marked {mark!r}, not {LINKED_MARK!r}")
        expect(leads is not None and leads.endswith(f"{WORK.removeprefix('~/')}/{LINKED_CARD}: uDeck runs the plugin from there"),
               f"the linked plugin's row says it leads to {leads!r}")
        _press(machine, f"plugin.{LINKED_CARD}.remove", "pressing Remove")
        warning = _wait_until(machine, f"plugin.{LINKED_CARD}.confirmText", bool, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-warning-before-removing-the-link.txt")
        expect(
            warning is not None and ONLY_THE_LINK in warning and f"{WORK.removeprefix('~/')}/{LINKED_CARD}" in warning
            and "Trash" not in warning,
            f"before removing a link, Remove said {warning!r}; it has to say {ONLY_THE_LINK!r}, name the folder, and not the Trash",
        )
        _press(machine, f"plugin.{LINKED_CARD}.confirm", "confirming the removal")
        link = f"{UDECK_HOME}/plugins/{LINKED_CARD}"
        gone = _wait_for_disk(machine, lambda: machine.ssh.ask(f"test -L {link} || test -e {link}", "looking for the link").returncode != 0,
                              OPERATION_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "after-the-removal.txt")
        expect(gone, f"after Remove, {link} is still there")
        after = _fingerprint(machine, "after the removal")
        try:
            (check_dir / "working-copy-before.txt").write_text(before)
            (check_dir / "working-copy-after.txt").write_text(after)
        except OSError:
            pass
        expect(after == before, f"Remove changed the working copy the link led to; before:\n{before[:600]}\nafter:\n{after[:600]}")
        looked = machine.ssh.ask(f"grep -rl {token} ~/.Trash", "looking in the Trash")
        if looked.returncode > 1:
            raise LabError("looking in the Trash", f"the guest's Trash could not be read: {looked.stderr.strip()!r}")
        expect(not looked.stdout.split(), f"the working copy's .env is in the Trash after Remove: {looked.stdout.split()}")
        expect(not _exists(machine, f"{UDECK_HOME}/cache/{LINKED_CARD}"), f"after Remove, uDeck's cache/{LINKED_CARD} is still there")
        expect(
            LINKED_CARD not in ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}),
            f"a linked folder is in installed.json: {_read_json(machine, INSTALLED)!r}",
        )
    finally:
        scene.close()


def check_link_a_folder(machine, check_dir, lab):
    """**Link a folder…** links a free id at once, and over an installed plugin only after it says what becomes of the copy.

    Driven the way a person drives it: the button in Settings → Plugins opens
    the system's folder panel, and the folder is chosen in it by typing its
    path (`ui.choose_folder`). First a working copy whose id nothing has:
    linked at once, and the row says **Linked**. Then one with `uptime`'s id,
    over the `uptime` installed from the catalogue a moment before: nothing
    happens until the warning has said that the installed copy is deleted —
    it is exactly what uDeck installed. The warning is held to what it said:
    the working copy's id changed to `link-me` while it is up, **Link** warns of
    `link-me` — a link elsewhere now — and touches neither; the id back to
    `uptime`, **Link** warns of `uptime` again. Once that is confirmed,
    `plugins/uptime` is a link to the working copy, `installed.json` no longer
    has `uptime`, and the working copy is byte for byte as it was.

    **Red for**: a Settings with no way to link a folder, a link made over an
    installed plugin without a word, a warning that says something else than
    what is done, a confirmation that acts on an id it did not name, and a link
    that writes into the folder it leads to.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        free = f"{WORK}/{LINK_ME}"
        _a_plugin_folder(machine, free, _manifest(LINK_ME, "./run.sh"), {"run.sh": _card_script("free")})
        ui.plugins_pane(machine, "opening Settings → Plugins")
        chosen = _link_through_settings(scene, free, "a free id")
        said = _wait_until(machine, "plugins.linkFolder.outcome", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "after-linking-a-free-id.txt")
        expect(said is not None and said.startswith(LINKED_TO.format(id=LINK_ME)),
               f"Link a folder… on {chosen} said {said!r}, not {LINKED_TO.format(id=LINK_ME)!r}…")
        expect(_link_leads(machine, LINK_ME) == chosen,
               f"after Link a folder…, plugins/{LINK_ME} leads to {_link_leads(machine, LINK_ME)!r}, not {chosen!r}")
        mark = _wait_until(machine, f"plugin.{LINK_ME}.mark", lambda said: said == LINKED_MARK, NOTICED_SECONDS)
        expect(mark == LINKED_MARK, f"the plugin linked through Settings is marked {mark!r}")

        _install(scene, UPTIME, pane_open=True)
        installed = _installed_tree(machine)
        over = f"{WORK}/{UPTIME_WORK}"
        machine.ssh.run(f"rm -rf {over} && mkdir -p {WORK} && cp -R {UDECK_HOME}/plugins/{UPTIME} {over} && "
                        f"printf 'TOKEN={uuid.uuid4().hex}\\n' > {over}/.env", "making a working copy of uptime")
        before = _fingerprint(machine, "before the link over uptime", folder=over)
        chosen = _link_through_settings(scene, over, "over the installed uptime")
        warning = _wait_until(machine, "plugins.linkFolder.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-warning-before-linking-over-uptime.txt")
        expect(
            warning is not None and OVER_THE_INSTALLED.format(id=UPTIME, repository=config.PLUGINS_REPOSITORY) in warning
            and DELETES_THE_COPY in warning,
            f"Link a folder… over the installed {UPTIME} said {warning!r} first; it has to say "
            f"{OVER_THE_INSTALLED.format(id=UPTIME, repository=config.PLUGINS_REPOSITORY)!r}… {DELETES_THE_COPY!r}",
        )
        expect(_link_leads(machine, UPTIME) is None and _installed_tree(machine) == installed,
               "the installed uptime changed before the warning was confirmed")

        # The warning is held to what it said (ShownPlace): the id changed under it.
        free_leads = _link_leads(machine, LINK_ME)
        manifest = f"{over}/manifest.json"
        kept = f"{WORK}/{UPTIME_WORK}-manifest.json"
        machine.ssh.run(f"cp {manifest} {kept} && sed -i '' 's/\"id\": *\"{UPTIME}\"/\"id\": \"{LINK_ME}\"/' {manifest} "
                        f"&& grep -q '\"{LINK_ME}\"' {manifest}", f"changing the working copy's id to {LINK_ME}")
        _press(machine, "plugins.linkFolder.confirm", f"pressing Link on the warning about {UPTIME}, the id now {LINK_ME}")
        again = _wait_until(machine, "plugins.linkFolder.confirmText",
                            lambda said: bool(said) and said.startswith(OVER_A_LINK.format(id=LINK_ME)), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-warning-after-the-id-changed.txt")
        expect(again is not None and again.startswith(OVER_A_LINK.format(id=LINK_ME)),
               f"Link pressed on the warning about {UPTIME}, the id {LINK_ME} now, said {again!r}; it has to warn of "
               f"{OVER_A_LINK.format(id=LINK_ME)!r}…")
        expect(_link_leads(machine, LINK_ME) == free_leads and _link_leads(machine, UPTIME) is None
               and _installed_tree(machine) == installed,
               f"Link on a warning that no longer said what was there changed something: plugins/{LINK_ME} leads to "
               f"{_link_leads(machine, LINK_ME)!r}, plugins/{UPTIME} to {_link_leads(machine, UPTIME)!r}")
        machine.ssh.run(f"cp {kept} {manifest} && rm -f {kept}", f"putting the working copy's id back to {UPTIME}")
        _press(machine, "plugins.linkFolder.confirm", f"pressing Link on the warning about {LINK_ME}, the id {UPTIME} again")
        warning = _wait_until(machine, "plugins.linkFolder.confirmText",
                              lambda said: bool(said) and said.startswith(f"{UPTIME} is installed"), NOTICED_SECONDS)
        expect(warning is not None and DELETES_THE_COPY in warning, f"with the id back, the warning says {warning!r}")
        expect(_link_leads(machine, UPTIME) is None and _installed_tree(machine) == installed,
               "the installed uptime changed before the warning about it was confirmed")

        _press(machine, "plugins.linkFolder.confirm", "confirming the link over uptime")
        linked = _wait_for_disk(machine, lambda: _link_leads(machine, UPTIME) == chosen, OPERATION_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "after-linking-over-uptime.txt")
        expect(linked, f"after the link over uptime was confirmed, plugins/{UPTIME} leads to {_link_leads(machine, UPTIME)!r}")
        expect(UPTIME not in ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}),
               f"a linked folder is in installed.json: {_read_json(machine, INSTALLED)!r}")
        after = _fingerprint(machine, "after the link over uptime", folder=over)
        expect(after == before, f"linking changed the working copy:\n{before[:600]}\nafter:\n{after[:600]}")
    finally:
        scene.close()


def check_run_log_switch(machine, check_dir, lab):
    """**Keep a run log for linked folders**, switched on in Settings, writes every run of a linked plugin into `logs/<id>.log`.

    A linked plugin of the lab's own says something on standard error every
    run. Placed, allowed, run: with the switch as uDeck ships it there is no
    log. Switched on in Settings → Plugins — which `settings.json` has to say —
    and polled with the panel open, its log has entries, each saying how the run
    ended and what it came to, with the stderr under it; and **Show the logs**
    is offered.

    **Red for**: no switch, a switch that writes nothing, a log written while it
    is off, an entry without the run's stderr.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        folder = f"{WORK}/{LOGGED}"
        _a_plugin_folder(machine, folder, _manifest(LOGGED, "./run.sh", interval=RUN_LOG_INTERVAL),
                         {"run.sh": _card_script("logged", stderr=LOGGED_SAYS)})
        _link_by_hand(machine, folder, LOGGED)
        _place(scene, LOGGED)
        _allow_and_read_the_card(scene, LOGGED, "before the switch")
        log = f"{UDECK_HOME}/logs/{LOGGED}.log"
        expect(not _exists(machine, log), f"with the run log off, as uDeck ships, {log} was written")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        switch = ui.find(machine, "plugins.runLog", "finding the run log's switch")
        if switch is None:
            raise CheckFailed("Settings → Plugins has no run log switch (plugins.runLog)")
        machine.click(*switch.middle, "switching the run log on")
        saved = app.wait_for_settings(machine, "reading settings.json", lambda said: (said or {}).get("linkedFolderRunLog") is True)
        expect((saved or {}).get("linkedFolderRunLog") is True, f"after the switch, settings.json says {saved!r}")
        _open_the_panel(machine, "opening the panel, so that the plugin runs")
        written = _wait_for_disk(machine, lambda: len(_log_entries(machine, log)) >= RUN_LOG_ENTRIES, RUN_LOG_SECONDS)
        _put_the_panel_away(machine, "after the runs")
        text = machine.ssh.ask(f"cat {log} 2>/dev/null || true", "reading the run log").stdout
        try:
            (check_dir / f"{LOGGED}.log").write_text(text)
        except OSError:
            pass
        entries = _log_entries(machine, log)
        expect(written, f"{RUN_LOG_SECONDS}s after the switch, {log} has {len(entries)} entries: {text[:400]!r}")
        expect(all(" s: exit status 0; a card" in entry for entry in entries), f"the entries are {entries}")
        expect(f"  | {LOGGED_SAYS}" in text, f"the run log does not carry the run's stderr: {text[:400]!r}")
        ui.plugins_pane(machine, "opening Settings → Plugins again")
        shown = ui.wait_for(machine, "plugins.runLog.show", "waiting for Show the logs", seconds=NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-run-log-switched-on.txt")
        expect(shown is not None, "with a run log written, Settings offers no Show the logs")
    except NotThere as error:
        raise CheckFailed(f"Settings does not offer Show the logs once a run log is written: {error.reason}") from None
    finally:
        scene.close()


def check_failed_run_on_a_fresh_card(machine, check_dir, lab):
    """A run that fails while the card is fresh is said on the card at once — the dot and one line — and gone after the next good run.

    A linked plugin of the lab's own whose card lasts `FLAKY_TTL` seconds, and
    which fails — exit 3, a line on stderr — while a file named `fail` is in
    its folder. Placed, allowed, its card is read; then `fail` is put there with
    the panel open, and within a few runs the card, its values still shown,
    has the dot beside its name and the line "Last run failed at …: the producer
    exited with status 3" and "showing values from …". Settings → Plugins, on
    its card, says the same last run and the end of its stderr. `fail` taken
    away, the panel opened again runs it, and the dot and the line are gone.
    The panel in the screenshot has its own four buttons — refresh, Settings,
    send away, fill the screen — and no density button.

    **Red for**: a card that looks healthy while its producer fails, a dot or a
    line that stays after the plugin recovers, Settings without the stderr, and
    a panel with a button it should not have or without one it should.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        folder = f"{WORK}/{FLAKY}"
        _a_plugin_folder(machine, folder, _manifest(FLAKY, "./run.sh", interval=FLAKY_INTERVAL),
                         {"run.sh": _card_script("steady", ttl=FLAKY_TTL, fail_when=FAIL, says=FLAKY_SAYS)})
        _link_by_hand(machine, folder, FLAKY)
        _place(scene, FLAKY)
        _allow_and_read_the_card(scene, FLAKY, "before it fails")

        _open_the_panel(machine, "opening the panel before the failure")
        machine.ssh.run(f"touch {folder}/{FAIL}", "making the plugin fail")
        failed = _wait_for_the_card(machine, lambda found, texts: found.get(f"card.{FLAKY}.failedDot") is not None
                                    and any(text.startswith(LAST_RUN_FAILED) for text in texts), CARD_SECONDS)
        machine.screenshot(check_dir, "the failed run on the fresh card")
        dump, texts = failed
        _keep(check_dir, "the-card-with-the-failed-run.txt", dump + "\n---\n" + "\n".join(texts))
        line = next((text for text in texts if text.startswith(LAST_RUN_FAILED)), None)
        expect(_identified(dump, f"card.{FLAKY}.failedDot"), f"the fresh card of a plugin that failed has no dot: {texts}")
        expect(line is not None and line.endswith(EXITED_3), f"the fresh card says {line!r} of the failed run: {texts}")
        expect(any(text.startswith(VALUES_FROM) for text in texts), f"the card does not say when its values are from: {texts}")
        expect(RUNS in texts, f"the card's values are gone while it is still fresh: {texts}")
        buttons = tuple(sorted(row.identifier for row in ui.controls(dump) if row.identifier.startswith("panel.")))
        expect(buttons == PANEL_BUTTONS, f"the panel's own buttons are {buttons}, not {PANEL_BUTTONS} — no density button")

        _put_the_panel_away(machine, "after the failure")
        ui.plugins_pane(machine, "opening Settings → Plugins on the failed run")
        last = _wait_until(machine, f"plugin.{FLAKY}.lastRun", lambda said: bool(said), NOTICED_SECONDS)
        stderr = ui.reads(machine, f"plugin.{FLAKY}.stderr", "reading the end of its stderr")
        _keep_the_pane(machine, check_dir, lab, "settings-on-the-failed-run.txt")
        expect(last is not None and last.startswith("Last run ") and last.endswith(f"a failure: {EXITED_3}"),
               f"Settings says of the last run {last!r}")
        expect(stderr is not None and FLAKY_SAYS in stderr, f"Settings shows the end of its stderr as {stderr!r}")

        machine.ssh.run(f"rm -f {folder}/{FAIL}", "letting the plugin recover")
        _open_the_panel(machine, "opening the panel after the recovery")
        recovered = _wait_for_the_card(machine, lambda found, texts: found.get(f"card.{FLAKY}.failedDot") is None
                                       and not any(text.startswith(LAST_RUN_FAILED) for text in texts) and RUNS in texts,
                                       CARD_SECONDS, expect_it=False)
        machine.screenshot(check_dir, "the card after the next good run")
        dump, texts = recovered
        _keep(check_dir, "the-card-after-the-recovery.txt", dump + "\n---\n" + "\n".join(texts))
        expect(not _identified(dump, f"card.{FLAKY}.failedDot")
               and not any(text.startswith(LAST_RUN_FAILED) for text in texts),
               f"after a good run, the card still says the run failed: {texts}")
        _put_the_panel_away(machine, "after the recovery")
    finally:
        scene.close()


def check_install_command(machine, check_dir, lab):
    """**Install command** links `~/.local/bin/udeck-plugin` to the command inside uDeck.app, which runs; **Remove command** takes the link alone.

    The command travels inside the bundle (`Contents/Helpers/udeck-plugin`,
    Scripts/make-app.sh), and the bundle's signature covers it: `codesign
    --verify --deep --strict` in the guest. Settings → Plugins says it is not
    installed; **Install command** makes the link — no password asked, the
    folder made — and `~/.local/bin/udeck-plugin --help` and `--version` run
    and answer; the row says it is installed, and what the guest's shell
    makes of `~/.local/bin`. **Remove command** takes the link and leaves the
    command in the bundle. A file of somebody else's put at that place is
    said to be there, and no button offers to replace it.

    **Red for**: a bundle without the command or with a broken seal, a link
    that leads elsewhere or does not run, a removal that takes more than the
    link, and anything of somebody else's replaced.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        verified = machine.ssh.ask(f"codesign --verify --deep --strict --verbose=2 {app.GUEST_APPLICATIONS}/{app.APP}",
                                   "verifying the bundle's signature in the guest")
        _keep(check_dir, "codesign.txt", verified.stdout + verified.stderr)
        expect(verified.returncode == 0, f"the bundle's signature does not hold: {verified.stderr.strip()[-400:]!r}")
        expect(machine.ssh.ask(f"test -x {COMMAND_IN_THE_BUNDLE}", "looking for the command in the bundle").returncode == 0,
               f"the bundle has no {COMMAND_IN_THE_BUNDLE}")
        machine.ssh.run(f"rm -rf ~/.local/bin/udeck-plugin", "making sure nothing is at the command's place")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        state = _wait_until(machine, "command.state", lambda said: bool(said), NOTICED_SECONDS)
        expect(state is not None and state.startswith(NOT_INSTALLED), f"before Install command, the row says {state!r}")
        _press(machine, "command.install", "pressing Install command")
        made = _wait_for_disk(machine, lambda: _link_leads(machine, None, path=COMMAND_LINK, resolve=False) == COMMAND_IN_THE_BUNDLE,
                              OPERATION_SECONDS)
        expect(made, f"after Install command, {COMMAND_LINK} leads to {_link_leads(machine, None, path=COMMAND_LINK, resolve=False)!r}")
        helped = machine.ssh.ask(f"{COMMAND_LINK} --help", "running the command through the link")
        version = machine.ssh.ask(f"{COMMAND_LINK} --version", "asking the command its version")
        _keep(check_dir, "the-command-runs.txt", f"$ {COMMAND_LINK} --help -> {helped.returncode}\n{helped.stdout}\n"
              f"$ {COMMAND_LINK} --version -> {version.returncode}\n{version.stdout}{version.stderr}")
        expect(helped.returncode == 0 and helped.stdout.startswith(COMMAND_USAGE),
               f"{COMMAND_LINK} --help ended {helped.returncode}: {helped.stdout[:200]!r} {helped.stderr[:200]!r}")
        expect(version.returncode == 0 and version.stdout.startswith("udeck-plugin "),
               f"{COMMAND_LINK} --version said {version.stdout!r}")
        state = _wait_until(machine, "command.state", lambda said: bool(said) and said.startswith(INSTALLED_COMMAND), NOTICED_SECONDS)
        shell = _wait_until(machine, "command.shell", lambda said: bool(said), NOTICED_SECONDS)
        line = ui.reads(machine, "command.line", "reading the line the shell is told to add")
        _keep_the_pane(machine, check_dir, lab, "the-command-installed.txt")
        expect(state is not None and state.startswith(INSTALLED_COMMAND), f"after Install command, the row says {state!r}")
        expect(shell is not None and shell.startswith(SHELL_SAYS), f"what the shell finds is said as {shell!r}")
        if shell is not None and shell.startswith(SHELL_SAYS[1]):
            expect(line == ZSH_LINE, f"the guest's zsh is told to add {line!r}, not {ZSH_LINE!r}")

        _press(machine, "command.remove", "pressing Remove command")
        gone = _wait_for_disk(machine, lambda: not _exists(machine, COMMAND_LINK) and not machine.ssh.ask(
            f"test -L {COMMAND_LINK}", "looking for the link").returncode == 0, OPERATION_SECONDS)
        expect(gone, f"after Remove command, {COMMAND_LINK} is still there")
        expect(machine.ssh.ask(f"test -x {COMMAND_IN_THE_BUNDLE}", "looking in the bundle").returncode == 0,
               "Remove command took the command out of the bundle")

        machine.ssh.run(f"printf '#!/bin/sh\\necho mine\\n' > {COMMAND_LINK} && chmod 755 {COMMAND_LINK}",
                        "putting a command of somebody else's at that place")
        ui.click(machine, "section.general", "leaving Plugins")
        ui.plugins_pane(machine, "opening Settings → Plugins on somebody else's file")
        state = _wait_until(machine, "command.state", lambda said: bool(said) and NOT_UDECKS in said, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "somebody-elses-command.txt")
        expect(state is not None and NOT_UDECKS in state, f"over a file of somebody else's, the row says {state!r}")
        expect(ui.element(dump, "command.install") is None, "Install command is offered over a file of somebody else's")
        mine = machine.ssh.ask(f"cat {COMMAND_LINK}", "reading somebody else's file").stdout
        expect(mine == "#!/bin/sh\necho mine\n", f"somebody else's file was changed: {mine!r}")
    finally:
        try:
            machine.ssh.ask(f"rm -f {COMMAND_LINK}", "taking the lab's file away")
        except LabError:
            pass
        scene.close()


def check_search_path_field(machine, check_dir, lab):
    """**Where to look for commands** changes where a bare command is found, from the next run and without a restart.

    A linked plugin of the lab's own runs `lab-greet`, a bare name found in
    neither of the default folders: its window says it will not run. Two
    folders of the lab's own each hold a `lab-greet` that says which folder it
    is. Added in Settings — **＋ Add a folder…**, the folder chosen in the
    system's panel — the first is at the top of the list, `settings.json` has
    it, and the card, allowed, says `a`; the second added is above it, and the
    card says `b`; moved down with **↓**, `a` again. **Restore the defaults**
    puts the default list back.

    **Red for**: a field that does not change what runs, a change that needs a
    restart, and a list that is not what settings.json says.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        step = "making the lab's two folders of commands"
        machine.ssh.run(f"rm -rf {TOOLS} && mkdir -p {TOOLS}/a {TOOLS}/b", step)
        for which in ("a", "b"):
            _write_file(machine, f"{TOOLS}/{which}/{GREET}", _card_script(which), executable=True)
        folder = f"{WORK}/{GREETER}"
        _a_plugin_folder(machine, folder, _manifest(GREETER, GREET), {})
        _link_by_hand(machine, folder, GREETER)
        _place(scene, GREETER)
        _open_the_panel(machine, "opening the panel on a command not found")
        missing = _wait_until(machine, f"window.{GREETER}.missing", lambda text: text is not None, NOTICED_SECONDS,
                              window=ui.PANEL, present=True)
        texts = _panel_texts(machine, "reading the panel with the command not found")
        machine.screenshot(check_dir, "the command not found")
        _keep(check_dir, "the-command-not-found.txt", "\n".join(texts))
        expect(missing is not None and any(f"{GREET} was not found on" in text for text in texts),
               f"with {GREET} on no folder of the search path, the window says {texts}")
        _put_the_panel_away(machine, "before Settings")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        first = _add_a_folder(scene, f"{TOOLS}/a", "the first folder")
        saved = app.wait_for_settings(machine, "reading settings.json", lambda said: ((said or {}).get("pluginExecutableSearchPath") or [""])[0] == first)
        expect(((saved or {}).get("pluginExecutableSearchPath") or [""])[0] == first,
               f"after the folder was added, settings.json says {saved!r}")
        dump = _keep_the_pane(machine, check_dir, lab, "the-first-folder-added.txt")
        shown = [ui.says(ui.element(dump, f"searchPath.folder.{index}")) for index in range(2)]
        expect(shown[0].endswith("udeck-e2e-tools/a") and shown[1] == "/usr/local/bin",
               f"the list's first two folders read {shown}")
        card = _allow_and_read_the_card(scene, GREETER, "with the first folder added")
        expect(card.get(VERSION_ROW) == "a", f"with {first} first, the card says {card}")

        ui.plugins_pane(machine, "opening Settings → Plugins again")
        second = _add_a_folder(scene, f"{TOOLS}/b", "the second folder")
        _keep_the_pane(machine, check_dir, lab, "both-folders-added.txt")
        _open_the_panel(machine, "opening the panel with the second folder first")
        card = _read_the_card(scene, GREETER, "with the second folder first", lambda card: card.get(VERSION_ROW) == "b")
        expect(card.get(VERSION_ROW) == "b", f"with {second} first, the card says {card}")
        _put_the_panel_away(machine, "before moving it down")

        ui.plugins_pane(machine, "opening Settings → Plugins to move it")
        _press(machine, "searchPath.row.0", "choosing the first folder")
        _press(machine, "searchPath.down", "moving it down")
        saved = app.wait_for_settings(machine, "reading settings.json", lambda said: ((said or {}).get("pluginExecutableSearchPath") or [""])[:2] == [first, second])
        expect(((saved or {}).get("pluginExecutableSearchPath") or [])[:2] == [first, second],
               f"after ↓, settings.json says {saved!r}")
        _open_the_panel(machine, "opening the panel with the first folder first again")
        card = _read_the_card(scene, GREETER, "with the first folder first again", lambda card: card.get(VERSION_ROW) == "a")
        expect(card.get(VERSION_ROW) == "a", f"with {first} moved back to the top, the card says {card}")
        _put_the_panel_away(machine, "before restoring the defaults")

        ui.plugins_pane(machine, "opening Settings → Plugins to restore the defaults")
        _press(machine, "searchPath.restore", "pressing Restore the defaults")
        saved = app.wait_for_settings(machine, "reading settings.json", lambda said: first not in ((said or {}).get("pluginExecutableSearchPath") or [first]))
        _keep_the_pane(machine, check_dir, lab, "the-defaults-restored.txt")
        expect(first not in ((saved or {}).get("pluginExecutableSearchPath") or [first])
               and second not in ((saved or {}).get("pluginExecutableSearchPath") or [second]),
               f"after Restore the defaults, settings.json says {saved!r}")
    finally:
        scene.close()


def check_screens_in_russian(machine, check_dir, lab):
    """Every new part of Settings → Plugins and the failed run on a card, with uDeck in Russian.

    uDeck is set to Russian before it starts (`language` in `settings.json`,
    the guest stays English), and the lab walks what C2b added and keeps a
    screenshot of each — for a person to read: the **Linked** row and the
    warning before removing a link, **Link a folder…** over an installed plugin
    and its warning, the run log switch, **Where to look for commands**,
    **Install command**, the last run on its card, and a failed run on a
    fresh card. Each is found by its identifier, and its words are uDeck's
    Russian ones (Russian.swift) — why the run failed too, on the card and in
    the last run, whose seconds are written with a comma; nothing is confirmed.

    Then two warnings C2b2's review changed: **Link a folder…** over a link,
    which names the folder chosen and the folder the link leads to both from
    `~`; and **Update** over a link put where the installed `uptime` was, which
    says first that only the link goes, as **Replace…** says it — it used to
    take the link away without a word.

    **Red for**: a part that is not there in Russian, or that says it in
    English; a warning that writes a folder as `/Users/…`; **Update** over a
    link without that warning.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False, updates_itself=False)
    ru = ui.RUSSIAN
    window = ru.settings_window
    try:
        machine.ssh.run(f"mkdir -p {UDECK_HOME}", "making uDeck's folder")
        # Updates by themselves off, as `_prepare` leaves them: main moves to c2 below.
        _write(machine, SETTINGS, {"language": ru.code, "autoUpdateVerified": False}, "setting uDeck's language to Russian")
        folder = f"{WORK}/{FLAKY}"
        _a_plugin_folder(machine, folder, _manifest(FLAKY, "./run.sh", interval=FLAKY_INTERVAL),
                         {"run.sh": _card_script("steady", ttl=FLAKY_TTL, fail_when=FAIL, says=FLAKY_SAYS)})
        _link_by_hand(machine, folder, FLAKY)
        _place(scene, FLAKY)
        _allow_and_read_the_card(scene, FLAKY, "in Russian")
        _open_the_panel(machine, "opening the panel before the failure")
        machine.ssh.run(f"touch {folder}/{FAIL}", "making the plugin fail")
        dump, texts = _wait_for_the_card(machine, lambda found, texts: found.get(f"card.{FLAKY}.failedDot") is not None
                                         and any(text.startswith(RU_LAST_RUN_FAILED) for text in texts), CARD_SECONDS)
        machine.screenshot(check_dir, "ru — a failed run on a fresh card")
        _keep(check_dir, "ru-card.txt", "\n".join(texts))
        line = next((text for text in texts if text.startswith(RU_LAST_RUN_FAILED)), None)
        expect(line is not None and line.endswith(RU_EXITED_3), f"the card in Russian says {line!r} of the failed run: {texts}")
        _put_the_panel_away(machine, "after the failure")

        ui.plugins_pane(machine, "opening Settings → Plugins in Russian", language=ru)
        _the_catalogue_read(scene, since=0, commit="c1")
        # The catalogue first: everything opened on the cards before it — a
        # warning — would only be in the way.
        _install(scene, UPTIME, pane_open=True, window=window)
        over = f"{WORK}/{UPTIME_WORK}"
        machine.ssh.run(f"rm -rf {over} && cp -R {UDECK_HOME}/plugins/{UPTIME} {over}", "making a working copy of uptime")
        _link_through_settings(scene, over, "over the installed uptime, in Russian", window=window)
        warning = _wait_until(machine, "plugins.linkFolder.confirmText", lambda said: bool(said), NOTICED_SECONDS, window=window)
        _keep_the_pane(machine, check_dir, lab, "ru-the-warning-before-linking-over-uptime.txt", window=window)
        expect(warning is not None and RU_OVER_THE_INSTALLED in warning, f"Link a folder… in Russian says {warning!r}")
        _press(machine, "plugins.linkFolder.cancel", "leaving it as it is", window=window)

        mark = _wait_until(machine, f"plugin.{FLAKY}.mark", lambda said: said == RU_LINKED_MARK, NOTICED_SECONDS, window=window)
        expect(mark == RU_LINKED_MARK, f"the linked row is marked {mark!r} in Russian")
        last = _wait_until(machine, f"plugin.{FLAKY}.lastRun", lambda said: bool(said), NOTICED_SECONDS, window=window)
        _keep_the_pane(machine, check_dir, lab, "ru-plugins-pane.txt", window=window)
        expect(last is not None and RU_A_FAILURE + RU_EXITED_3 in last and re.search(r"\d+,\d\d с", last) is not None
               and "the producer" not in last, f"the last run in Russian says {last!r}")
        _press(machine, f"plugin.{FLAKY}.remove", "pressing Remove", window=window)
        warning = _wait_until(machine, f"plugin.{FLAKY}.confirmText", lambda said: bool(said), NOTICED_SECONDS, window=window)
        _keep_the_pane(machine, check_dir, lab, "ru-the-warning-before-removing-the-link.txt", window=window)
        expect(warning is not None and RU_ONLY_THE_LINK in warning, f"the warning in Russian says {warning!r}")

        machine.ssh.run("rm -rf ~/.local/bin/udeck-plugin", "making sure nothing is at the command's place")
        _press(machine, "command.install", "pressing Install command", window=window)
        state = _wait_until(machine, "command.state", lambda said: bool(said) and said.startswith(RU_INSTALLED_COMMAND),
                            NOTICED_SECONDS, window=window)
        _wait_until(machine, "command.shell", lambda said: bool(said), NOTICED_SECONDS, window=window)
        dump = _keep_the_pane(machine, check_dir, lab, "ru-search-path-and-the-command.txt", window=window)
        expect(state is not None and state.startswith(RU_INSTALLED_COMMAND), f"the command's row in Russian says {state!r}")
        for part in ("plugins.runLog", "plugins.linkFolder", "searchPath.row.0", "searchPath.add", "searchPath.restore"):
            expect(ui.element(dump, part) is not None, f"Settings → Plugins in Russian has no {part}")
        _press(machine, "command.remove", "pressing Remove command", window=window)

        # Link a folder… over a link: a second working copy with flaky's id,
        # over the link to the first. Both folders are written from ~.
        again = f"{WORK}/{FLAKY}-again"
        machine.ssh.run(f"rm -rf {again} && cp -R {folder} {again} && rm -f {again}/{FAIL}",
                        "making a second working copy of flaky")  # fmt: skip
        _link_through_settings(scene, again, "over the link flaky, in Russian", window=window)
        over_a_link = RU_OVER_A_LINK.format(id=FLAKY)
        warning = _wait_until(machine, "plugins.linkFolder.confirmText",
                              lambda said: bool(said) and said.startswith(over_a_link), NOTICED_SECONDS, window=window)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "ru-the-warning-before-linking-over-a-link.txt", window=window)
        expect(warning is not None and warning.startswith(over_a_link) and "/Users/" not in warning,
               f"Link a folder… over a link in Russian says {warning!r}; both folders have to be written from ~")
        _press(machine, "plugins.linkFolder.cancel", "leaving the link as it is", window=window)

        # Update over a link: uptime's copy replaced by a link to a working
        # copy by hand, its update offered, Update pressed — the warning first.
        machine.ssh.run(f"rm -rf {UDECK_HOME}/plugins/{UPTIME} && ln -s {over} {UDECK_HOME}/plugins/{UPTIME}",
                        "putting a link where uptime's copy was")  # fmt: skip
        scene.github.tell("moving main to c2", main="c2")
        _press(machine, "catalogue.checkNow", "pressing Check now", window=window)
        offered = _wait_until(machine, f"plugin.{UPTIME}.update", lambda said: said is not None, OPERATION_SECONDS,
                              window=window, present=True)  # fmt: skip
        expect(offered is not None, f"with main at c2, {UPTIME}'s row offers no Update")
        if offered is not None:
            _press(machine, f"plugin.{UPTIME}.update", "pressing Update over the link", window=window)
            replacing = RU_REPLACING_A_LINK.format(id=UPTIME)
            warning = _wait_until(machine, f"plugin.{UPTIME}.confirmText",
                                  lambda said: bool(said) and said.startswith(replacing), NOTICED_SECONDS, window=window)  # fmt: skip
            _keep_the_pane(machine, check_dir, lab, "ru-the-warning-before-updating-over-a-link.txt", window=window)
            expect(warning is not None and warning.startswith(replacing) and "/Users/" not in warning,
                   f"Update over a link in Russian says {warning!r} first; it has to say {replacing!r}…")
            expect(_link_leads(machine, UPTIME) is not None, "Update over a link took the link away before its warning was confirmed")

        _the_screens_of_stage_3_in_russian(scene, window)
    finally:
        try:
            machine.ssh.ask("rm -f ~/.local/bin/udeck-plugin", "taking the command away")
        except LabError:
            pass
        scene.close()


def _the_screens_of_stage_3_in_russian(scene, window):
    """plugins.screens-in-russian's second half: stage 3's screens met along the way, in Russian, a screenshot of each.

    A uDeck of its own for it: ended, `~/.udeck` and the working copies of the
    first half taken away, the language Russian and **Update verified plugins
    by themselves** on, as uDeck ships, and the fake at `c1` with pull request
    #3, the branch `fix/uptime` and the forks — the scenes of the English
    checks, said in Russian, one after another:

    * **Обновился сам** — the verified `uptime` installed, `main` moved to
      `c2`, **Check now**, and its row says so of the 1.1.0 it put in place;
    * the link sheet — refused for `someone/elsewhere`, no fork, and its
      head, its **Не проверен** and its note for the fork's branch `x`, the
      branch `fix/uptime` and pull request #3;
    * the switch between copies — **Install** on the pull request's `uptime`
      over the verified 1.1.0 names both, **Switch to verified** names both the
      other way round, and **Back to** the pull request's copy names both again;
      `asks-nothing` installed beside it;
    * the **Не проверен** row — its mark and *запрос на слияние #3, коммит …* —
      and the catalogue row's *Здесь установлен из запроса на слияние #3: не
      проверен*;
    * the cards: both copies placed on one tab, each asks, `uptime`'s header
      **Не проверен** and its question saying where the code comes from, and
      `asks-nothing` *… ничего не просит, но его код не проверен*;
    * history rewritten — the pull request pushed again as `p2x`;
    * *не проверялся с …* — a read at launch with the reserve all that is left;
    * closed without being merged, and its catalogue row;
    * merged with changes, as `s2`, and its catalogue row;
    * merged with nothing offered — the same, **Official catalogue** switched off.

    Every sentence is read by the identifier the English checks read it by,
    and held to Russian.swift word for word (`test_check_plugins`). **Red
    for** a screen that is not there, or says it in English. Not every sentence
    stage 3 added is read here: a deleted branch, the link sheet's other
    answers and an update asking for different permissions, among others, are
    not (docs/plugin-repository.md, the row of this check).
    """
    machine, check_dir, lab = scene.machine, scene.check_dir, scene.lab
    official = config.PLUGINS_REPOSITORY
    pr3 = scene.github.commit("pr3")
    short = pr3[:7]
    ru = ui.RUSSIAN

    app.quit_app(machine, "ending uDeck before the screens of stage 3")
    machine.ssh.run(f"rm -rf {UDECK_HOME} {WORK} && mkdir -p {UDECK_HOME}", "taking away what the first half left")
    _write(machine, SETTINGS, {"language": ru.code}, "setting uDeck's language to Russian, updates by themselves on")
    scene.github.tell("the catalogue at c1, with pull request #3, the branch fix/uptime and the forks", main="c1",
                      pulls=PULLS, branches=BRANCHES, forks=FORKS, spent=0)  # fmt: skip
    before = _count(scene)
    app.launch(machine)
    _the_catalogue_read(scene, since=before, commit="c1")

    # Обновился сам.
    ui.plugins_pane(machine, "opening Settings → Plugins for the screens of stage 3", language=ru)
    _install(scene, UPTIME, pane_open=True, window=window)
    scene.github.tell("moving main to c2", main="c2")
    _press(machine, "catalogue.checkNow", "pressing Check now with main at c2, in Russian", window)
    said = _wait_until(machine, f"plugin.{UPTIME}.updatedByItself", lambda said: (said or "").startswith(RU_UPDATED_BY_ITSELF),
                       OPERATION_SECONDS, window)  # fmt: skip
    _keep_the_pane(machine, check_dir, lab, "ru-updated-by-itself.txt", window)
    expect((said or "").startswith(RU_UPDATED_BY_ITSELF),
           f"with main moved to c2, uptime's row in Russian says {said!r} of updating by itself, not {RU_UPDATED_BY_ITSELF!r}…")

    # The link sheet: a refusal, a fork's branch, a branch, a pull request.
    _, dump = _look_up(scene, NOT_A_FORK_LINK, "no fork in Russian", came_to="link.refused", window=window)
    refused = ui.says(ui.element(dump, "link.refused"))
    wanted = RU_NOT_A_FORK.format(repository=NOT_A_FORK, official=official)
    expect(refused == wanted, f"{NOT_A_FORK_LINK} is refused in Russian with {refused!r}, not {wanted!r}")
    _close_the_link_sheet(scene, "after the refusal in Russian", window)
    for link, label, head in (
        (FORK_LINK, "the fork's branch in Russian", RU_FORK_HEAD.format(name=FORK_BRANCH, fork=FORK, commit=short)),
        (BRANCH_LINK, "the branch in Russian", RU_BRANCH_HEAD.format(name=BRANCH, commit=short)),
    ):
        _, dump = _look_up(scene, link, label, window=window)
        _expect_the_sheet_in_russian(dump, head, link)
        _close_the_link_sheet(scene, f"after {label}", window)
    _, dump = _look_up(scene, PULL_LINK, "the pull request in Russian", window=window)
    _expect_the_sheet_in_russian(dump, RU_PULL_REQUEST_HEAD.format(number=PULL, commit=short), PULL_LINK)

    # The switch between copies, both ways.
    from_verified = RU_SWITCH_FROM_VERIFIED.format(id=UPTIME, old="1.1.0", repository=official, new="1.0.1", number=PULL,
                                                   commit=short)  # fmt: skip
    to_verified = RU_SWITCH_TO_VERIFIED.format(id=UPTIME, old="1.0.1", number=PULL, commit=short, new="1.1.0",
                                               repository=official)  # fmt: skip
    _a_warning_in_russian(scene, f"link.{UPTIME}", f"link.{UPTIME}.install", from_verified, "install-from-the-pull-request", window)
    record = _operate(scene, f"link.{UPTIME}.confirm", "confirming the switch to the pull request, in Russian",
                      lambda r: r is not None and (r.get("ref") or {}).get("kind") == "pr", window=window)  # fmt: skip
    expect(record is not None, f"the switch to the pull request was confirmed and installed.json says {_read_json(machine, INSTALLED)!r}")
    record = _operate(scene, f"link.{ASKS_NOTHING}.install", "installing asks-nothing from the pull request, in Russian",
                      lambda r: r is not None and (r.get("ref") or {}).get("kind") == "pr", ASKS_NOTHING, window)  # fmt: skip
    expect(record is not None, f"Install on asks-nothing put no record of it in installed.json: {_read_json(machine, INSTALLED)!r}")
    _close_the_link_sheet(scene, "after installing in Russian", window)
    _a_warning_in_russian(scene, f"plugin.{UPTIME}", f"plugin.{UPTIME}.switchToVerified", to_verified, "switch-to-verified", window)
    record = _operate(scene, f"plugin.{UPTIME}.confirm", "confirming Switch to verified, in Russian",
                      lambda r: r is not None and (r.get("ref") or {}).get("kind") == "default", window=window)  # fmt: skip
    expect(record is not None, f"Switch to verified was confirmed and installed.json says {_read_json(machine, INSTALLED)!r}")
    _a_warning_in_russian(scene, f"plugin.{UPTIME}", f"plugin.{UPTIME}.backTo", from_verified, "back-to-the-pull-request", window)
    record = _operate(scene, f"plugin.{UPTIME}.confirm", "confirming Back to the pull request's copy, in Russian",
                      lambda r: r is not None and (r.get("ref") or {}).get("kind") == "pr" and r.get("commit") == pr3,
                      window=window)  # fmt: skip
    expect(record is not None, f"Back to the pull request's copy was confirmed and installed.json says {_read_json(machine, INSTALLED)!r}")
    expect(record is None or record.get("pinned") is False,
           f"Back to the pull request's copy, from another line of history, pinned it: {record!r}")  # fmt: skip

    # The Не проверен row, and the catalogue row of the same id.
    mark = _wait_until(machine, f"plugin.{UPTIME}.mark", lambda said: said == RU_UNVERIFIED, NOTICED_SECONDS, window)
    dump = _keep_the_pane(machine, check_dir, lab, "ru-the-unverified-row.txt", window)
    source = ui.says(ui.element(dump, f"plugin.{UPTIME}.from"))
    wanted = RU_FROM_THE_PULL_REQUEST.format(number=PULL, commit=short)
    expect(mark == RU_UNVERIFIED and source == wanted,
           f"the pull request's uptime's row in Russian says {mark!r} · {source!r}, not {RU_UNVERIFIED!r} · {wanted!r}")
    state = ui.says(ui.element(dump, f"catalogue.{UPTIME}.state"))
    wanted = RU_INSTALLED_HERE_UNVERIFIED.format(number=PULL)
    expect(state == wanted, f"uptime's catalogue row in Russian says {state!r}, not {wanted!r}")
    _show_the_catalogue_row(scene, f"catalogue.{UPTIME}.state", "ru — the catalogue row of the pull request's copy", window)

    # The cards: Не проверен in the header, where the code comes from, and asks-nothing's question.
    _place_side_by_side(scene, (UPTIME, ASKS_NOTHING))
    _open_the_panel(machine, "opening the panel on the two copies of the pull request, in Russian")
    asks = RU_ASKS_NOTHING_UNVERIFIED.format(name=ASKS_NOTHING_NAME)
    asking = {f"consent.{plugin}.allow" for plugin in (UPTIME, ASKS_NOTHING)}
    dump, texts = _wait_for_the_card(machine, lambda found, texts: asking <= set(found) and any(asks in t for t in texts),
                                     CARD_SECONDS + NOTICED_SECONDS)  # fmt: skip
    machine.screenshot(check_dir, "ru — the cards of code nobody verified ask")
    _keep(check_dir, "ru-the-cards-ask.txt", "\n".join(texts) + "\n\n" + dump)
    _put_the_panel_away(machine, "after the cards in Russian")
    _the_cards_ask_in_russian(dump, texts, official)

    # History rewritten: pull request #3 pushed again as p2x, made on c1.
    ui.plugins_pane(machine, "opening Settings → Plugins after the cards, in Russian", language=ru)
    _move_the_pull_request(scene, "p2x", "pushing pull request #3 again as p2x, made on c1")
    _press(machine, "catalogue.checkNow", "pressing Check now after the push, in Russian", window)
    rewritten = RU_REWRITTEN.format(number=PULL)
    said = _wait_until(machine, f"plugin.{UPTIME}.rewritten", lambda said: said == rewritten, CATALOGUE_SECONDS, window)
    dump = _keep_the_pane(machine, check_dir, lab, "ru-history-rewritten.txt", window)
    expect(said == rewritten, f"pull request #3 was pushed again over what is installed, and its row in Russian says {said!r}")
    offer = ui.says(ui.element(dump, f"plugin.{UPTIME}.offer"))
    wanted = RU_CHANGED_STILL.format(number=PULL, version="1.0.1")
    expect(offer == wanted, f"beside the rewritten history the row in Russian offers {offer!r}, not {wanted!r}")

    # Не проверялся с …: a read at launch with the reserve all that is left asks nothing about the pull request.
    app.quit_app(machine, "ending uDeck before the reserve is all that is left")
    _age_the_catalogue(machine, AGED_DAYS)
    before = _count(scene)
    _leave_the_reserve(scene, "all but nine of the hour's requests spent elsewhere")
    app.launch(machine)
    heard = _the_launch_read(scene, before)
    asked = [r for r in heard if r.is_api and r.path == f"/api/repos/{official}/pulls/{PULL}"]
    expect(not asked, f"the read at launch, nobody asking, with the reserve all that was left, asked {described(asked)}")
    ui.plugins_pane(machine, "opening Settings → Plugins after the read within the reserve, in Russian", language=ru)
    unchecked = RU_NOT_CHECKED_SINCE.format(number=PULL)
    said = _wait_until(machine, f"plugin.{UPTIME}.notChecked", lambda said: (said or "").startswith(unchecked),
                       NOTICED_SECONDS, window)  # fmt: skip
    _keep_the_pane(machine, check_dir, lab, "ru-not-checked-since.txt", window)
    expect((said or "").startswith(unchecked), f"the read at launch left pull request #3 unasked, and its row in Russian says "
                                               f"{said!r}, not {unchecked!r}…")
    scene.github.tell("nothing spent elsewhere any more", spent=0)

    # Closed without being merged.
    scene.github.tell("closing pull request #3 without merging it", pulls={PULL: {**PULLS[PULL], "head": "p2x", "state": "closed"}})
    _press(machine, "catalogue.checkNow", "pressing Check now after the pull request was closed, in Russian", window)
    closed = RU_CLOSED_UNMERGED.format(number=PULL)
    said = _wait_until(machine, f"plugin.{UPTIME}.pullRequest", lambda said: said == closed, CATALOGUE_SECONDS, window)
    dump = _keep_the_pane(machine, check_dir, lab, "ru-closed.txt", window)
    expect(said == closed, f"pull request #3 was closed, and its row in Russian says {said!r}, not {closed!r}")
    state = ui.says(ui.element(dump, f"catalogue.{UPTIME}.state"))
    wanted = f"{RU_INSTALLED_HERE_UNVERIFIED.format(number=PULL)} — {RU_CATALOGUE_CLOSED}"
    expect(state == wanted, f"uptime's catalogue row in Russian says {state!r}, not {wanted!r}")
    _show_the_catalogue_row(scene, f"catalogue.{UPTIME}.state", "ru — the catalogue row of a closed pull request", window)

    # Merged with changes, as s2.
    _merge(scene, "s2", "squash-merging pull request #3 with uptime made 1.0.2")
    _press(machine, "catalogue.checkNow", "pressing Check now after the merge, in Russian", window)
    merged = RU_MERGED_DIFFERS.format(number=PULL)
    said = _wait_until(machine, f"plugin.{UPTIME}.pullRequest", lambda said: said == merged, CATALOGUE_SECONDS, window)
    dump = _keep_the_pane(machine, check_dir, lab, "ru-merged-with-changes.txt", window)
    expect(said == merged, f"pull request #3 was merged as something else, and its row in Russian says {said!r}, not {merged!r}")
    state = ui.says(ui.element(dump, f"catalogue.{UPTIME}.state"))
    wanted = f"{RU_INSTALLED_HERE_UNVERIFIED.format(number=PULL)} — {RU_CATALOGUE_MERGED_DIFFERS}"
    expect(state == wanted, f"uptime's catalogue row in Russian says {state!r}, not {wanted!r}")
    _show_the_catalogue_row(scene, f"catalogue.{UPTIME}.state", "ru — the catalogue row of a pull request merged with changes", window)

    # Merged, and nothing offered: the same with Official catalogue switched off.
    _switch(machine, "catalogue.enabled", False, "switching Official catalogue off, in Russian", window)
    nothing = RU_MERGED_NOTHING_OFFERED.format(number=PULL)
    said = _wait_until(machine, f"plugin.{UPTIME}.pullRequest", lambda said: said == nothing, NOTICED_SECONDS, window)
    dump = _keep_the_pane(machine, check_dir, lab, "ru-merged-nothing-offered.txt", window)
    expect(said == nothing, f"pull request #3 was merged with no verified version to offer, and its row in Russian says "
                            f"{said!r}, not {nothing!r}")
    expect(ui.element(dump, f"plugin.{UPTIME}.update") is None,
           "with nothing offered, the row of the merged pull request's copy still offers Update")


def _expect_the_sheet_in_russian(dump, head, link):
    """The link sheet in Russian: its head, its **Не проверен** and its note that nobody verified what it lists."""
    said = ui.says(ui.element(dump, "link.head"))
    expect(said == head, f"the link sheet in Russian says {said!r} of {link}, not {head!r}")
    mark = ui.says(ui.element(dump, "link.mark"))
    expect(mark == RU_UNVERIFIED, f"the link sheet of {link} is marked {mark!r} in Russian, not {RU_UNVERIFIED!r}")
    note = ui.says(ui.element(dump, "link.note"))
    expect(note == RU_NOBODY_VERIFIED_LISTED, f"the link sheet of {link} says {note!r} in Russian of what it lists")


def _a_warning_in_russian(scene, row, button, words, name, window):
    """`button` pressed: its warning on `row` says `words` in Russian, kept beside the report, and nothing is confirmed."""
    machine = scene.machine
    _press(machine, button, f"pressing {button}, in Russian", window)
    warning = _wait_until(machine, f"{row}.confirmText", lambda said: bool(said) and words in said, NOTICED_SECONDS, window)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"ru-the-warning-before-{name}.txt", window)
    expect(warning is not None and words in warning, f"{button} in Russian warns {warning!r}; it has to say {words!r}")


def _place_side_by_side(scene, plugins):
    """`plugins` side by side on a tab of their own, written into `layout.json` while uDeck is not running, and uDeck started again."""
    machine = scene.machine
    app.quit_app(machine, "ending uDeck before placing the plugins")
    tab = str(uuid.uuid4()).upper()
    windows = [{"id": str(uuid.uuid4()).upper(), "pluginID": plugin, "column": 6 * index, "row": 0, "width": 6, "height": 6}
               for index, plugin in enumerate(plugins)]  # fmt: skip
    layout = {"version": 1, "columns": 12, "selectedTabID": tab, "tabs": [{"id": tab, "name": "Lab", "windows": windows}]}
    _write(machine, LAYOUT, layout, f"placing {', '.join(plugins)} on an empty tab")
    app.launch(machine)


# --- What the checks share ------------------------------------------------------------------


# --- Sources of one's own (stage 4, R1b) ------------------------------------------------------
#
# A public GitHub repository added as a source of its own: someone/team-plugins, a repository of the fake's own
# (`e2e/fixtures/plugin-repository/sources/github/someone/team-plugins/`, three commits t1, t2, t3) with a number of
# its own, which every request after Look up addresses it by (`/repositories/{id}/…`). someone/not-plugins has no
# passport; someone/squatter is the other repository the lab makes at team-plugins' old name once it is renamed.

TEAM = "someone/team-plugins"
TEAM_ADDRESS = f"github.com/{TEAM}"
TEAM_PAGE = f"https://github.com/{TEAM}"
TEAM_NAME = "Team plugins"
TEAM_CLOCK = "team-clock"
TEAM_PING = "team-ping"
TEAM_RENAMED = "someone/team-plugins-2"
NOT_PLUGINS = "someone/not-plugins"
# Private, read only with its fixture token (stage 4, R3b): team-plugins' t1.
PRIVATE = "someone/private-plugins"
PRIVATE_TOKEN = "github_pat_lab_private_plugins_fixture_0001"
SQUATTER = "someone/squatter"
MISSING = "someone/missing"
TEAM_BRANCH_LINK = f"https://github.com/{TEAM}/tree/main/plugins/{TEAM_CLOCK}"
SOURCES_FILE = f"{UDECK_HOME}/sources.json"
# The released uDeck a source's copies are taken back to (plugins.source-downgrade-to-0-7-0).
BEFORE_SOURCES = "0.7.0"
# What a passport's name is shown inside: an isolate (`SourceName`), which a screen reading compares without.
ISOLATES = ("⁨", "⁩")
# What uDeck says of them (English.swift: sourceNotTrusted, permissionsUntrustedSource, catalogueInstalledFromElsewhere
# with copy(_), catalogueSwitchConfirm, catalogueInstalledFromSource, sourceNoLongerAdded, sourceRemoveConfirm,
# sourceAlreadyAdded, catalogueNotARepository, sourceNotFound, sourceLinkRefusal, sourceBranchNotYet,
# catalogueOfficialRepositoryChanged, sourcesTestBuild, pluginFrom).
NOT_TRUSTED = "Not trusted: nobody vouches for these plugins — each asks again whenever its code changes."
# Trusting a source (stage 4, R4b; English.swift: pluginMarkTrusted, sourceTrustConfirm, sourceStopTrustingConfirm,
# permissionsTrustedSource, catalogueUpdatesByThemselves). someone/not-official's passport is named "uDeck plugins", and
# someone/zero-width's nothing but characters uDeck takes out: each is named by its address (`SourceName`).
TRUSTED_MARK = "Trusted source: {name}"
TRUST_CONFIRM = ("Trust {name} ({address})? Plugins from its default branch will be marked Trusted source, keep your "
                 "permission decision for each version, and update themselves like verified ones when they ask for nothing "
                 "new. Those that ask for nothing run as soon as they are installed, with no question. uDeck does not read "
                 "their code: the guarantee is that of whoever can merge into {address}.")
STOP_TRUSTING_CONFIRM = ("Stop trusting {name}? Its plugins become Unverified and ask again before they next run, unless you "
                         "allowed exactly their code before.")
TRUSTED_SOURCE = ("This code comes from the default branch of {address}, a source you trust as {name}. uDeck does not read "
                  "it: the guarantee is that of whoever can merge into {address}.")
# The switch's own label is not read: AX hands its checkbox no title. Its help, under it, names trusted sources.
UPDATES_BY_THEMSELVES_HELP = ("After each read of its catalogue, a verified plugin, or one from the default branch of a "
                              "source you trust, whose new version asks for exactly what it asks for now is updated")
SWITCH_TO_THE_TRUSTED_SOURCE = ("{id} is the verified 1.0.0 from github.com/{official}; installing 1.0.0 from "
                                "github.com/{repository}: trusted source {name} replaces it. Its windows and settings stay. "
                                "The code that comes is that of a source you trust: it asks before it runs, unless it asks "
                                "for nothing or you allowed this version from that source before.")
NOT_OFFICIAL = "someone/not-official"
# The same in uDeck's Russian (Russian.swift: sourceNotTrusted, pluginMarkTrusted, sourceTrustConfirm,
# sourceStopTrustingConfirm, sourceRemoveConfirm, sourcesTestBuild, sourceNotFound, sourceTokenChooseRepository,
# sourceTokenCollaborator, permissionsUntrustedSource, permissionsTrustedSource, capabilityExec,
# catalogueOfficialRepositoryChanged).
RU_NOT_TRUSTED = "Без доверия: за эти плагины никто не ручается — каждый спрашивает снова, когда меняется его код."
RU_TRUSTED_MARK = "Доверенный источник: {name}"
RU_TRUST_CONFIRM = ("Доверять {name} ({address})? Плагины из его основной ветки получат отметку «Доверенный источник», будут "
                    "сохранять ваше решение о разрешениях для каждой версии и обновляться сами, как проверенные, если не "
                    "просят нового. Те, что ничего не просят, запускаются сразу после установки, без вопроса. uDeck их код "
                    "не читает: ручается тот, кто может вливать в {address}.")
RU_STOP_TRUSTING_CONFIRM = ("Перестать доверять {name}? Его плагины станут непроверенными и спросят снова перед следующим "
                            "запуском, если только вы уже не разрешали именно этот их код.")
RU_REMOVE_THE_SOURCE = ("Удалить {name} (github.com/{repository})? uDeck перестанет его читать и забудет его токен. "
                        "Установленное из него останется и продолжит работать; если вы ему доверяли, эти плагины станут "
                        "непроверенными и спросят снова перед следующим запуском, а обновить или переустановить их "
                        "нельзя, пока источник не добавлен снова.")
RU_TEST_BUILD = "Тестовая сборка: {host} читается с http://127.0.0.1:{port}/{path}."
RU_NOT_FOUND_OR_PRIVATE = "{address} не найден или закрыт. Если он закрытый, uDeck нужен токен для него: «Токен…»."
RU_TOKEN_HELP = ("На странице выберите Only select repositories → {repository} и проверьте, что владелец ресурса — {owner}.\n"
                 "Детальный токен (fine-grained) читает только репозитории вашего аккаунта и организаций, в которых вы "
                 "состоите. Если в {owner}/{repository} вы лишь соавтор, войдите через GitHub, когда {owner} установит "
                 "приложение uDeck, или используйте классический токен — он может и писать.")
# Sign in in Russian (stage 4, R6): what the step says once the code is declined.
RU_DECLINED = "Вход отклонён."
RU_UNTRUSTED_SOURCE = ("Этот код никто не проверял: он из основной ветки github.com/{repository} — источника, которому вы не "
                       "доверяли. uDeck спросит снова, когда он изменится.")
RU_TRUSTED_SOURCE = ("Этот код из основной ветки {address} — источника, которому вы доверяете как {name}. uDeck его не "
                     "читает: ручается тот, кто может вливать в {address}.")
RU_RUN = "запускать {command}"
RU_OFFICIAL_CHANGED = ("Адрес официального каталога теперь принадлежит другому репозиторию. uDeck перестал его читать, и "
                       "ничего не обновляется само; установленные плагины продолжают работать.")
ZERO_WIDTH = "someone/zero-width"
UNTRUSTED_SOURCE = ("Nobody verified this code: it comes from the default branch of github.com/{repository}, a source you "
                    "have not trusted. uDeck asks again whenever it changes.")
FROM_ELSEWHERE = "Installed here: the verified {version} from github.com/{official}"
SWITCH_TO_THE_SOURCE = ("{id} is the verified {old} from github.com/{official}; installing {new} from github.com/{repository}: "
                        "unverified replaces it. ")
SWITCH_FROM_THE_SOURCE = ("{id} is {old} from github.com/{repository}: unverified; installing the verified {new} from "
                          "github.com/{official} replaces it. ")
INSTALLED_FROM_THE_SOURCE = "Installed here from github.com/{repository}: unverified"
INSTALLED_FROM_THE_TRUSTED_SOURCE = "Installed here from github.com/{repository}: trusted source {name}"
FROM_THE_SOURCE = "From github.com/{repository} at {commit}"
NO_LONGER_ADDED = "From github.com/{repository} — a source no longer added"
REMOVE_THE_SOURCE = "Remove {name} (github.com/{repository})? uDeck stops reading it and forgets its token."
ALREADY_ADDED = "{name} (github.com/{repository}) is added already."
NOT_A_PLUGIN_REPOSITORY = "github.com/{repository} is not a uDeck plugin repository: there is no udeck-plugins.json at the top of main."
NOT_FOUND_OR_PRIVATE = "{address} could not be found, or it is private. If it is private, uDeck needs a token for it: Token…"
HTTPS_ONLY = "Sources are read over HTTPS only: paste the address that starts with https://."
OVER_SSH = "That is git's address over SSH. Paste the page of the repository or the project instead, as the browser shows it."
THE_OFFICIAL_CATALOGUE = "That is github.com/{official}, the official catalogue: its plugins are listed above, verified."
BRANCH_NOT_YET = ("Installing from a branch or a merge request of a source is not possible yet; add the project and install "
                  "from its default branch.")
OFFICIAL_CHANGED = ("The address of the official catalogue now belongs to a different repository. uDeck stopped reading it, "
                    "and nothing updates by itself; installed plugins keep running.")
TEST_BUILD = "Test build: {host} is read from http://127.0.0.1:{port}/{path}."
# The number the lab gives the official repository's description when it belongs to another repository.
ANOTHER_REPOSITORY = 12345


def check_source_add_github(machine, check_dir, lab):
    """**Add a source…** of github.com/someone/team-plugins: Look up asks for it by its name once, then by its number; Add names it from its passport, Unverified.

    **Look up** of `github.com/someone/team-plugins`: from the press on, the
    fake's log holds `GET /repos/someone/team-plugins` once — the one request
    ever addressed by its name — then `/repositories/<id>/commits/main` and
    the passport at that commit from the raw host, and nothing else. The sheet
    shows the passport's name. **Add**: the block is named *Team plugins* from
    its passport once its catalogue is read, through `/repositories/<id>/…`
    alone, says *Not trusted…*, and its rows say **Unverified**;
    `~/.udeck/sources.json` holds the source with the id derived from its
    number and the number itself, anonymous and nobody's trust. A test build
    says where it reads github.com from. No request carries a credential.

    **Red for**: a source asked for by its name after Look up, one added
    without its number, an id that is not the derived one, a source's row
    marked Verified, and a test build that does not say it is one.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.source_id(TEAM)
        t1 = scene.github.source_commit(TEAM, "t1")
        said, looked, dump = _look_up_a_source(scene, TEAM_ADDRESS, "someone/team-plugins")
        expect(said == TEAM_NAME, f"Look up of {TEAM_ADDRESS} shows {said!r}, not its passport's name {TEAM_NAME!r}")
        expect(ui.element(dump, "sources.add.confirm") is not None, "Look up found the repository and offers no Add")
        wanted = [("api", f"/api/repos/{TEAM}", ""), ("api", f"/api/repositories/{number}/commits/main", "sha"),
                  ("raw", f"/raw/{TEAM}/{t1}/udeck-plugins.json", "")]
        heard = [(r.host, r.path, "sha" if r.accept == "application/vnd.github.sha" else "") for r in looked]
        expect(heard == wanted, f"Look up asked {described(looked)}: the repository by its name once, its head by its "
                                f"number, the passport at that head, and nothing else")  # fmt: skip
        notice = ui.says(ui.element(dump, "sources.testBuild"))
        for host, path in (("api.github.com", "api"), ("raw.githubusercontent.com", "raw")):
            line = TEST_BUILD.format(host=host, port=config.PLUGINS_PORT, path=path)
            expect(line in notice, f"a lab build says {notice!r} under Your sources, not {line!r}")

        sid, added = _add_the_team(scene, "adding it", looked_up=True)
        by_name = [r for r in added if r.is_api and r.path.startswith(f"/api/repos/{TEAM}")]
        expect(not by_name, f"after Look up, uDeck asked the source by its name: {described(by_name)}")
        astray = [r for r in added if r.is_api and r.path.startswith("/api/repositories/") and
                  not r.path.startswith(f"/api/repositories/{number}")]  # fmt: skip
        expect(not astray, f"Add asked another repository by its number: {described(astray)}")
        expect(any(r.path == f"/api/repositories/{number}/git/trees/{t1}" for r in added),
               f"Add read no listing of {TEAM} by its number: {described(added)}")
        dump = _keep_the_pane(machine, check_dir, lab, "the-source-added.txt")
        expect(ui.says(ui.element(dump, f"source.{sid}.mark")) == NOT_TRUSTED,
               f"the source's block says {ui.says(ui.element(dump, f'source.{sid}.mark'))!r}, not {NOT_TRUSTED!r}")
        # SwiftUI hands the accessibility API one element for texts that read alike (`_row_of`): the three rows'
        # **Unverified** come back as one, under one row's identifier — so the rows are read as one mark, and no row as
        # Verified.
        # The rows on Catalogue, under the source's name; the block on Sources.
        listed = ui.showing(dump, f"source.{sid}.plugin.{TEAM_CLOCK}.mark")
        rows = [row for row in ui.controls(listed) if row.identifier.startswith(f"source.{sid}.plugin.")]
        marks = {ui.says(row) for row in rows if row.identifier.endswith(".mark")}
        expect(marks == {UNVERIFIED}, f"the source's rows are marked {marks}, not {UNVERIFIED!r}")
        expect(not [row for row in rows if row.identifier.endswith(".verified")], "a source's row says Verified")
        for plugin in (TEAM_CLOCK, TEAM_PING, UPTIME):
            expect(ui.element(listed, f"source.{sid}.plugin.{plugin}.install") is not None
                   or ui.element(listed, f"source.{sid}.plugin.{plugin}.installFromHere") is not None,
                   f"{plugin}'s row in the source's block offers no Install")
        source = _the_source(machine)
        expect(source == {"id": sid, "provider": "github", "host": "github.com", "path": TEAM, "remoteID": number,
                          "access": "none", "trustedAt": None, "addedAt": source.get("addedAt")} and source.get("addedAt"),
               f"{SOURCES_FILE} says {source!r}: the id derived from the number {number}, the number itself, anonymous")  # fmt: skip
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_install_unverified(machine, check_dir, lab):
    """**Install** of team-clock from the source: its files by commit from the source's raw host, recorded as the source's, unverified — and its card asks, saying so.

    From the click on, the fake's log holds the files of `plugins/team-clock/`
    at t1, from `/raw/someone/team-plugins/…`, and nothing else; the folder
    hashes to the fixture's tree; `installed.json` says `source` the source's
    id, `repository` someone/team-plugins, `ref` the default branch, and
    `verification` unverified, by `null`. Placed on a tab, its card asks —
    though it asks for nothing — with **Unverified** in its header and S4-07's
    sentence on where its code comes from; **Allow** runs it.

    **Red for**: a copy of a source recorded as the official one's or as
    verified, files taken from anywhere but the source, and a copy that runs
    unasked.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        t1 = scene.github.source_commit(TEAM, "t1")
        record, asked = _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock from the source")
        files = scene.github.source_files(TEAM, "t1", f"plugins/{TEAM_CLOCK}")
        _expect_only(asked, t1, api=set(), raw=set(files), what="installing team-clock from the source", every=True,
                     repository=TEAM)
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{TEAM_CLOCK}", "hashing the installed folder")
        expect(tree == scene.github.source_tree(TEAM, "t1", f"plugins/{TEAM_CLOCK}"),
               f"the folder uDeck installed hashes to {tree}, not t1's plugins/{TEAM_CLOCK}")
        _expect_a_source_record(record, sid, t1, "1.0.0", TEAM_CLOCK)
        mark = _wait_until(machine, f"plugin.{TEAM_CLOCK}.mark", lambda said: said == UNVERIFIED, NOTICED_SECONDS)
        expect(mark == UNVERIFIED, f"team-clock's row says {mark!r}, not {UNVERIFIED!r}")

        _place(scene, TEAM_CLOCK)
        found, texts = _the_card_asks(scene, TEAM_CLOCK, "a source's copy")
        source = ui.says(found.get(f"consent.{TEAM_CLOCK}.source"))
        wanted = UNTRUSTED_SOURCE.format(repository=TEAM)
        expect(source == wanted, f"team-clock's card says {source!r} of where its code comes from, not {wanted!r}")
        machine.click(*found[f"consent.{TEAM_CLOCK}.allow"].middle, "allowing team-clock")
        card = _read_the_card(scene, TEAM_CLOCK, "allowed", lambda card: card.get(RUNS) not in (None, "", "unknown"))
        _put_the_panel_away(machine, "after allowing team-clock")
        expect(card.get(VERSION_ROW) == "1.0.0", f"team-clock's card is not 1.0.0's: {card}")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_same_id_switch(machine, check_dir, lab):
    """One id across two sources: the team's uptime over the official one is **Install from here…**, naming both — and back is **Switch to verified**, naming both.

    The official uptime 1.0.0 is installed, placed and allowed. The source's
    row of its own uptime 1.0.0 — other files, the same permissions — says
    *Installed here: the verified 1.0.0 from github.com/…* and offers **Install
    from here…**, whose warning names both copies. Confirmed, the record is
    the source's, and the card asks again: a source's copy is held to its
    tree. The official row then says *Installed here from
    github.com/someone/team-plugins: unverified* with **Switch to verified
    1.0.0**, whose warning names both; confirmed, the record is the official
    one's again.

    **Red for**: a copy from another source replaced unsaid, a warning that
    names one side, the official decision carried to the source's copy, and
    an official row that does not say where the copy came from.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "the official copy")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        t1 = scene.github.source_commit(TEAM, "t1")
        row = f"source.{sid}.plugin.{UPTIME}"
        state = _wait_until(machine, f"{row}.state", lambda said: bool(said), NOTICED_SECONDS)
        elsewhere = FROM_ELSEWHERE.format(version="1.0.0", official=config.PLUGINS_REPOSITORY)
        expect(state == elsewhere, f"the source's uptime row says {state!r}, not {elsewhere!r}")
        # The official copy's earlier versions, left open: the official repository's history.
        before = _count(scene)
        _press(machine, f"plugin.{UPTIME}.earlier", "pressing Earlier versions… of the official copy")
        version = f"plugin.{UPTIME}.history.1.0.0"
        listed = _wait_until(machine, version, lambda said: said is not None, OPERATION_SECONDS, present=True)
        expect(listed is not None, f"Earlier versions of the official uptime lists no 1.0.0; uDeck asked "
                                   f"{described(_since(scene, before))}")  # fmt: skip
        _press(machine, f"{row}.installFromHere", "pressing Install from here…")
        warning = _wait_until(machine, f"{row}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "install-from-here-warns.txt")
        both = SWITCH_TO_THE_SOURCE.format(id=UPTIME, old="1.0.0", new="1.0.0", official=config.PLUGINS_REPOSITORY,
                                           repository=TEAM)
        expect(warning is not None and warning.startswith(both),
               f"Install from here… said {warning!r} before replacing the official uptime; it has to say {both!r}…")
        record = _operate(scene, f"{row}.confirm", "confirming Install from here…",
                          lambda r: r is not None and r.get("source") == sid)
        expect(record is not None, f"Install from here… left {_record(machine, UPTIME)!r}")
        _expect_a_source_record(record, sid, t1, "1.0.0", UPTIME)
        expect((record.get("previous") or {}).get("repository", {}).get("path") == config.PLUGINS_REPOSITORY,
               f"the source's copy keeps no official copy to go back to: {record.get('previous')!r}")
        # The list read of the official repository goes with its copy: none of its versions is offered over the
        # source's, and Earlier versions… lists the source's own history, asked by its number.
        gone = _wait_until(machine, version, lambda said: said is None, NOTICED_SECONDS, present=True)
        dump = _keep_the_pane(machine, check_dir, lab, "earlier-versions-after-the-switch.txt")
        expect(ui.element(dump, f"plugin.{UPTIME}.remove") is not None, "uptime's row is not on the screen to be read")
        expect(gone is None and ui.element(dump, f"plugin.{UPTIME}.history") is None and ui.element(dump, version) is None,
               "with the source's copy in the official copy's place, the official repository's history is still listed "
               "under it")  # fmt: skip
        number = scene.github.source_id(TEAM)
        before = _count(scene)
        _press(machine, f"plugin.{UPTIME}.earlier", "pressing Earlier versions… of the source's copy")
        listed = _wait_until(machine, version, lambda said: said is not None, OPERATION_SECONDS, present=True)
        asked = _since(scene, before)
        history = [r.path for r in asked if r.is_api]
        expect(listed is not None and history == [f"/api/repositories/{number}/commits"],
               f"Earlier versions of the source's uptime asked {described(asked)}: the history of the source's own branch, "
               "by its number")  # fmt: skip
        _press(machine, f"plugin.{UPTIME}.earlier", "closing Earlier versions…")

        found, _ = _the_card_asks(scene, UPTIME, "the source's copy in the official copy's place")
        source = ui.says(found.get(f"consent.{UPTIME}.source"))
        expect(source == UNTRUSTED_SOURCE.format(repository=TEAM), f"uptime's card says {source!r} of where its code comes from")
        _put_the_panel_away(machine, "after reading the card")

        ui.plugins_pane(machine, "opening Settings → Plugins again")
        state = _wait_until(machine, f"catalogue.{UPTIME}.state", lambda said: bool(said), NOTICED_SECONDS)
        here = INSTALLED_FROM_THE_SOURCE.format(repository=TEAM)
        expect(state == here, f"the official uptime row says {state!r}, not {here!r}")
        _press(machine, f"catalogue.{UPTIME}.switchToVerified", "pressing Switch to verified")
        warning = _wait_until(machine, f"catalogue.{UPTIME}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "switch-to-verified-warns.txt")
        back = SWITCH_FROM_THE_SOURCE.format(id=UPTIME, old="1.0.0", new="1.0.0", official=config.PLUGINS_REPOSITORY,
                                             repository=TEAM)
        expect(warning is not None and warning.startswith(back),
               f"Switch to verified said {warning!r} before replacing the source's copy; it has to say {back!r}…")
        record = _operate(scene, f"catalogue.{UPTIME}.confirm", "confirming Switch to verified",
                          lambda r: r is not None and r.get("source") == "official")
        expect(record is not None and (record.get("verification") or {}).get("status") == "verified",
               f"Switch to verified left {_record(machine, UPTIME)!r}")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_update_and_back(machine, check_dir, lab):
    """The source's main moves to t2: **Check now** on its block offers team-clock 1.1.0 from its own head, **Update** takes it from the source, and **Back to** returns to 1.0.0 from the source.

    **Red for**: an update of a source's copy offered from any head but its
    own source's, files taken from anywhere but the source, and a **Back to**
    that does not put the source's copy back as the source's.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        number = scene.github.source_id(TEAM)
        t1, t2 = scene.github.source_commit(TEAM, "t1"), scene.github.source_commit(TEAM, "t2")
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")

        scene.github.tell("moving the source's main to t2", sources={TEAM: {"main": "t2"}})
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        offer = _wait_until(machine, f"plugin.{TEAM_CLOCK}.offer", lambda said: said == "1.1.0 available", CATALOGUE_SECONDS)
        heard = _since(scene, before)
        expect(offer == "1.1.0 available", f"with the source's main at t2, team-clock's row says {offer!r}; uDeck asked "
                                           f"{described(heard)}")  # fmt: skip
        # The manifests of the plugins whose folder is new at t2 — team-clock's and team-ping's — and nothing else.
        _expect_only_the_source(heard, number, "Check now on the source", manifests=True)

        before = _count(scene)
        updated = _operate(scene, f"plugin.{TEAM_CLOCK}.update", "updating team-clock",
                           lambda r: r is not None and r.get("commit") == t2, TEAM_CLOCK)
        asked = _since(scene, before)
        expect(updated is not None, f"Update of team-clock left {_record(machine, TEAM_CLOCK)!r}; uDeck asked {described(asked)}")
        _expect_a_source_record(updated, sid, t2, "1.1.0", TEAM_CLOCK)
        _expect_only(asked, t2, api=set(), raw=set(scene.github.source_files(TEAM, "t2", f"plugins/{TEAM_CLOCK}")),
                     what="updating team-clock", every=True, repository=TEAM)

        # A button's walk carries no words of its own: that it is there, and what pressing it puts back, are read.
        back = _wait_until(machine, f"plugin.{TEAM_CLOCK}.backTo", lambda said: said is not None, NOTICED_SECONDS, present=True)
        expect(back is not None, "after the update, team-clock's row offers no Back to")
        before = _count(scene)
        returned = _operate(scene, f"plugin.{TEAM_CLOCK}.backTo", "Back to 1.0.0",
                            lambda r: r is not None and r.get("commit") == t1, TEAM_CLOCK)
        asked = _since(scene, before)
        expect(returned is not None, f"Back to 1.0.0 left {_record(machine, TEAM_CLOCK)!r}; uDeck asked {described(asked)}")
        _expect_a_source_record(returned, sid, t1, "1.0.0", TEAM_CLOCK)
        expect(returned.get("pinned") is True, f"Back to left the copy unpinned: {returned!r}")
        _expect_only_the_source(asked, number, "Back to 1.0.0", raw_commit=t1, plugin=TEAM_CLOCK)
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_reinstall_and_earlier(machine, check_dir, lab):
    """**Reinstall** of a source's copy changed on disk fetches from the source alone; **Earlier versions** lists its own history, and an earlier one keeps its source.

    The source's main is at t2 and team-clock 1.1.0 is installed from it. A
    line written into its script makes it **Modified locally**: **Reinstall**,
    confirmed, puts t2's copy back, every request of it to
    `/repositories/<id>/…` or the source's raw files. **Earlier versions**
    lists 1.1.0 and 1.0.0 — the history of the source's own default branch,
    asked by its number — and **Install this version** of 1.0.0 puts t1's copy
    in place, recorded as the source's, pinned.

    **Red for**: a source's copy put back from the official repository, a
    history read from anywhere but the source, and an earlier version
    recorded as another source's.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", sources={TEAM: {"main": "t2"}})
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source", head="t2")
        number = scene.github.source_id(TEAM)
        t1, t2 = scene.github.source_commit(TEAM, "t1"), scene.github.source_commit(TEAM, "t2")
        installed, _ = _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.1.0")
        _expect_a_source_record(installed, sid, t2, "1.1.0", TEAM_CLOCK)

        machine.ssh.run(f"printf '# changed here\\n' >> {UDECK_HOME}/plugins/{TEAM_CLOCK}/run.sh", "changing team-clock on disk")
        mark = _wait_until(machine, f"plugin.{TEAM_CLOCK}.mark", lambda said: said == MODIFIED, NOTICED_SECONDS)
        expect(mark == MODIFIED, f"with its script changed, team-clock's row says {mark!r}, not {MODIFIED!r}")
        before = _count(scene)
        _press(machine, f"plugin.{TEAM_CLOCK}.reinstall", "pressing Reinstall")
        warning = _wait_until(machine, f"plugin.{TEAM_CLOCK}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        expect(warning is not None and TRASH_WARNING.format(id=TEAM_CLOCK) in warning,
               f"Reinstall over a changed copy said {warning!r}")
        machine.screenshot(check_dir, "the warning before Reinstall")
        reinstalled = _operate(scene, f"plugin.{TEAM_CLOCK}.confirm", "confirming Reinstall",
                               lambda r: r is not None and r.get("installedAt") != installed.get("installedAt"), TEAM_CLOCK)
        asked = _since(scene, before)
        expect(reinstalled is not None, f"Reinstall left {_record(machine, TEAM_CLOCK)!r}; uDeck asked {described(asked)}")
        _expect_a_source_record(reinstalled, sid, t2, "1.1.0", TEAM_CLOCK)
        _expect_only_the_source(asked, number, "Reinstall", raw_commit=t2, plugin=TEAM_CLOCK)
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{TEAM_CLOCK}", "hashing the reinstalled folder")
        expect(tree == scene.github.source_tree(TEAM, "t2", f"plugins/{TEAM_CLOCK}"), f"the reinstalled folder hashes to {tree}")

        before = _count(scene)
        _press(machine, f"plugin.{TEAM_CLOCK}.earlier", "pressing Earlier versions…")
        line = f"plugin.{TEAM_CLOCK}.history.1.0.0.install"
        listed = _wait_until(machine, line, lambda said: said is not None, OPERATION_SECONDS, present=True)
        asked = _since(scene, before)
        _keep_the_pane(machine, check_dir, lab, "earlier-versions.txt")
        expect(listed is not None, f"Earlier versions of team-clock lists no 1.0.0; uDeck asked {described(asked)}")
        history = [r for r in asked if r.is_api]
        expect([r.path for r in history] == [f"/api/repositories/{number}/commits"] and "path=plugins%2Fteam-clock" in
               history[0].query.replace("/", "%2F"),
               f"Earlier versions asked {described(asked)}: the history of the source's own branch, by its number")  # fmt: skip
        _expect_only_the_source(asked, number, "Earlier versions", raw_commit=None, plugin=TEAM_CLOCK)
        before = _count(scene)
        earlier = _operate(scene, line, "installing 1.0.0 from the history", lambda r: r is not None and r.get("commit") == t1,
                           TEAM_CLOCK)
        asked = _since(scene, before)
        expect(earlier is not None, f"Install this version 1.0.0 left {_record(machine, TEAM_CLOCK)!r}")
        _expect_a_source_record(earlier, sid, t1, "1.0.0", TEAM_CLOCK)
        expect(earlier.get("pinned") is True, f"an earlier version is not pinned: {earlier!r}")
        _expect_only_the_source(asked, number, "installing an earlier version", raw_commit=t1, plugin=TEAM_CLOCK)
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_official_off(machine, check_dir, lab):
    """With **Official catalogue** off, the source is still read on its schedule, and its copy's Update, Back to, Earlier versions and Reinstall work — and nothing reaches the official repository.

    The source is added and team-clock 1.0.0 installed from it; then the switch
    goes off — Settings saying, under it and for **Install from a link…**, that
    uDeck makes no request to the official repository, nor to its forks for a
    link, and that the sources added are still read — uDeck is ended, the source's state is
    made two days old and its main moved to t2, and uDeck started: it reads
    the source at launch, by its number, and says so in its log. Ended again,
    the source made a minute and a half short of a day old and uDeck started
    with Settings left closed: nothing reads it at launch, and the minute's
    clock does once it is due. From the switch on, the fake's log holds no
    request of the official repository's — no description, head, listing or
    file. **Update** takes 1.1.0, **Back to** 1.0.0, **Earlier versions**
    lists both and installs 1.1.0, and **Reinstall** puts a changed copy back
    — each from the source.

    **Red for**: a switch called Official catalogue that stops a source the
    operator added, a source not read at launch or on the minute's clock
    while it is off, words under the switch that say no source is read, and a
    request of the official repository's while it is off.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        number = scene.github.source_id(TEAM)
        t1, t2 = scene.github.source_commit(TEAM, "t1"), scene.github.source_commit(TEAM, "t2")
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")
        off = _count(scene)
        _the_pane_from_its_top(machine, "before switching the official catalogue off")
        _switch(machine, "catalogue.enabled", False, "switching the official catalogue off")
        saved = _wait_for_disk(machine, lambda: (_read_json(machine, SETTINGS) or {}).get("officialCatalogue") is False,
                               config.SETTINGS_SAVE_SECONDS)  # fmt: skip
        expect(saved, f"the switch was turned off and {SETTINGS} says {_read_json(machine, SETTINGS)!r}")
        said = _wait_until(machine, "catalogue.status", lambda said: said == CATALOGUE_OFF, config.UI_CHANGE_SECONDS)
        expect(said == CATALOGUE_OFF, f"with the official catalogue off and a source added, Settings says {said!r} under it")
        said = _wait_until(machine, "link.off", lambda said: said == LINK_OFF, config.UI_CHANGE_SECONDS)
        expect(said == LINK_OFF, f"with the official catalogue off, Install from a link… says {said!r} of why it does nothing")

        app.quit_app(machine, "ending uDeck")
        _age_a_state(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json", AGED_DAYS, "lastSuccess", "lastAttempt")
        scene.github.tell("moving the source's main to t2", sources={TEAM: {"main": "t2"}})
        before = _count(scene)
        mark = scene.log.mark("marking the launch with the source two days old")
        app.launch(machine)
        main = f"/api/repositories/{number}/commits/main"
        read = _wait_for_disk(machine, lambda: any(r.path == main for r in _since(scene, before)), CATALOGUE_SECONDS)
        expect(read, f"{CATALOGUE_SECONDS}s after a launch with the source {AGED_DAYS} days old and the official catalogue "
                     f"off, uDeck had not read the source: {described(_since(scene, before))}")  # fmt: skip
        _expect_uDeck_said(scene, mark, f"({sid}): at launch", "after the launch with the source two days old")

        # The minute's clock with the switch off: no read at launch for a source read under a day ago, and the tick
        # reads it once it is due — Settings left closed, since opening it reads a list over an hour old.
        app.quit_app(machine, "ending uDeck for the minute's clock")
        _age_a_state(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json", ALMOST_A_DAY, "lastSuccess", "lastAttempt")
        before = _count(scene)
        mark = scene.log.mark("marking the launch with the source almost a day old")
        app.launch(machine)
        ticked = _wait_for_disk(machine, lambda: any(r.path == main for r in _since(scene, before)), CLOCK_SECONDS)
        expect(ticked, f"{CLOCK_SECONDS}s after a launch with the source due 90 s after it was aged and the official "
                       f"catalogue off, uDeck had not read the source: {described(_since(scene, before))}")  # fmt: skip
        _expect_uDeck_said(scene, mark, f"({sid}): on schedule", "after the source's read on the minute's clock")
        launched = scene.log.read(mark, "reading uDeck's log after the minute's read")
        expect(f"({sid}): at launch" not in launched, "the source read less than a day ago was read at launch")

        ui.plugins_pane(machine, "opening Settings → Plugins")
        offer = _wait_until(machine, f"plugin.{TEAM_CLOCK}.offer", lambda said: said == "1.1.0 available", CATALOGUE_SECONDS)
        expect(offer == "1.1.0 available", f"with the official catalogue off, team-clock's row says {offer!r}")
        updated = _operate(scene, f"plugin.{TEAM_CLOCK}.update", "updating team-clock",
                           lambda r: r is not None and r.get("commit") == t2, TEAM_CLOCK)
        expect(updated is not None, f"Update with the official catalogue off left {_record(machine, TEAM_CLOCK)!r}")
        returned = _operate(scene, f"plugin.{TEAM_CLOCK}.backTo", "Back to 1.0.0",
                            lambda r: r is not None and r.get("commit") == t1, TEAM_CLOCK)
        expect(returned is not None, f"Back to with the official catalogue off left {_record(machine, TEAM_CLOCK)!r}")
        _press(machine, f"plugin.{TEAM_CLOCK}.earlier", "pressing Earlier versions…")
        line = f"plugin.{TEAM_CLOCK}.history.1.1.0.install"
        listed = _wait_until(machine, line, lambda said: said is not None, OPERATION_SECONDS, present=True)
        expect(listed is not None, "with the official catalogue off, Earlier versions of team-clock lists no 1.1.0")
        earlier = _operate(scene, line, "installing 1.1.0 from the history", lambda r: r is not None and r.get("commit") == t2,
                           TEAM_CLOCK)
        expect(earlier is not None, f"Install this version with the official catalogue off left {_record(machine, TEAM_CLOCK)!r}")
        machine.ssh.run(f"printf '# changed here\\n' >> {UDECK_HOME}/plugins/{TEAM_CLOCK}/run.sh", "changing team-clock on disk")
        _wait_until(machine, f"plugin.{TEAM_CLOCK}.reinstall", lambda said: said is not None, NOTICED_SECONDS, present=True)
        _press(machine, f"plugin.{TEAM_CLOCK}.reinstall", "pressing Reinstall")
        _wait_until(machine, f"plugin.{TEAM_CLOCK}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        reinstalled = _operate(scene, f"plugin.{TEAM_CLOCK}.confirm", "confirming Reinstall",
                               lambda r: r is not None and r.get("installedAt") != earlier.get("installedAt"), TEAM_CLOCK)
        expect(reinstalled is not None, f"Reinstall with the official catalogue off left {_record(machine, TEAM_CLOCK)!r}")
        _expect_a_source_record(reinstalled, sid, t2, "1.1.0", TEAM_CLOCK)

        since_off = _since(scene, off)
        official = [r for r in since_off if r.path.startswith((f"/api/repos/{config.PLUGINS_REPOSITORY}",
                                                               f"/raw/{config.PLUGINS_REPOSITORY}/"))]
        expect(not official, f"with the official catalogue off, uDeck asked the official repository {described(official)}")
        _expect_only_the_source(since_off, number, "everything with the official catalogue off", raw_commit=None,
                                plugin=TEAM_CLOCK, manifests=True)
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_renamed(machine, check_dir, lab):
    """The source renamed, and another repository made at its old name: the daily describe, by its number, writes the new name back, and nothing reaches the repository now at the old name.

    team-plugins is added and team-clock installed from it. The fake renames
    it someone/team-plugins-2, its number the same, and serves someone/squatter
    — another repository, another number, a team-clock 9.0.0 — at the old
    name. With the source's default branch a day old, **Check now** on its
    block describes it by its number: `sources.json` says the new name under
    the same id, and the block shows it. From the rename on, the log holds no
    request of the old name's, through the API or its raw host, and nothing
    the other repository has is offered.

    **Red for**: a source asked for by its name after it was added, a new name
    not written back, and a repository squatting the old name read, offered
    or installed from.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        number = scene.github.source_id(TEAM)
        t1 = scene.github.source_commit(TEAM, "t1")
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")

        renamed = _count(scene)
        scene.github.tell("renaming team-plugins and making another repository at its old name",
                          served={TEAM_RENAMED: TEAM, TEAM: SQUATTER})
        _age_a_state(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json", AGED_DAYS, "defaultBranchReadAt")
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        written = _wait_for_disk(machine, lambda: (_the_source(machine) or {}).get("path") == TEAM_RENAMED, CATALOGUE_SECONDS)
        heard = _since(scene, renamed)
        expect(written, f"the source was renamed and {SOURCES_FILE} says {_the_source(machine)!r}; uDeck asked {described(heard)}")
        expect((_the_source(machine) or {}).get("id") == sid, "the renamed source took another id")
        expect(any(r.path == f"/api/repositories/{number}" for r in heard), f"no describe by its number: {described(heard)}")
        old = [r for r in heard if r.path.startswith((f"/api/repos/{TEAM}", f"/raw/{TEAM}/"))]
        expect(not old, f"after the rename, uDeck asked the old name, where another repository is now: {described(old)}")
        address = _wait_until(machine, f"source.{sid}.address", lambda said: said == f"github.com/{TEAM_RENAMED}",
                              NOTICED_SECONDS)
        expect(address == f"github.com/{TEAM_RENAMED}", f"the source's block names it {address!r}")
        dump = _keep_the_pane(machine, check_dir, lab, "after-the-rename.txt")
        expect(ui.element(dump, f"plugin.{TEAM_CLOCK}.offer") is None,
               f"after the rename team-clock is offered {ui.says(ui.element(dump, f'plugin.{TEAM_CLOCK}.offer'))!r}")
        head = (_read_json(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json") or {}).get("head")
        expect(head == t1, f"the source's catalogue is at {head}, not its own t1")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_official_id_mismatch(machine, check_dir, lab):
    """The official address answers another repository's number at its describe: the catalogue stops with S4-20's item 19, and no verified copy updates itself.

    uptime 1.0.0 is installed, verified. uDeck is ended; the fake's main moves
    to c2 — an update a verified copy makes by itself — and the official
    repository's description answers another number; the catalogue's default
    branch is made two days old. Started again, uDeck describes the official
    repository, and nothing of it after that: no head, no listing, no file;
    uptime stays 1.0.0; Settings says the address belongs to a different
    repository. Nothing of it is offered meanwhile: uptime's row has no
    **Earlier versions…** — which would list that repository's history and
    install from it as verified — the catalogue's rows read before are gone,
    and **Install from a link…** on a branch of it says the same sentence,
    asking nothing. **Check now** describes it again, and stops again. Given
    its own number back, **Check now** reads on, and **Earlier versions…** is
    offered again.

    Before all that, while uDeck runs: uptime's **Earlier versions…** open,
    listing 1.0.0, and **Install from a link…** of the branch fix/uptime
    listing uptime to install — then the official address answers another
    number, its default branch made old, and **Check now**: the list goes
    from the screen, and the sheet says the same sentence in place of the
    branch's plugins. Its own number back and read again, it is ended as
    before.

    **Red for**: a catalogue read past a describe that answered another
    number, a verified copy updating itself from it, and anything of the
    repository at the official address offered — its history, its rows, its
    branches, a list read of it before — before its number is the official
    one's again.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", branches=BRANCHES)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        describe = f"/api/repos/{config.PLUGINS_REPOSITORY}"
        _what_was_read_goes(scene, describe)
        app.quit_app(machine, "ending uDeck")
        scene.github.tell("moving main to c2 and giving the official address another number", main="c2",
                          official_id=ANOTHER_REPOSITORY)
        _age_a_state(machine, CATALOGUE_STATE, AGED_DAYS, "lastSuccess", "lastAttempt", "defaultBranchReadAt")
        before = _count(scene)
        app.launch(machine)
        described_it = _wait_for_disk(machine, lambda: any(r.path == describe for r in _since(scene, before)), CATALOGUE_SECONDS)
        expect(described_it, f"{CATALOGUE_SECONDS}s after a launch with the catalogue {AGED_DAYS} days old, uDeck had not "
                             f"described the official repository: {described(_since(scene, before))}")  # fmt: skip
        heard = _left_alone(scene, before)
        past = [r for r in heard if r.path.startswith((f"{describe}/", f"/raw/{config.PLUGINS_REPOSITORY}/"))]
        expect(not past, f"the official address answered another number, and uDeck read on: {described(past)}")
        expect((_record(machine, UPTIME) or {}).get("version") == "1.0.0",
               f"uptime updated itself from the repository at the official address: {_record(machine, UPTIME)!r}")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        trouble = _wait_until(machine, "catalogue.trouble", lambda said: said == OFFICIAL_CHANGED, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "the-official-address-changed.txt")
        expect(trouble == OFFICIAL_CHANGED, f"Settings says {trouble!r}, not {OFFICIAL_CHANGED!r}")
        # uptime's row is on the screen — its Remove is — and offers nothing read from the repository at that address.
        expect(ui.element(dump, f"plugin.{UPTIME}.remove") is not None, "uptime's row is not on the screen to be read")
        expect(ui.element(dump, f"plugin.{UPTIME}.earlier") is None,
               "with the official address another repository's, uptime's row offers Earlier versions…, which would list "
               "that repository's history")  # fmt: skip
        rows = sorted(row.identifier for row in ui.controls(ui.showing(dump, f"catalogue.{UPTIME}.state"))
                      if row.identifier.startswith(f"catalogue.{UPTIME}."))  # fmt: skip
        expect(not rows, f"with the official address another repository's, the catalogue read before is offered: {rows}")
        heard, dump = _look_up(scene, BRANCH_LINK, "a branch with the official address changed",
                               came_to="link.refused")
        said = ui.says(ui.element(dump, "link.refused"))
        expect(said == OFFICIAL_CHANGED, f"{BRANCH_LINK} is refused with {said!r}, not {OFFICIAL_CHANGED!r}")
        expect(not heard, f"Install from a link… with the official address another repository's asked {described(heard)}")
        _close_the_link_sheet(scene, "after the link")

        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now")
        again = _wait_for_disk(machine, lambda: any(r.path == describe for r in _since(scene, before)), OPERATION_SECONDS)
        machine.sleep(config.SETTLE_SECONDS)
        heard = _since(scene, before)
        expect(again and not [r for r in heard if r.path.startswith(f"{describe}/")],
               f"Check now with the official address another repository's asked {described(heard)}: its description again, "
               "and nothing after it")  # fmt: skip

        scene.github.tell("giving the official repository its own number back", official_id=None)
        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now with the number back")
        main = f"{describe}/commits/main"
        read = _wait_for_disk(machine, lambda: any(r.path == main for r in _since(scene, before)), OPERATION_SECONDS)
        expect(read, f"with its own number back, Check now asked {described(_since(scene, before))}, and not its head")
        earlier = _wait_until(machine, f"plugin.{UPTIME}.earlier", lambda said: said is not None, NOTICED_SECONDS, present=True)
        expect(earlier is not None, "with its own number back, uptime's row offers no Earlier versions…")
        _expect_no_credential(scene)
    finally:
        scene.close()


def _what_was_read_goes(scene, describe):
    """uptime's **Earlier versions…** open and a branch looked up on **Install from a link…**, both read of the official
    repository with its own number; then the official address answers another one, and **Check now**: the list goes
    from the screen and the sheet says why, in place of the branch's plugins — never an **Install** that does nothing.
    Its own number back and read again, so that what follows starts from a catalogue that knows of no other number."""
    machine = scene.machine
    ui.plugins_pane(machine, "opening Settings → Plugins with the official number")
    version = f"plugin.{UPTIME}.history.1.0.0"
    before = _count(scene)
    _press(machine, f"plugin.{UPTIME}.earlier", "opening Earlier versions… with the official number")
    listed = _wait_until(machine, version, lambda said: said is not None, OPERATION_SECONDS, present=True)
    expect(listed is not None, f"Earlier versions… of uptime lists no 1.0.0; uDeck asked {described(_since(scene, before))}")
    _, dump = _look_up(scene, BRANCH_LINK, "a branch with the official number")
    expect(ui.element(dump, f"link.{UPTIME}.install") is not None,
           f"{BRANCH_LINK} offers no uptime to install with the official number")  # fmt: skip

    scene.github.tell("giving the official address another number, the list and the link sheet open",
                      official_id=ANOTHER_REPOSITORY)
    # Its default branch a day old, so that Check now describes the repository first (`CatalogueRefresher`).
    _age_a_state(machine, CATALOGUE_STATE, AGED_DAYS, "defaultBranchReadAt")
    before = _count(scene)
    _press(machine, "catalogue.checkNow", "pressing Check now with the list and the link sheet open")
    trouble = _wait_until(machine, "catalogue.trouble", lambda said: said == OFFICIAL_CHANGED, OPERATION_SECONDS)
    expect(trouble == OFFICIAL_CHANGED, f"Settings says {trouble!r}, not {OFFICIAL_CHANGED!r}; uDeck asked "
                                        f"{described(_since(scene, before))}")  # fmt: skip
    refused = _wait_until(machine, "link.refused", lambda said: said == OFFICIAL_CHANGED, NOTICED_SECONDS)
    gone = _wait_until(machine, version, lambda said: said is None, NOTICED_SECONDS, present=True)
    dump = _keep_the_pane(machine, scene.check_dir, scene.lab, "what-was-read-goes.txt")
    expect(refused == OFFICIAL_CHANGED, f"the link sheet read before says {refused!r}, not {OFFICIAL_CHANGED!r}")
    expect(ui.element(dump, f"link.{UPTIME}.install") is None,
           "with the official address another repository's, the branch read before still offers uptime to install")
    expect(ui.element(dump, f"plugin.{UPTIME}.remove") is not None, "uptime's row is not on the screen to be read")
    expect(gone is None and ui.element(dump, version) is None and ui.element(dump, f"{version}.install") is None,
           "with the official address another repository's, the Earlier versions list read before is still on the screen")
    past = [r for r in _since(scene, before) if r.path.startswith((f"{describe}/", f"/raw/{config.PLUGINS_REPOSITORY}/"))]
    expect(not past, f"the official address answered another number, and uDeck read on: {described(past)}")
    _close_the_link_sheet(scene, "after the address changed")

    scene.github.tell("giving the official repository its own number back before uDeck is ended", official_id=None)
    before = _count(scene)
    _press(machine, "catalogue.checkNow", "pressing Check now with the number back, before uDeck is ended")
    main = f"{describe}/commits/main"
    read = _wait_for_disk(machine, lambda: any(r.path == main for r in _since(scene, before)), OPERATION_SECONDS)
    expect(read, f"with its own number back, Check now asked {described(_since(scene, before))}, and not its head")
    trouble = _wait_until(machine, "catalogue.trouble", lambda said: said is None, NOTICED_SECONDS)
    expect(trouble is None, f"with its own number back and read, Settings says {trouble!r}")


def check_source_downgrade_to_0_7_0(machine, check_dir, lab):
    """A trusted source's copy under the released 0.7.0: Unverified, and its card asks before it runs; the source's files are left byte for byte; back on this build the source reads again, and the copy is its own and trusted.

    The source is trusted, and team-clock — asking for nothing — installed from
    it, recorded `trusted`, placed, and run at once. uDeck is ended, the
    official catalogue switched off in `settings.json` — so that 0.7.0 asks
    nothing of github.com — and 0.7.0, as GitHub publishes it, installed and
    started (its update feed pointed at one nobody serves). Its Settings say
    **Unverified** of team-clock, and its card asks before it runs. 0.7.0
    ended, `sources.json` and every file of `catalogue/<id>/` are as they were,
    byte for byte, and the record's `source` is still the source's id. This
    build started again: **Check now** on the source reads it, by its number,
    the row says the copy is from it, the copy is *Trusted source: Team
    plugins* and recorded so, and its card runs without asking.

    **Red for**: a stage-4 file 0.7.0 cannot live beside, a copy 0.7.0 runs
    unasked — a trusted one included — and a copy that no longer knows its
    source, or its trust, when this build is back. If GitHub cannot be asked
    for 0.7.0, the check could not check.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        number = scene.github.source_id(TEAM)
        t1 = scene.github.source_commit(TEAM, "t1")
        _trust(scene, sid, "trusting the source")
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")
        _expect_a_source_record(_status_becomes(machine, TEAM_CLOCK, "trusted"), sid, t1, "1.0.0", TEAM_CLOCK, trusted=True)
        _place(scene, TEAM_CLOCK)
        _the_card_without_asking(scene, TEAM_CLOCK, "1.0.0", "trusted, before 0.7.0")
        release = _the_release(lab, BEFORE_SOURCES)
        app.quit_app(machine, "ending uDeck before 0.7.0")
        kept = _the_sources_files(machine, sid, "before 0.7.0")
        settings = _read_json(machine, SETTINGS) or {}
        _write(machine, SETTINGS, {**settings, "officialCatalogue": False}, "switching the official catalogue off for 0.7.0")
        app.install(machine, release.zip, lab.note)
        app.forget_preferences(machine, "forgetting what macOS kept for uDeck")
        app.point_the_feed_at(machine, updates.Feed(machine, lab.note).url, "pointing 0.7.0 at a feed nobody serves")
        there = app.installed_version(machine)
        if there[0] != BEFORE_SOURCES:
            raise LabError("installing 0.7.0", f"the machine has {there} after the lab installed {release.version}")
        app.launch(machine, "starting 0.7.0")
        ui.plugins_pane(machine, "opening 0.7.0's Settings → Plugins")
        mark = _wait_until(machine, f"plugin.{TEAM_CLOCK}.mark", lambda said: said == UNVERIFIED, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "under-0.7.0.txt")
        expect(mark == UNVERIFIED, f"0.7.0 marks the source's team-clock {mark!r}, not {UNVERIFIED!r}")
        _the_card_asks(scene, TEAM_CLOCK, "under 0.7.0")
        _put_the_panel_away(machine, "after 0.7.0's card")
        app.quit_app(machine, "ending 0.7.0")
        after = _the_sources_files(machine, sid, "after 0.7.0")
        expect(after == kept, f"0.7.0 changed the source's files: before {kept!r}, after {after!r}")
        record = _record(machine, TEAM_CLOCK) or {}
        expect(record.get("source") == sid, f"after 0.7.0 team-clock's record says {record.get('source')!r}, not {sid}")

        app.install(machine, scene.build.zip, lab.note)
        app.forget_preferences(machine, "forgetting the feed 0.7.0 was pointed at")
        app.launch(machine, "starting this build again")
        ui.plugins_pane(machine, "opening Settings → Plugins on this build")
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        main = f"/api/repositories/{number}/commits/main"
        read = _wait_for_disk(machine, lambda: any(r.path == main for r in _since(scene, before)), OPERATION_SECONDS)
        expect(read, f"back on this build, Check now on the source asked {described(_since(scene, before))}")
        said = _wait_until(machine, f"plugin.{TEAM_CLOCK}.from",
                           lambda said: said == FROM_THE_SOURCE.format(repository=TEAM, commit=t1[:7]), NOTICED_SECONDS)
        expect(said == FROM_THE_SOURCE.format(repository=TEAM, commit=t1[:7]), f"back on this build team-clock's row says {said!r}")
        expect((_record(machine, TEAM_CLOCK) or {}).get("source") == sid, "back on this build the copy is not the source's")
        mark = TRUSTED_MARK.format(name=TEAM_NAME)
        marks = _source_marks(machine, sid, lambda marks: marks == {mark}, "back on this build", copies=(TEAM_CLOCK,))
        expect(marks == {mark}, f"back on this build team-clock and the source are marked {marks}, not {mark!r}")
        _expect_a_source_record(_status_becomes(machine, TEAM_CLOCK, "trusted"), sid, t1, "1.0.0", TEAM_CLOCK, trusted=True)
        _the_card_without_asking(scene, TEAM_CLOCK, "1.0.0", "trusted, back on this build")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_remove(machine, check_dir, lab):
    """**Remove…** of a source: its entry and `catalogue/<id>/` go, its copy stays and says the source is no longer added, and nothing more is asked of it.

    **Red for**: a source still read after it was removed, a removal that
    takes the copies with it, and a copy offered Reinstall, Back to or Earlier
    versions from a source that is not there.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        number = scene.github.source_id(TEAM)
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")
        _press(machine, f"source.{sid}.remove", "pressing Remove… on the source")
        warning = _wait_until(machine, f"source.{sid}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "the-warning-before-removing-the-source.txt")
        words = REMOVE_THE_SOURCE.format(name=TEAM_NAME, repository=TEAM)
        expect(warning is not None and _strip(warning).startswith(words), f"Remove… said {warning!r}, not {words!r}…")
        _press(machine, f"source.{sid}.confirm", "confirming Remove")
        removed = _count(scene)
        gone = _wait_for_disk(machine, lambda: not ((_read_json(machine, SOURCES_FILE) or {}).get("sources") or []),
                              NOTICED_SECONDS)  # fmt: skip
        expect(gone, f"after Remove, {SOURCES_FILE} says {_read_json(machine, SOURCES_FILE)!r}")
        expect(not _exists(machine, f"{UDECK_HOME}/catalogue/{sid}"), f"after Remove, ~/.udeck/catalogue/{sid} is still there")
        expect(_exists(machine, f"{UDECK_HOME}/plugins/{TEAM_CLOCK}/manifest.json"), "Remove of the source took team-clock with it")
        said = _wait_until(machine, f"plugin.{TEAM_CLOCK}.from", lambda said: said == NO_LONGER_ADDED.format(repository=TEAM),
                           NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "after-removing-the-source.txt")
        expect(said == NO_LONGER_ADDED.format(repository=TEAM), f"team-clock's row says {said!r} of where it came from")
        for control in ("earlier", "reinstall", "backTo", "update"):
            expect(ui.element(dump, f"plugin.{TEAM_CLOCK}.{control}") is None,
                   f"team-clock offers {control} from a source that is no longer added")
        expect(ui.element(dump, f"source.{sid}.name") is None, "the removed source's block is still shown")
        ui.plugins_pane(machine, "opening Settings → Plugins again")
        heard = _left_alone(scene, removed)
        asked = [r for r in heard if r.path.startswith((f"/api/repositories/{number}", f"/api/repos/{TEAM}", f"/raw/{TEAM}/"))]
        expect(not asked, f"after Remove, uDeck asked the source {described(asked)}")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_trust(machine, check_dir, lab):
    """**Trust…** on the source: its words say what trusting means; **Trust** marks the block, its rows and team-clock *Trusted source: Team plugins*, records team-clock trusted by it — and team-clock, which asks for nothing and was waiting on its card, runs with nothing else pressed.

    team-clock 1.0.0 is installed from the source, unverified, and placed: its
    card asks, though it asks for nothing. **Trust…** opens S4-08's words in
    the block — whose guarantee it is, and that a plugin asking for nothing
    runs with no question — and **Trust** writes `trustedAt` in
    `sources.json`, in whole seconds. From then the block, the rows of the source's catalogue and
    team-clock's own row say *Trusted source: Team plugins*, none of them
    Unverified or Verified; `installed.json` says team-clock is `trusted`, by
    the source's id. uDeck polls with the panel away (`pollWhileCollapsed`),
    and the panel stays away: team-clock's own count of its runs, which it
    did not have before, appears at once — run by the trust alone, not an
    interval later —
    and then its card runs 1.0.0 without asking, with nothing in its header.

    **Red for**: Trust without its words, a trusted copy marked Verified or
    still Unverified, a record not written trusted by its source, and a trusted
    copy asking for nothing that still asks, or waits for something else to
    happen before it runs.
    """
    # Polling with the panel away, so that a run after Trust is the trust's alone: opening the panel starts every loop.
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        machine.ssh.run(f"mkdir -p {UDECK_HOME}", "making uDeck's home")
        _write(machine, SETTINGS, {"pollWhileCollapsed": True}, "polling with the panel away")
        app.launch(machine)
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        t1 = scene.github.source_commit(TEAM, "t1")
        record, _ = _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")
        _expect_a_source_record(record, sid, t1, "1.0.0", TEAM_CLOCK)
        _place(scene, TEAM_CLOCK)
        _the_card_asks(scene, TEAM_CLOCK, "untrusted, asking for nothing")
        _put_the_panel_away(machine, "after team-clock asked")
        runs = f"{UDECK_HOME}/cache/{TEAM_CLOCK}/runs"
        expect(_count_of_runs(machine, runs) is None, f"team-clock ran before anybody allowed it or trusted its source: {runs}")
        ui.plugins_pane(machine, "opening Settings → Plugins to trust the source")
        trusted_at = _trust(scene, sid, "trusting the source", copies=(TEAM_CLOCK,))
        expect(re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ", str(trusted_at)) is not None,
               f"{SOURCES_FILE} says the source was trusted at {trusted_at!r}: when, in whole seconds")  # fmt: skip
        ran = _wait_for_disk(machine, lambda: (_count_of_runs(machine, runs) or 0) >= 1, NOTICED_SECONDS)
        expect(ran, f"{NOTICED_SECONDS}s after Trust, the panel away and polling on, team-clock had not run: the trust did "
                    "not run what it now allows — its interval is 60 s")  # fmt: skip
        dump = _keep_the_pane(machine, check_dir, lab, "the-source-trusted.txt")
        # Its rows are on Catalogue.
        verified = [row.identifier for row in ui.controls(ui.showing(dump, f"source.{sid}.plugin.{TEAM_CLOCK}.mark"))
                    if row.identifier.startswith(f"source.{sid}.") and row.identifier.endswith(".verified")]  # fmt: skip
        expect(not verified, f"a trusted source's rows say Verified: {verified}")
        _expect_a_source_record(_status_becomes(machine, TEAM_CLOCK, "trusted"), sid, t1, "1.0.0", TEAM_CLOCK, trusted=True)
        _the_card_without_asking(scene, TEAM_CLOCK, "1.0.0", "trusted, asking for nothing")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_trusted_updates_itself(machine, check_dir, lab):
    """A trusted source's team-ping updates itself to 1.1.0 with **Official catalogue** off, its decision carried for that source; the switch stays shown, named for trusted plugins too.

    The source is trusted, and team-ping 1.0.0 — asking for one command —
    installed from it, placed and allowed: `grants.json` says the decision was
    made for the source. **Official catalogue** goes off, and *Update verified
    and trusted plugins by themselves* is still shown, a source being trusted,
    its help naming trusted sources.
    The source's main moves to t2, and **Check now** on its block reads it:
    team-ping becomes 1.1.0 with nothing else pressed — `automatic: true`,
    still trusted by the source — its card runs 1.1.0 without asking, and the
    decision is for 1.1.0, still the source's. From the switch on, nothing
    reaches the official repository.

    **Red for**: a trusted copy that only ever offers its update, one held back
    by Official catalogue off, a switch hidden while it still decides, a
    decision carried without its source or not at all, and a request of the
    official repository's while it is off.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        t2 = scene.github.source_commit(TEAM, "t2")
        _trust(scene, sid, "trusting the source")
        _install_from_the_source(scene, sid, TEAM_PING, "team-ping 1.0.0")
        _place(scene, TEAM_PING)
        _allow_and_read_the_card(scene, TEAM_PING, "team-ping 1.0.0 of the trusted source")
        grant = _expect_the_decision_for(machine, TEAM_PING, "1.0.0", "once allowed")
        expect(grant.get("decidedForSource") == sid, f"{GRANTS} says team-ping's decision was made for "
                                                     f"{grant.get('decidedForSource')!r}, not the source {sid}: {grant!r}")  # fmt: skip

        ui.plugins_pane(machine, "opening Settings → Plugins again")
        off = _count(scene)
        _the_pane_from_its_top(machine, "before switching the official catalogue off")
        _switch(machine, "catalogue.enabled", False, "switching the official catalogue off")
        saved = _wait_for_disk(machine, lambda: (_read_json(machine, SETTINGS) or {}).get("officialCatalogue") is False,
                               config.SETTINGS_SAVE_SECONDS)  # fmt: skip
        expect(saved, f"the switch was turned off and {SETTINGS} says {_read_json(machine, SETTINGS)!r}")
        machine.sleep(config.SETTLE_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "official-off-a-source-trusted.txt")
        expect(ui.element(dump, "catalogue.autoUpdate") is not None, "with the official catalogue off and a source trusted, "
               "Settings hides the switch that decides whether its plugins update themselves")  # fmt: skip
        help_ = ui.says(ui.element(dump, "catalogue.autoUpdateHelp"))
        expect(help_.startswith(UPDATES_BY_THEMSELVES_HELP), f"the switch's help says {help_!r}, not {UPDATES_BY_THEMSELVES_HELP!r}…")

        scene.github.tell("moving the source's main to t2", sources={TEAM: {"main": "t2"}})
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        updated = _wait_for_disk(machine, lambda: (_record(machine, TEAM_PING) or {}).get("commit") == t2,
                                 CATALOGUE_SECONDS + OPERATION_SECONDS)  # fmt: skip
        record = _record(machine, TEAM_PING) or {}
        expect(updated, f"{CATALOGUE_SECONDS + OPERATION_SECONDS}s after Check now with the source's main at t2, team-ping "
                        f"is {record.get('version')!r}; uDeck asked {described(_since(scene, before))}")  # fmt: skip
        expect(record.get("automatic") is True, f"team-ping 1.1.0 was not recorded as updated by itself: {record!r}")
        _expect_a_source_record(_status_becomes(machine, TEAM_PING, "trusted"), sid, t2, "1.1.0", TEAM_PING, trusted=True)
        _the_card_without_asking(scene, TEAM_PING, "1.1.0", "after its update by itself")
        grant = _expect_the_decision_for(machine, TEAM_PING, "1.1.0", "after the update by itself")
        expect(grant.get("decidedForSource") == sid, f"the decision carried to 1.1.0 is for {grant.get('decidedForSource')!r}, "
                                                     f"not the source {sid}: {grant!r}")  # fmt: skip
        official = [r for r in _since(scene, off) if r.path.startswith((f"/api/repos/{config.PLUGINS_REPOSITORY}",
                                                                        f"/raw/{config.PLUGINS_REPOSITORY}/"))]  # fmt: skip
        expect(not official, f"with the official catalogue off, uDeck asked the official repository {described(official)}")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_trusted_permissions_change(machine, check_dir, lab):
    """A trusted source's team-clock 1.2.0 asks for one command more: it waits on its row and never updates itself, and once **Update** puts it in place its card asks.

    The source is trusted, and team-clock 1.0.0 — asking for nothing —
    installed from it and placed: it runs at once. The source's main moves to
    t3, where team-clock 1.2.0 asks for one command, and **Check now** reads
    it: the row says *1.2.0 available, asks for different permissions*, nothing
    of 1.2.0 but its manifest is fetched, and the record stays t1's. **Update**
    takes 1.2.0, still trusted by the source, and its card asks before it runs.

    **Red for**: a trusted copy that updates itself into asking for more, and
    one whose new permissions run unasked.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        t1, t3 = scene.github.source_commit(TEAM, "t1"), scene.github.source_commit(TEAM, "t3")
        _trust(scene, sid, "trusting the source")
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")
        _place(scene, TEAM_CLOCK)
        _the_card_without_asking(scene, TEAM_CLOCK, "1.0.0", "trusted, asking for nothing")

        ui.plugins_pane(machine, "opening Settings → Plugins again")
        scene.github.tell("moving the source's main to t3", sources={TEAM: {"main": "t3"}})
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        offer = _wait_until(machine, f"plugin.{TEAM_CLOCK}.offer", lambda said: said == AVAILABLE_1_2_0_ASKS, CATALOGUE_SECONDS)
        heard = _left_alone(scene, before)
        _keep_the_pane(machine, check_dir, lab, "trusted-asks-for-more-only-offers.txt")
        expect(offer == AVAILABLE_1_2_0_ASKS, f"with the source's main at t3, team-clock's row says {offer!r}, not "
                                              f"{AVAILABLE_1_2_0_ASKS!r}; uDeck asked {described(heard)}")  # fmt: skip
        prefix = f"plugins/{TEAM_CLOCK}/"
        fetched = [r for r in heard if (r.raw_file(TEAM) or ("", ""))[1].startswith(prefix)
                   and (r.raw_file(TEAM) or ("", ""))[1] != f"{prefix}manifest.json"]  # fmt: skip
        expect(not fetched, f"team-clock 1.2.0 asks for more, and uDeck fetched {described(fetched)} after Check now")
        record = _record(machine, TEAM_CLOCK) or {}
        expect(record.get("commit") == t1, f"team-clock 1.2.0 asks for more, and its record is {record.get('version')!r} "
                                           f"after Check now: {record!r}")  # fmt: skip

        updated = _operate(scene, f"plugin.{TEAM_CLOCK}.update", "updating team-clock to 1.2.0",
                           lambda r: r is not None and r.get("commit") == t3, TEAM_CLOCK)
        expect(updated is not None, f"Update of team-clock left {_record(machine, TEAM_CLOCK)!r}")
        _expect_a_source_record(_status_becomes(machine, TEAM_CLOCK, "trusted"), sid, t3, "1.2.0", TEAM_CLOCK, trusted=True)
        found, _ = _the_card_asks(scene, TEAM_CLOCK, "1.2.0 asking for one command", header=None)
        source = _strip(ui.says(found.get(f"consent.{TEAM_CLOCK}.source")))
        wanted = TRUSTED_SOURCE.format(address=TEAM_ADDRESS, name=TEAM_NAME)
        expect(source == wanted, f"team-clock's card says {source!r} of where its code comes from, not {wanted!r}")
        _put_the_panel_away(machine, "after the card asked")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_decision_not_carried(machine, check_dir, lab):
    """The official uptime's decision does not run the trusted source's uptime 1.0.0, which asks for the same — nor the source's decision the official one, back.

    The official uptime 1.0.0 is installed, placed and allowed. The source is
    trusted, and **Install from here…** of its own uptime 1.0.0 — other files,
    the same permissions — names both copies, the source's as trusted, and
    says whose code comes; confirmed, the record is the source's, trusted, the
    official catalogue's row says *Installed here from
    github.com/someone/team-plugins: trusted source Team plugins*, and the card
    asks again, saying whose guarantee the code has: the decision was
    made for the official copy. **Allow** records the source. **Switch to
    verified** back puts the official copy in place, and its card asks again:
    the decision is the source's.

    **Red for**: one source's decision running another source's copy of the
    same id and version, either way, and a warning that calls a trusted copy
    code nobody verified.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _install(scene, UPTIME)
        _place(scene, UPTIME)
        _allow_and_read_the_card(scene, UPTIME, "the official copy")
        grant = _expect_the_decision_for(machine, UPTIME, "1.0.0", "once the official copy was allowed")
        expect(grant.get("decidedForSource") == "official", f"{GRANTS} says the official uptime's decision was made for "
                                                            f"{grant.get('decidedForSource')!r}: {grant!r}")  # fmt: skip
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        t1 = scene.github.source_commit(TEAM, "t1")
        _trust(scene, sid, "trusting the source")
        row = f"source.{sid}.plugin.{UPTIME}"
        _wait_until(machine, f"{row}.installFromHere", lambda said: said is not None, NOTICED_SECONDS, present=True)
        _press(machine, f"{row}.installFromHere", "pressing Install from here…")
        warning = _wait_until(machine, f"{row}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "install-from-here-a-trusted-source.txt")
        both = SWITCH_TO_THE_TRUSTED_SOURCE.format(id=UPTIME, official=config.PLUGINS_REPOSITORY, repository=TEAM,
                                                   name=TEAM_NAME)
        expect(_strip(warning).startswith(both), f"Install from here… said {warning!r} before replacing the official uptime "
                                                 f"with the trusted source's, not {both!r}")  # fmt: skip
        record = _operate(scene, f"{row}.confirm", "confirming Install from here…",
                          lambda r: r is not None and r.get("source") == sid)
        expect(record is not None, f"Install from here… left {_record(machine, UPTIME)!r}")
        _expect_a_source_record(_status_becomes(machine, UPTIME, "trusted"), sid, t1, "1.0.0", UPTIME, trusted=True)
        here = INSTALLED_FROM_THE_TRUSTED_SOURCE.format(repository=TEAM, name=TEAM_NAME)
        state = _wait_until(machine, f"catalogue.{UPTIME}.state", lambda said: _strip(said) == here, NOTICED_SECONDS)
        expect(_strip(state) == here, f"the official uptime row says {state!r} of the trusted source's copy, not {here!r}")
        found, _ = _the_card_asks(scene, UPTIME, "the trusted source's copy", header=None)
        source = _strip(ui.says(found.get(f"consent.{UPTIME}.source")))
        wanted = TRUSTED_SOURCE.format(address=TEAM_ADDRESS, name=TEAM_NAME)
        expect(source == wanted, f"uptime's card says {source!r} of where its code comes from, not {wanted!r}")
        machine.click(*found[f"consent.{UPTIME}.allow"].middle, "allowing the trusted source's uptime")
        _read_the_card(scene, UPTIME, "the trusted source's copy allowed",
                       lambda card: card.get(RUNS) not in (None, "", "unknown"))  # fmt: skip
        _put_the_panel_away(machine, "after allowing the trusted source's copy")
        grant = _expect_the_decision_for(machine, UPTIME, "1.0.0", "once the source's copy was allowed")
        expect(grant.get("decidedForSource") == sid, f"{GRANTS} says the source's uptime's decision was made for "
                                                     f"{grant.get('decidedForSource')!r}, not {sid}: {grant!r}")  # fmt: skip

        ui.plugins_pane(machine, "opening Settings → Plugins again")
        _press(machine, f"catalogue.{UPTIME}.switchToVerified", "pressing Switch to verified")
        _wait_until(machine, f"catalogue.{UPTIME}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        record = _operate(scene, f"catalogue.{UPTIME}.confirm", "confirming Switch to verified",
                          lambda r: r is not None and r.get("source") == "official")
        expect(record is not None, f"Switch to verified left {_record(machine, UPTIME)!r}")
        _the_card_asks(scene, UPTIME, "the official copy again", header=None)
        _put_the_panel_away(machine, "after the official copy asked")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_stop_trusting(machine, check_dir, lab):
    """**Stop trusting…**: at once the source's copies are Unverified and each asks again before it next runs — team-clock, which asks for nothing, included; **Remove…** of a trusted source does the same.

    The source is trusted; team-clock 1.0.0 — asking for nothing — runs at
    once, and team-ping 1.0.0 is allowed. **Stop trusting…** says S4-08's
    words; **Stop trusting** clears `trustedAt`, both rows say **Unverified**,
    both records are written `unverified`, and both cards ask again — the
    decision was held to the version, and is now held to a tree it does not
    have. Trusted again, team-clock runs at once again; then `trustedAt` is
    taken out of `sources.json` by hand, uDeck running, and within the
    minute's tick team-clock's row says **Unverified** and its card asks.
    Trusted once more, **Remove…** of the source, confirmed, leaves team-clock
    in place, and its card asks.

    **Red for**: a source no longer trusted whose copies keep running on its
    trust, and a removed trusted source whose copies do. That this happens
    before the folders are hashed again is not what it shows: a hashing here
    takes milliseconds (`trustChanged`).
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_the_team(scene, "adding the source")
        _trust(scene, sid, "trusting the source")
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock 1.0.0")
        _install_from_the_source(scene, sid, TEAM_PING, "team-ping 1.0.0")
        # One card at a time (`_place` puts the plugin alone on a tab, uDeck started again): team-ping allowed, then
        # team-clock running unasked, on the screen when the trust is taken away.
        _place(scene, TEAM_PING)
        _allow_and_read_the_card(scene, TEAM_PING, "team-ping, trusted")
        _place(scene, TEAM_CLOCK)
        _the_card_without_asking(scene, TEAM_CLOCK, "1.0.0", "trusted, asking for nothing")

        ui.plugins_pane(machine, "opening Settings → Plugins again")
        _stop_trusting(scene, sid, "no longer trusting the source")
        # The rows' marks — the two copies', the source's catalogue's — read alike, and are read as one set (`_texts_of`);
        # the block says *Not trusted…*.
        rows = _the_marks(sid, copies=(TEAM_CLOCK, TEAM_PING))
        unverified = lambda identifier: rows(identifier) and identifier != f"source.{sid}.mark"  # noqa: E731
        on = (CATALOGUE_PLACE, f"plugin.{TEAM_CLOCK}.mark", f"plugin.{TEAM_PING}.mark")
        marks = _texts_of(machine, unverified, lambda said: said == {UNVERIFIED}, "after Stop trusting", places=on)
        expect(marks == {UNVERIFIED}, f"after Stop trusting, team-clock's and team-ping's rows are marked {marks}, not "
                                      f"{UNVERIFIED!r}")  # fmt: skip
        for plugin in (TEAM_CLOCK, TEAM_PING):
            status = (_status_becomes(machine, plugin, "unverified").get("verification") or {}).get("status")
            expect(status == "unverified", f"after Stop trusting, {plugin}'s record is {status!r}, not unverified")
        _keep_the_pane(machine, check_dir, lab, "no-longer-trusted.txt")
        _the_card_asks(scene, TEAM_CLOCK, "no longer trusted, asking for nothing")
        _put_the_panel_away(machine, "after team-clock asked")
        _place(scene, TEAM_PING)
        _the_card_asks(scene, TEAM_PING, "no longer trusted")
        _put_the_panel_away(machine, "after team-ping asked")

        _place(scene, TEAM_CLOCK)
        ui.plugins_pane(machine, "opening Settings → Plugins to trust it again")
        _trust(scene, sid, "trusting the source again", copies=(TEAM_CLOCK, TEAM_PING))
        _the_card_without_asking(scene, TEAM_CLOCK, "1.0.0", "trusted again")

        # The trust taken away by hand: uDeck reads sources.json again on the minute's tick.
        listed = _read_json(machine, SOURCES_FILE) or {}
        for source in listed.get("sources") or []:
            if source.get("id") == sid:
                source["trustedAt"] = None
        _write(machine, SOURCES_FILE, listed, "taking the trust out of sources.json by hand")
        ui.plugins_pane(machine, "opening Settings → Plugins after the hand edit")
        marks = _texts_of(machine, unverified, lambda said: said == {UNVERIFIED}, "after the hand edit",
                          TICK_SECONDS + NOTICED_SECONDS, places=on)  # fmt: skip
        expect(marks == {UNVERIFIED}, f"{TICK_SECONDS + NOTICED_SECONDS}s after the trust was taken out of {SOURCES_FILE} by "
                                      f"hand, the rows are marked {marks}, not {UNVERIFIED!r}")  # fmt: skip
        _the_card_asks(scene, TEAM_CLOCK, "its trust taken away by hand")
        _put_the_panel_away(machine, "after team-clock asked")

        ui.plugins_pane(machine, "opening Settings → Plugins to trust it once more")
        _trust(scene, sid, "trusting the source once more", copies=(TEAM_CLOCK, TEAM_PING))
        ui.plugins_pane(machine, "opening Settings → Plugins to remove the source")
        _press(machine, f"source.{sid}.remove", "pressing Remove… on the trusted source")
        _wait_until(machine, f"source.{sid}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
        _press(machine, f"source.{sid}.confirm", "confirming Remove")
        gone = _wait_for_disk(machine, lambda: _a_source(machine, sid) is None, NOTICED_SECONDS)
        expect(gone, f"after Remove, {SOURCES_FILE} says {_read_json(machine, SOURCES_FILE)!r}")
        status = (_status_becomes(machine, TEAM_CLOCK, "unverified").get("verification") or {}).get("status")
        expect(status == "unverified", f"after the trusted source was removed, team-clock's record is {status!r}")
        _the_card_asks(scene, TEAM_CLOCK, "its trusted source removed")
        _put_the_panel_away(machine, "after team-clock asked")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_name_not_official(machine, check_dir, lab):
    """A passport named *uDeck plugins*, and one of nothing but invisible characters: each source is named by its address — on its block, in Trust's words and in its mark.

    someone/not-official's passport is named *uDeck plugins*, the official
    passport's name; someone/zero-width's is U+200B, U+2060 and U+200E, which
    uDeck takes out. Looked up and added, each block is named
    `github.com/<path>`, and not-official's **Trust…** says *Trust
    github.com/someone/not-official (github.com/someone/not-official)?…*; trusted,
    its block and its row say *Trusted source: github.com/someone/not-official*.

    **Red for**: a source that dresses up as the official catalogue by its
    passport, and a name of nothing shown as one.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        for path in (NOT_OFFICIAL, ZERO_WIDTH):
            address = f"github.com/{path}"
            said, _, _ = _look_up_a_source(scene, address, path, results=("sources.add.result", "sources.add.address"))
            expect(said == address, f"Look up of {address}, whose passport has no name of its own to show, shows {said!r}")
            sid = _source_id(path, scene.github.source_id(path))
            _press(machine, "sources.add.confirm", f"pressing Add: {path}")
            row = _wait_until(machine, f"source.{sid}.plugin.{TEAM_CLOCK}.install", lambda said: said is not None,
                              CATALOGUE_SECONDS, present=True)  # fmt: skip
            expect(row is not None, f"{address}'s block lists no team-clock")
            # Named by its address, beside its address: the two read alike (`_texts_of`).
            named = _texts_of(machine, (f"source.{sid}.name", f"source.{sid}.address"), lambda said: said == {address},
                              f"{path}'s block")  # fmt: skip
            expect(named == {address}, f"{address}'s block says {named}, not its address alone")
        sid = _source_id(NOT_OFFICIAL, scene.github.source_id(NOT_OFFICIAL))
        address = f"github.com/{NOT_OFFICIAL}"
        _trust(scene, sid, "trusting not-official", name=address, address=address)
        _keep_the_pane(machine, check_dir, lab, "not-official-trusted.txt")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_screens_in_russian(machine, check_dir, lab):
    """Every stage-4 screen with uDeck in Russian, word for word with Russian.swift: the Add sheet and its token step, a source's block, Trust, Stop trusting and Remove, the marks, and the consent cards of an untrusted and a trusted copy.

    uDeck is set to Russian before it starts. **Добавить источник…** of
    github.com/someone/private-plugins without a token says it was not found
    or is private, and its token step's help names the repository and its
    owner; the line a test build carries is Russian. someone/team-plugins
    added, its block says *Без доверия…*, its rows **Не проверен**.
    team-clock, asking for nothing, asks on its card in Russian, saying where
    its code comes from. **Доверять…** says S4-08's words, and the block and
    the rows say *Доверенный источник: Team plugins*; team-ping's card asks
    for *запускать sysctl* — the capability line in Russian, by its own
    identifier — and says whose guarantee it is. **Перестать доверять…** and
    **Удалить…** say their words. Last, the official address given another
    number: Settings says so in Russian. A screenshot of each, for a person to
    read.

    **Red for**: a stage-4 screen, a mark, a warning or a card line in English
    — the consent card's capability lines included — or in other words than
    Russian.swift's.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False, updates_itself=False)
    ru = ui.RUSSIAN
    window = ru.settings_window
    try:
        machine.ssh.run(f"mkdir -p {UDECK_HOME}", "making uDeck's folder")
        _write(machine, SETTINGS, {"language": ru.code, "autoUpdateVerified": False}, "setting uDeck's language to Russian")
        app.launch(machine)
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins in Russian", language=ru)

        private = f"github.com/{PRIVATE}"
        said, _, dump = _look_up_a_source(scene, private, "a private repository in Russian", window=window)
        expect(said == RU_NOT_FOUND_OR_PRIVATE.format(address=private), f"{private} without a token, in Russian, came to {said!r}")
        owner, repository = PRIVATE.split("/")
        help_ = _wait_until(machine, "sources.add.tokenHelp", lambda said: bool(said), NOTICED_SECONDS, window=window)
        wanted = RU_TOKEN_HELP.format(owner=owner, repository=repository)
        # The accessibility helper writes a line break as ⏎ (`ax.swift`).
        expect((help_ or "").replace("⏎", "\n") == wanted, f"the token step's help in Russian says {help_!r}, not {wanted!r}")
        # Sign in, in Russian: SwiftUI gives a button no title the lab can read (R4b), so its words are read where they
        # show — the step's line once the code is declined.
        _oauth(scene, {"github.com": {}}, "github.com, every code pending")
        code, _ = _sign_in(scene, "sources.add", "in Russian", window=window)
        _oauth(scene, {"github.com": {"decisions": {code: "denied"}}}, f"denying {code}")
        declined = _wait_until(machine, "sources.add.signIn.state", lambda said: said == RU_DECLINED, SIGN_IN_SECONDS,
                               window=window)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "ru-sign-in-declined.txt", window=window)
        expect(declined == RU_DECLINED, f"a declined sign-in, in Russian, says {declined!r}")
        notice = ui.says(ui.element(dump, "sources.testBuild"))
        for host, path in (("api.github.com", "api"), ("raw.githubusercontent.com", "raw")):
            line = RU_TEST_BUILD.format(host=host, port=config.PLUGINS_PORT, path=path)
            expect(line in notice, f"a lab build says {notice!r} under Свои источники, not {line!r}")
        _close_the_source_sheet(scene, "after the private repository", window=window)

        sid, _ = _add_the_team(scene, "adding the source in Russian", window=window)
        block = _wait_until(machine, f"source.{sid}.mark", lambda said: said == RU_NOT_TRUSTED, NOTICED_SECONDS, window=window)
        expect(block == RU_NOT_TRUSTED, f"the source's block says {block!r} in Russian, not {RU_NOT_TRUSTED!r}")
        rows = _texts_of(machine, lambda identifier: identifier.startswith(f"source.{sid}.plugin.") and identifier.endswith(".mark"),
                         lambda said: said == {RU_UNVERIFIED}, "the source's rows in Russian", window=window,
                         places=(CATALOGUE_PLACE,))  # fmt: skip
        expect(rows == {RU_UNVERIFIED}, f"the source's rows are marked {rows} in Russian, not {RU_UNVERIFIED!r}")
        _keep_the_pane(machine, check_dir, lab, "ru-the-source-added.txt", window=window)
        _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock in Russian", window=window)
        _install_from_the_source(scene, sid, TEAM_PING, "team-ping in Russian", window=window)

        _place(scene, TEAM_CLOCK)
        found, texts = _the_card_asks(scene, TEAM_CLOCK, "untrusted, in Russian", header=RU_UNVERIFIED)
        asks = RU_ASKS_NOTHING_UNVERIFIED.format(name="Team clock")
        expect(asks in texts, f"team-clock's card in Russian says {texts}, not {asks!r}")
        source = ui.says(found.get(f"consent.{TEAM_CLOCK}.source"))
        wanted = RU_UNTRUSTED_SOURCE.format(repository=TEAM)
        expect(source == wanted, f"team-clock's card in Russian says {source!r} of where its code comes from, not {wanted!r}")
        _put_the_panel_away(machine, "after team-clock asked in Russian")

        ui.plugins_pane(machine, "opening Settings → Plugins in Russian to trust the source", language=ru)
        _trust(scene, sid, "trusting the source in Russian", copies=(TEAM_CLOCK, TEAM_PING), window=window,
               words=RU_TRUST_CONFIRM, trusted=RU_TRUSTED_MARK)
        _keep_the_pane(machine, check_dir, lab, "ru-the-source-trusted.txt", window=window)

        _place(scene, TEAM_PING)
        found, _ = _the_card_asks(scene, TEAM_PING, "trusted, in Russian", header=None)
        line = ui.says(found.get(f"consent.{TEAM_PING}.capability.0"))
        expect(line == RU_RUN.format(command="sysctl"), f"team-ping's card in Russian asks for {line!r}, not "
                                                        f"{RU_RUN.format(command='sysctl')!r}")  # fmt: skip
        source = _strip(ui.says(found.get(f"consent.{TEAM_PING}.source")))
        wanted = RU_TRUSTED_SOURCE.format(address=TEAM_ADDRESS, name=TEAM_NAME)
        expect(source == wanted, f"team-ping's card in Russian says {source!r} of whose guarantee it is, not {wanted!r}")
        _put_the_panel_away(machine, "after team-ping asked in Russian")

        ui.plugins_pane(machine, "opening Settings → Plugins in Russian to stop trusting the source", language=ru)
        _stop_trusting(scene, sid, "no longer trusting the source in Russian", window=window, words=RU_STOP_TRUSTING_CONFIRM,
                       untrusted=RU_NOT_TRUSTED)  # fmt: skip
        _press(machine, f"source.{sid}.remove", "pressing Удалить… on the source", window)
        warning = _wait_until(machine, f"source.{sid}.confirmText", lambda said: bool(said), NOTICED_SECONDS, window=window)
        _keep_the_pane(machine, check_dir, lab, "ru-the-warning-before-removing-the-source.txt", window=window)
        words = RU_REMOVE_THE_SOURCE.format(name=TEAM_NAME, repository=TEAM)
        expect(_strip(warning) == words, f"Удалить… in Russian said {warning!r}, not {words!r}")
        _press(machine, f"source.{sid}.cancelRemove", "leaving the source as it is", window)

        scene.github.tell("giving the official address another number", official_id=ANOTHER_REPOSITORY)
        # Its default branch a day old, so that Check now describes the repository first (`CatalogueRefresher`).
        _age_a_state(machine, CATALOGUE_STATE, AGED_DAYS, "defaultBranchReadAt")
        _the_pane_from_its_top(machine, "before Check now in Russian", language=ru)
        _press(machine, "catalogue.checkNow", "pressing Check now in Russian", window)
        trouble = _wait_until(machine, "catalogue.trouble", lambda said: said == RU_OFFICIAL_CHANGED, OPERATION_SECONDS,
                              window=window)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "ru-the-official-address-changed.txt", window=window)
        expect(trouble == RU_OFFICIAL_CHANGED, f"with the official address another repository's, Settings in Russian says "
                                               f"{trouble!r}")  # fmt: skip
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_refusals(machine, check_dir, lab):
    """What **Look up** refuses, each with its sentence and no **Add**: `http://`, git's SSH address, the official repository — before any request — one added already, one with no passport, and one that is not there.

    **Red for**: an address asked of its host that could have been refused
    before, a refusal said without what to do instead, and **Add** offered
    for something that is not a plugin repository.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        official = config.PLUGINS_REPOSITORY
        for address, words, asks in (
            (f"http://{TEAM_ADDRESS}", HTTPS_ONLY, []),
            (f"git@github.com:{TEAM}.git", OVER_SSH, []),
            (f"github.com/{official}", THE_OFFICIAL_CATALOGUE.format(official=official), []),
            (f"github.com/{MISSING}", NOT_FOUND_OR_PRIVATE.format(address=f"github.com/{MISSING}"),
             [f"/api/repos/{MISSING}"]),
            (f"github.com/{NOT_PLUGINS}", NOT_A_PLUGIN_REPOSITORY.format(repository=NOT_PLUGINS),
             [f"/api/repos/{NOT_PLUGINS}", f"/api/repositories/{scene.github.source_id(NOT_PLUGINS)}/commits/main",
              None]),
        ):
            said, heard, dump = _look_up_a_source(scene, address, address)
            expect(said == words, f"Look up of {address} says {said!r}, not {words!r}")
            expect(ui.element(dump, "sources.add.confirm") is None, f"Look up of {address} offers Add")
            paths = [r.path if r.is_api else None for r in heard]
            expect(paths == asks, f"Look up of {address} asked {described(heard)}")
            _close_the_source_sheet(scene, address)
        sid, _ = _add_the_team(scene, "adding the source")
        said, heard, dump = _look_up_a_source(scene, TEAM_PAGE, "one added already")
        words = ALREADY_ADDED.format(name=TEAM_NAME, repository=TEAM)
        expect(said == words, f"Look up of a source added already says {said!r}, not {words!r}")
        expect(ui.element(dump, "sources.add.confirm") is None, "Look up of a source added already offers Add")
        expect([r.path for r in heard] == [f"/api/repos/{TEAM}"], f"Look up of a source added already asked {described(heard)}")
        expect(len(((_read_json(machine, SOURCES_FILE) or {}).get("sources") or [])) == 1, "the source was added twice")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_link_offers_a_source(machine, check_dir, lab):
    """**Install from a link…** on a branch of someone/team-plugins, which is no fork: the not-a-fork sentence and **Add as a source…**, which opens Add a source… filled in — and once it is added, a link into it is refused with no request.

    **Red for**: a repository of its own refused with nothing to do about it,
    a button that adds before **Add** is pressed, and a link into a source
    asked of anybody.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        heard, dump = _look_up(scene, TEAM_BRANCH_LINK, "a branch of a repository of its own", came_to="link.refused")
        said = ui.says(ui.element(dump, "link.refused"))
        words = NOT_A_FORK_SAYS.format(repository=TEAM, official=config.PLUGINS_REPOSITORY)
        expect(said == words, f"{TEAM_BRANCH_LINK} is refused with {said!r}, not {words!r}")
        expect([r.path for r in heard] == [f"/api/repos/{TEAM}"], f"the link asked {described(heard)}: its description alone")
        _press(machine, "link.addAsASource", "pressing Add as a source…")
        filled = _wait_until(machine, "sources.add.field", lambda said: said == TEAM_PAGE, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "add-as-a-source.txt")
        expect(filled == TEAM_PAGE, f"Add as a source… opened the sheet with {filled!r}, not {TEAM_PAGE!r}")
        expect(not _exists(machine, SOURCES_FILE), "Add as a source… added the source before Add was pressed")

        before = _count(scene)
        _press(machine, "sources.add.lookUp", "pressing Look up on the address filled in")
        _wait_until(machine, "sources.add.confirm", lambda said: said is not None, OPERATION_SECONDS, present=True)
        _add_the_team(scene, "adding it from the link", looked_up=True, since=before)
        _close_the_link_sheet(scene, "before the second link")
        heard, dump = _look_up(scene, TEAM_BRANCH_LINK, "a branch of a source added", came_to="link.refused")
        said = ui.says(ui.element(dump, "link.refused"))
        expect(said == BRANCH_NOT_YET, f"a link into a source added is refused with {said!r}, not {BRANCH_NOT_YET!r}")
        expect(not heard, f"a link into a source added asked {described(heard)}")
        _expect_no_credential(scene)
    finally:
        scene.close()


# --- GitLab projects as sources (stage 4, R2) ------------------------------------------------
#
# The same fake answers as two GitLabs, each on a port of its own (`config.GITLAB_PORTS`), which every lab build is
# pointed at through `UDeckPluginsHostMap`: gitlab.example.test, a self-hosted GitLab that sends no limit, with
# tools/udeck-plugins (7: g1, and g2 with gl-big's 6 MB file), group/sub/team (9, three groups down) and tools/empty
# (8, a passport and no plugins/); and gitlab.com, which counts by its two limiters, with someone/gl-plugins (1001).
# Fixtures in `e2e/fixtures/plugin-repository/sources/gitlab/<host>/<path>/`.

GL_HOST = "gitlab.example.test"
GL_COM = "gitlab.com"
GL_PROJECT = f"{GL_HOST}/tools/udeck-plugins"
GL_PROJECT_PAGE = f"https://{GL_PROJECT}"
GL_NAME = "GitLab lab plugins"
GL_RENAMED = "tools/udeck-plugins-2"
GL_TEAM = f"{GL_HOST}/group/sub/team"
GL_TEAM_LINK = f"https://{GL_TEAM}/-/tree/main"
GL_TEAM_NAME = "Team on GitLab"
GL_EMPTY = f"{GL_HOST}/tools/empty"
# Private, read only with its fixture token, in PRIVATE-TOKEN (stage 4, R3b): udeck-plugins' g1.
GL_PRIVATE = f"{GL_HOST}/tools/udeck-private"
GL_PRIVATE_TOKEN = "glpat-lab-udeck-private-fixture-0001"
GL_EMPTY_NAME = "My uDeck plugins"
GL_ON_COM = f"{GL_COM}/someone/gl-plugins"
GL_ON_COM_NAME = "gitlab.com lab plugins"
GL_HELLO = "gl-hello"
GL_BIG = "gl-big"
GL_HUGE = "gl-huge"
GL_TEAM_PLUGIN = "gl-team"
GL_COM_PLUGIN = "gl-com"
# gitlab.com's two limiters (`fake-github.py`'s GitLabLimits), by the names its answers give them.
GL_MINUTE = "throttle_unauthenticated_api"
GL_HOUR = "unauthenticated_traffic_per_ip"
# What uDeck says of them (English.swift: catalogueFiles, sourceGitLabLimited, sourceNotGitLab, the notGitHub link
# refusal of linkNotGitHubAddAsASource, catalogueEmpty, fileTooLarge's message, sourcesTestBuild, pluginFrom).
FILES = "{n} files"
GITLAB_LIMITED = "{host} asked uDeck to wait: its limit of requests from this network, or for this token, is used up. "
GITLAB_COM_HINT = " Without a token gitlab.com allows only a few requests an hour from one network; a token raises the limit."
NOT_GITLAB = "{host} did not answer as GitLab. uDeck reads sources on github.com and on GitLab — gitlab.com or your own."
NOT_GITHUB = "{host} is not GitHub. A GitLab project can be added as a source of its own."
EMPTY = "The repository offers no plugins yet."
FILE_TOO_LARGE = "plugins/gl-big/big.bin is 6.0 MB; one file of a plugin may be up to 5 MB."
MANIFEST_TOO_LARGE = "plugins/gl-huge/manifest.json is 6.0 MB; one file of a plugin may be up to 5 MB."
TEST_BUILD_GITLAB = "Test build: {host} is read from http://127.0.0.1:{port}."
FROM_THE_PROJECT = "From {address} at {commit}"
# What a GitLab says of its file at a commit: the files API, by its whole path with its "/" as %2F.
GL_FILE = "/api/v4/projects/{id}/repository/files/{path}/raw"


def check_source_add_gitlab(machine, check_dir, lab):
    """**Add a source…** of a GitLab project in nested groups, pasted as a page under `/-/`: Look up asks for it by its encoded path once, on its host's own port, everything after by its number; Add names it from its passport.

    `https://gitlab.example.test/group/sub/team/-/tree/main` comes to
    `group/sub/team`. From the press on, the fake's log holds, on
    gitlab.example.test's own port and nowhere else, `GET
    /api/v4/projects/group%2Fsub%2Fteam` — the one request ever addressed by its
    path, `%2F` as it was sent — then `/projects/9/repository/branches/main` and
    the passport at that commit through the files API. The sheet shows the
    passport's name, and a test build says where it reads gitlab.example.test
    and gitlab.com from. **Add**: every request of it after that is to
    `/api/v4/projects/9/…`, on its port; the block is named *Team on GitLab*,
    its address `gitlab.example.test/group/sub/team`, and its row says
    **Unverified**; `sources.json` holds provider `gitlab`, the host, the path,
    remoteID 9 and the id derived from them. No request carries a credential.

    **Red for**: a project asked for by its path after Look up, a GitLab's
    request on another port, a path whose `%2F` went decoded, and an id that is
    not the derived one.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_TEAM)
        n1 = scene.github.project_commit(GL_TEAM, "n1")
        said, looked, dump = _look_up_a_source(scene, GL_TEAM_LINK, "a GitLab project in nested groups")
        expect(said == GL_TEAM_NAME, f"Look up of {GL_TEAM_LINK} shows {said!r}, not its passport's name {GL_TEAM_NAME!r}")
        expect(ui.element(dump, "sources.add.confirm") is not None, "Look up found the project and offers no Add")
        wanted = [("/api/v4/projects/group%2Fsub%2Fteam", ""), (f"/api/v4/projects/{number}/repository/branches/main", ""),
                  (GL_FILE.format(id=number, path="udeck-plugins.json"), f"ref={n1}")]
        heard = [(r.raw_path, r.query) for r in looked]
        expect(heard == wanted, f"Look up asked {_described_gitlab(looked)}: the project by its encoded path once, its "
                                "head and its passport by its number, and nothing else")  # fmt: skip
        _expect_on_its_port(looked, GL_HOST, "Look up")
        notice = ui.says(ui.element(dump, "sources.testBuild"))
        for host, port in config.GITLAB_PORTS.items():
            line = TEST_BUILD_GITLAB.format(host=host, port=port)
            expect(line in notice, f"a lab build says {notice!r} under Your sources, not {line!r}")

        sid, added = _add_a_gitlab(scene, GL_TEAM, GL_TEAM_NAME, "adding it", plugin=GL_TEAM_PLUGIN, looked_up=True)
        astray = [r for r in added if r.is_gitlab and not _of_the_project(r, number)]
        expect(not astray, f"after Look up, uDeck asked the project otherwise than by its number: {_described_gitlab(astray)}")
        _expect_on_its_port(added, GL_HOST, "Add")
        expect(any(r.raw_path == f"/api/v4/projects/{number}/repository/tree" for r in added),
               f"Add read no listing of {GL_TEAM} by its number: {_described_gitlab(added)}")
        dump = _keep_the_pane(machine, check_dir, lab, "the-gitlab-source-added.txt",
                              showing=f"source.{sid}.plugin.{GL_TEAM_PLUGIN}.mark")
        address = ui.says(ui.element(dump, f"source.{sid}.address"))
        expect(address == GL_TEAM, f"the source's block names its address {address!r}, not {GL_TEAM!r}")
        mark = ui.says(ui.element(dump, f"source.{sid}.plugin.{GL_TEAM_PLUGIN}.mark"))
        expect(mark == UNVERIFIED, f"{GL_TEAM_PLUGIN}'s row in the source's block is marked {mark!r}, not {UNVERIFIED!r}")
        source = _the_source(machine)
        expect(source == {"id": sid, "provider": "gitlab", "host": GL_HOST, "path": "group/sub/team", "remoteID": number,
                          "access": "none", "trustedAt": None, "addedAt": (source or {}).get("addedAt")}
               and (source or {}).get("addedAt"),
               f"{SOURCES_FILE} says {source!r}: the id derived from its host and the number {number}, anonymous")  # fmt: skip
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_gitlab_install(machine, check_dir, lab):
    """**Install** of gl-hello from a GitLab project: its listing followed across pages, every file from the files API alone, the hashes git's, the record GitLab's — and its row counts files, not bytes, and opens on the project's own host.

    tools/udeck-plugins added: the read after **Add** lists `plugins`
    recursively page after page — the fake answers three entries to a page,
    and gl-hello alone has six — and gl-hello's row says *4 files*, no bytes,
    and its **Open on gitlab.example.test** carries
    `https://gitlab.example.test/tools/udeck-plugins/-/tree/<g1>/plugins/gl-hello`.
    **Install**: from the click on, the log holds the four files of
    `plugins/gl-hello/` at g1, each once, through `/api/v4/projects/7/repository/files/…/raw`,
    and nothing else — no raw host, nothing of GitHub; the folder hashes to the
    fixture's tree; `installed.json` says the source's id, `repository` provider
    `gitlab` on gitlab.example.test at tools/udeck-plugins, the default branch,
    and unverified by `null`; the row says where it came from. **Earlier
    versions…** lists 1.0.0, asking the folder's history on main by the
    project's number and nothing else: g1 is the head, its listing kept and its
    manifest fetched by the catalogue's read. Then main moves to g3 — which
    leaves gl-hello as g2 made it — and **Check now** on the source reads it:
    **Earlier versions…** opened again lists 1.1.0 and 1.0.0, asking the
    history again and one GraphQL request about g2 alone — the one commit of
    gl-hello's history whose listing is not kept: g3 is the head, g1 what is
    installed.

    **Red for**: a listing read past its first page, a file taken from anywhere
    but the files API, a size shown that GitLab never gave, a page on the lab's
    port, a copy recorded as GitHub's, a copy's history asked of anything but
    its project by its number, a manifest per request where GraphQL answers a
    dozen, and a commit's manifest asked about twice.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_PROJECT)
        g1 = scene.github.project_commit(GL_PROJECT, "g1")
        sid, added = _add_a_gitlab(scene, GL_PROJECT, GL_NAME, "adding tools/udeck-plugins", link=GL_PROJECT_PAGE)
        pages = sorted(_page(r) for r in added if r.raw_path == f"/api/v4/projects/{number}/repository/tree"
                       and "path=plugins" in r.query)  # fmt: skip
        expect(pages == [1, 2], f"the listing of plugins/ at g1 was asked page by page as {pages}, not [1, 2]; uDeck "
                                f"asked {_described_gitlab(added)}")  # fmt: skip
        row = f"source.{sid}.plugin.{GL_HELLO}"
        files = scene.github.project_files(GL_PROJECT, "g1", f"plugins/{GL_HELLO}")
        size = _wait_until(machine, f"{row}.size", lambda said: bool(said), NOTICED_SECONDS)
        expect(size == FILES.format(n=len(files)), f"gl-hello's row says {size!r} of its size, not {FILES.format(n=len(files))!r}")
        page = _wait_until(machine, f"{row}.page", lambda said: bool(said), NOTICED_SECONDS)
        wanted = f"{GL_PROJECT_PAGE}/-/tree/{g1}/plugins/{GL_HELLO}"
        expect(page == wanted, f"gl-hello's Open on {GL_HOST} opens {page!r}, not {wanted!r}")
        _keep_the_pane(machine, check_dir, lab, "the-gitlab-row.txt", showing=f"{row}.page")

        record, asked = _install_from_the_source(scene, sid, GL_HELLO, "gl-hello from the GitLab project")
        heard = sorted((r.raw_path, r.query) for r in asked)
        wanted = sorted((GL_FILE.format(id=number, path=f"plugins%2F{GL_HELLO}%2F" + path.split("/", 2)[2].replace("/", "%2F")),
                         f"ref={g1}") for path in files)  # fmt: skip
        expect(heard == wanted, f"installing gl-hello, uDeck asked {_described_gitlab(asked)}: each of its files once, "
                                "through the files API at g1, and nothing else")  # fmt: skip
        _expect_on_its_port(asked, GL_HOST, "installing gl-hello")
        tree = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{GL_HELLO}", "hashing the installed folder")
        expect(tree == scene.github.project_tree(GL_PROJECT, "g1", f"plugins/{GL_HELLO}"),
               f"the folder uDeck installed hashes to {tree}, not g1's plugins/{GL_HELLO}")
        wanted = {"source": sid, "repository": {"provider": "gitlab", "host": GL_HOST, "path": "tools/udeck-plugins"},
                  "ref": {"kind": "default", "name": "main"}, "commit": g1, "version": "1.0.0"}  # fmt: skip
        wrong = {key: record.get(key, "(missing)") for key, value in wanted.items() if record.get(key, "(missing)") != value}
        expect(not wrong, f"installed.json says {wrong} of gl-hello, where the project's copy has {({k: wanted[k] for k in wrong})}")
        verification = record.get("verification") or {}
        expect(verification.get("status") == "unverified" and "by" in verification and verification.get("by") is None,
               f"installed.json's verification of gl-hello is {verification!r}: unverified, by nobody")
        said = _wait_until(machine, f"plugin.{GL_HELLO}.from",
                           lambda said: said == FROM_THE_PROJECT.format(address=GL_PROJECT, commit=g1[:7]), NOTICED_SECONDS)
        expect(said == FROM_THE_PROJECT.format(address=GL_PROJECT, commit=g1[:7]), f"gl-hello's row says {said!r} of where it came from")

        before = _count(scene)
        _press(machine, f"plugin.{GL_HELLO}.earlier", "opening Earlier versions… of gl-hello")
        line = f"plugin.{GL_HELLO}.history.1.0.0"
        listed = _wait_until(machine, line, lambda said: said is not None, OPERATION_SECONDS, present=True)
        asked = _since(scene, before)
        _keep_the_pane(machine, check_dir, lab, "earlier-versions-of-the-gitlab-copy.txt", showing=line)
        expect(listed is not None, f"Earlier versions… of gl-hello lists no 1.0.0; uDeck asked {_described_gitlab(asked)}")
        history = [r for r in asked if r.raw_path == f"/api/v4/projects/{number}/repository/commits"]
        expect(len(history) == 1 and "ref_name=main" in history[0].query
               and "path=plugins%2Fgl-hello" in history[0].query.replace("/", "%2F"),
               f"Earlier versions… of gl-hello asked {_described_gitlab(asked)}: the folder's history on main, by the "
               "project's number, once")  # fmt: skip
        rest = [r for r in asked if r not in history]
        expect(not rest, f"Earlier versions… of gl-hello also asked {_described_gitlab(rest)}: its history alone — g1 is "
                         "the head, its manifest fetched by the catalogue's read")  # fmt: skip
        _expect_on_its_port(asked, GL_HOST, "Earlier versions… of gl-hello")

        # main moves to g3, which leaves gl-hello as g2 made it: the history read again, and g2's manifest — the one
        # commit of it whose listing is not kept — asked in one GraphQL request.
        g3 = scene.github.project_commit(GL_PROJECT, "g3")
        scene.github.tell("moving tools/udeck-plugins' main to g3", gitlab={GL_HOST: {"projects": {"tools/udeck-plugins": {"main": "g3"}}}})
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        moved = _wait_for_disk(machine, lambda: (_read_json(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json") or {})
                               .get("head") == g3, CATALOGUE_SECONDS)  # fmt: skip
        expect(moved, f"after Check now with main at g3, the source's state says "
                      f"{(_read_json(machine, f'{UDECK_HOME}/catalogue/{sid}/state.json') or {}).get('head')!r}")  # fmt: skip
        _press(machine, f"plugin.{GL_HELLO}.earlier", "closing Earlier versions… of gl-hello")
        before = _count(scene)
        _press(machine, f"plugin.{GL_HELLO}.earlier", "opening Earlier versions… of gl-hello at g3")
        line = f"plugin.{GL_HELLO}.history.1.1.0"
        listed = _wait_until(machine, line, lambda said: said is not None, OPERATION_SECONDS, present=True)
        asked = _since(scene, before)
        _keep_the_pane(machine, check_dir, lab, "earlier-versions-of-the-gitlab-copy-at-g3.txt", showing=line)
        expect(listed is not None, f"Earlier versions… of gl-hello at g3 lists no 1.1.0; uDeck asked {_described_gitlab(asked)}")
        history = [r for r in asked if r.raw_path == f"/api/v4/projects/{number}/repository/commits"]
        graphql = [r for r in asked if r.is_graphql]
        expect(len(history) == 1 and [r.graphql_commits for r in graphql] == [1],
               f"Earlier versions… at g3 asked {_described_gitlab(asked)}: the history once and one GraphQL request about "
               "g2 alone — g1 installed and known, g3 the head")  # fmt: skip
        rest = [r for r in asked if r not in history and r not in graphql]
        expect(not rest, f"Earlier versions… at g3 also asked {_described_gitlab(rest)}: no manifest through the files API")
        _expect_on_its_port(asked, GL_HOST, "Earlier versions… of gl-hello at g3")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_gitlab_renamed(machine, check_dir, lab):
    """The GitLab project renamed, its number the same: the daily describe, by its number, writes the new path back; the source's id, and the copy's record, stay.

    tools/udeck-plugins added and gl-hello installed from it. The fake serves
    project 7 as tools/udeck-plugins-2. With the source's default branch a day
    old, **Check now** on its block describes it — `/api/v4/projects/7` — and
    `sources.json` says the new path under the same id and number; the block
    shows it, and gl-hello's page is on the new path. From the rename on, every
    request is to `/api/v4/projects/7…`, never by a path; gl-hello's record is
    still the source's.

    **Red for**: a project asked for by its path after it was added, a new path
    not written back, an id or a record that changed with the path.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_PROJECT)
        g1 = scene.github.project_commit(GL_PROJECT, "g1")
        sid, _ = _add_a_gitlab(scene, GL_PROJECT, GL_NAME, "adding tools/udeck-plugins", link=GL_PROJECT_PAGE)
        _install_from_the_source(scene, sid, GL_HELLO, "gl-hello before the rename")

        renamed = _count(scene)
        scene.github.tell("renaming tools/udeck-plugins", gitlab={GL_HOST: {"served": {GL_RENAMED: "tools/udeck-plugins"}}})
        _age_a_state(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json", AGED_DAYS, "defaultBranchReadAt")
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source")
        written = _wait_for_disk(machine, lambda: (_the_source(machine) or {}).get("path") == GL_RENAMED, CATALOGUE_SECONDS)
        heard = _since(scene, renamed)
        expect(written, f"the project was renamed and {SOURCES_FILE} says {_the_source(machine)!r}; uDeck asked "
                        f"{_described_gitlab(heard)}")  # fmt: skip
        source = _the_source(machine) or {}
        expect(source.get("id") == sid and source.get("remoteID") == number, f"the renamed source is {source!r}, not {sid}")
        expect(any(r.raw_path == f"/api/v4/projects/{number}" for r in heard), f"no describe by its number: {_described_gitlab(heard)}")
        astray = [r for r in heard if r.is_gitlab and not _of_the_project(r, number)]
        expect(not astray, f"after the rename, uDeck asked the project otherwise than by its number: {_described_gitlab(astray)}")
        address = _wait_until(machine, f"source.{sid}.address", lambda said: said == f"{GL_HOST}/{GL_RENAMED}", NOTICED_SECONDS)
        expect(address == f"{GL_HOST}/{GL_RENAMED}", f"the source's block names it {address!r}")
        page = _wait_until(machine, f"source.{sid}.plugin.{GL_HELLO}.page", lambda said: GL_RENAMED in (said or ""),
                           NOTICED_SECONDS)
        expect(page == f"https://{GL_HOST}/{GL_RENAMED}/-/tree/{g1}/plugins/{GL_HELLO}", f"gl-hello's page is {page!r}")
        _keep_the_pane(machine, check_dir, lab, "after-the-gitlab-rename.txt", showing=f"source.{sid}.plugin.{GL_HELLO}.page")
        expect((_record(machine, GL_HELLO) or {}).get("source") == sid, f"after the rename gl-hello's record is {_record(machine, GL_HELLO)!r}")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_gitlab_too_large(machine, check_dir, lab):
    """A GitLab file larger than 5 MB, which its listing never sized: refused as it arrives — asked once — nothing installed, staging empty.

    tools/udeck-plugins at g2: gl-big's row offers **Install**, its listing
    giving no size to refuse it by. **Install**: `plugins/gl-big/big.bin`, made
    when the fake started, 6 MB, is asked for once and refused as it arrives —
    *"plugins/gl-big/big.bin is 6.0 MB; one file of a plugin may be up to 5 MB."*
    on the row — and there is no `plugins/gl-big`, no record of it, and nothing
    in `~/.udeck/staging`.

    **Red for**: a file past rule 8 installed, asked again, or left in staging;
    and a plugin refused before anything arrived, for a size its host never lists.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", gitlab={GL_HOST: {"projects": {"tools/udeck-plugins": {"main": "g2"}}}})
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_PROJECT)
        sid, _ = _add_a_gitlab(scene, GL_PROJECT, GL_NAME, "adding tools/udeck-plugins at g2", link=GL_PROJECT_PAGE,
                               plugin=GL_BIG)
        row = f"source.{sid}.plugin.{GL_BIG}"
        before = _count(scene)
        _press(machine, f"{row}.install", "installing gl-big")
        problem = _wait_until(machine, f"{row}.problem", lambda said: bool(said), OPERATION_SECONDS)
        asked = _since(scene, before)
        _keep_the_pane(machine, check_dir, lab, "a-file-too-large.txt")
        expect(problem is not None and FILE_TOO_LARGE in problem, f"Install of gl-big says {problem!r}, not {FILE_TOO_LARGE!r}; "
                                                                  f"uDeck asked {_described_gitlab(asked)}")  # fmt: skip
        big = GL_FILE.format(id=number, path="plugins%2Fgl-big%2Fbig.bin")
        expect([r.raw_path for r in asked].count(big) == 1, f"big.bin was asked {[r.raw_path for r in asked].count(big)} times: "
                                                            f"{_described_gitlab(asked)}")  # fmt: skip
        expect(not _record(machine, GL_BIG), f"installed.json has a record of gl-big: {_record(machine, GL_BIG)!r}")
        expect(not _exists(machine, f"{UDECK_HOME}/plugins/{GL_BIG}"), "a plugins/gl-big was put in place")
        staging = machine.ssh.ask(f"ls -A {UDECK_HOME}/staging 2>/dev/null || true", "looking into staging").stdout.strip()
        expect(not staging, f"~/.udeck/staging holds {staging!r} after the refusal")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_gitlab_manifest_too_large(machine, check_dir, lab):
    """A GitLab manifest larger than 5 MB: its row says the file is too large, as rule 8 says it — asked for once, and not again by the next read.

    tools/udeck-plugins at g3, whose gl-huge has a `manifest.json` made when
    the fake starts — 6 MB — and a listing that gives no size to refuse it by.
    After **Add**: gl-huge's row says *plugins/gl-huge/manifest.json is 6.0 MB;
    one file of a plugin may be up to 5 MB.*, offers no **Install**, and the
    log holds that manifest asked for once. **Check now** on the source, its
    head unchanged: the manifest is not asked for again, and the row says the
    same.

    **Red for**: a manifest past rule 8 said as one that could not be fetched,
    and one asked for again at every read.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", gitlab={GL_HOST: {"projects": {"tools/udeck-plugins": {"main": "g3"}}}})
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_PROJECT)
        sid, added = _add_a_gitlab(scene, GL_PROJECT, GL_NAME, "adding tools/udeck-plugins at g3", link=GL_PROJECT_PAGE)
        row = f"source.{sid}.plugin.{GL_HUGE}"
        state = _wait_until(machine, f"{row}.state", lambda said: said == MANIFEST_TOO_LARGE, NOTICED_SECONDS)
        dump = _keep_the_pane(machine, check_dir, lab, "a-manifest-too-large.txt", showing=f"{row}.state")
        manifest = GL_FILE.format(id=number, path=f"plugins%2F{GL_HUGE}%2Fmanifest.json")
        expect(state == MANIFEST_TOO_LARGE, f"gl-huge's row says {state!r}, not {MANIFEST_TOO_LARGE!r}; uDeck asked "
                                            f"{_described_gitlab(added)}")  # fmt: skip
        expect(ui.element(dump, f"{row}.install") is None, "gl-huge, its manifest past 5 MB, is offered Install")
        asked = [r.raw_path for r in added].count(manifest)
        expect(asked == 1, f"gl-huge's manifest was asked {asked} times reading the source after Add: {_described_gitlab(added)}")

        # The read ends when the source's state says so: every request of it is in the log by then.
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        succeeded = (_read_json(machine, state_file) or {}).get("lastSuccess")
        machine.sleep(1.1)  # the state's times are whole seconds: the next read's is another
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source, its head unchanged")
        read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") != succeeded,
                              CATALOGUE_SECONDS)  # fmt: skip
        again = _since(scene, before)
        head = f"/api/v4/projects/{number}/repository/branches/main"
        expect(read and head in [r.raw_path for r in again],
               f"Check now on the source did not read it to its end: {_described_gitlab(again)}")  # fmt: skip
        expect(manifest not in [r.raw_path for r in again],
               f"Check now asked for gl-huge's manifest again, refused for its size before: {_described_gitlab(again)}")
        state = _wait_until(machine, f"{row}.state", lambda said: said == MANIFEST_TOO_LARGE, NOTICED_SECONDS)
        expect(state == MANIFEST_TOO_LARGE, f"after Check now gl-huge's row says {state!r}")
        _expect_on_its_port(added + again, GL_HOST, "reading gl-huge's source")
        _expect_no_credential(scene)
    finally:
        scene.close()


# --- Private sources (stage 4, R3b) --------------------------------------------------------

WRONG_PROVIDER = "This looks like a GitHub token, and {host} is GitLab: uDeck did not send it."
TOKEN_MISSING = "is read with a token, and uDeck keeps none for it, so nothing was sent."
# What uDeck says of a token the host refused, of one whose scope falls short, of a source that says it moved, of a
# classic token's write scope and of the clipboard it cleared (English.swift: sourceTokenRejected, sourceTokenScope,
# sourceMoved, sourceTokenWriteScope, sourceTokenClipboardCleared — S4-20 items 3, 4, 6, 21 and 20).
TOKEN_REJECTED = " did not accept the token for {address}: it is wrong, has expired or was revoked. uDeck sends nothing " \
                 "more with it; paste a new one under Token…"
TOKEN_SCOPE = "The token for {address} may not read it: {host} wants a token with read_api."
MOVED = "{address} says it has moved. uDeck does not take a token to another address: remove this source and add it " \
        "at its new address."
WRITE_SCOPE = "This classic token has the repo scope: it can also write to every repository you can reach. uDeck only " \
              "reads; a fine-grained token with Contents read-only is safer."
CLIPBOARD_CLEARED = "The token was removed from the clipboard."
# The fixture tokens the fake is told of besides each private repository's own (`tokens`, `read_repository_tokens`):
# the private repository's token rotated, a classic one in its place, and a GitLab token that may not use the API.
ROTATED_TOKEN = "github_pat_lab_private_plugins_rotated_0002"
CLASSIC_TOKEN = "ghp_lab_classic_private_plugins_fixture_0001"
NARROW_TOKEN = "glpat-lab-udeck-private-read-repository-0001"
# The number someone/private-plugins says it moved to (`moved`): a repository nobody has.
MOVED_TO = 900000399
# uDeck's Keychain item of tokens, as `KeychainCredentialStore` names it for the lab build's bundle.
TOKENS_ITEM = f"-s {app.BUNDLE_ID}.sources -a {'tokens'}"
# How long the lab waits, with a refused source due by every schedule, for a read nobody pressed for: the launch's
# few seconds, the pane opened, and the minute's tick once and a half.
REFUSED_QUIET_SECONDS = 90
# What GitHub allows an address in an hour without a token: a token's own hour says more is left.
LIMIT_WITHOUT_A_TOKEN = 60
GITHUB_TOKEN_PAGE = ("https://github.com/settings/personal-access-tokens/new?name=uDeck%3A%20private-plugins"
                     "&description=Read-only%2C%20for%20uDeck%20to%20read%20plugins%20from%20someone%2Fprivate-plugins."
                     "&target_name=someone&expires_in=366&contents=read")
GITLAB_TOKEN_PAGE = ("https://gitlab.example.test/-/user_settings/personal_access_tokens?name=uDeck%3A%20tools%2Fudeck-private"
                     "&description=Read-only%2C%20for%20uDeck%20to%20read%20plugins%20from%20tools%2Fudeck-private."
                     "&scopes=read_api")


def _the_token_step(scene, address, page, secret, name, label, paste=False):
    """`address` looked up without a token — not found, or private — its token step's page checked, the token in the
    guest's file `secret` (`ui.keep_secret`) typed into it — or pasted, `paste` — and looked up again: uDeck's
    requests from that press on, once the sheet shows `name`."""
    machine = scene.machine
    said, _, _ = _look_up_a_source(scene, f"https://{address}", f"{label}, without a token")
    expect(said == NOT_FOUND_OR_PRIVATE.format(address=address), f"{address} without a token came to {said!r}")
    link = _wait_until(machine, "sources.add.makeToken", lambda said: said == page, NOTICED_SECONDS)
    expect(link == page, f"Make a token on its host opens {link!r}, not {page!r}")
    put = ui.paste_secret if paste else ui.enter_secret
    put(machine, "sources.add.tokenField", secret, f"{'pasting' if paste else 'typing'} the lab's fixture token: {label}")
    if paste:
        # The pasteboard held the token when it was pasted — read before Return, which adds the source at once (0.8.7):
        # what Add does to it is uDeck's, not a copy that failed.
        expect(ui.pasteboard_holds(machine, secret, f"reading the pasteboard after the paste: {label}"),
               "the lab pasted the token, and the pasteboard did not hold it: the paste proves nothing")
    before = _count(scene)
    # Return in the token's field — its own action, Look up with the token — where the focus was proven. What it finds
    # is added at once (0.8.7): the token was pasted to add it.
    ui.press_return(machine, f"pressing Return in the token field: {label}")
    deadline = machine.clock() + OPERATION_SECONDS + CATALOGUE_SECONDS
    said = None
    while machine.clock() < deadline:
        if (_the_source(machine) or {}).get("access") == "token":
            break
        problem = ui.reads(machine, "sources.add.problem", f"reading what the token step said: {label}")
        if problem and "Keychain" in problem:
            raise LabError(f"keeping the token: {label}", f"this machine's Keychain refused uDeck: {problem!r}")
        said = ui.reads(machine, "sources.add.result", f"reading what the token step found: {label}") or said
        machine.sleep(2)
    asked = _since(scene, before)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-token-step-{re.sub(r'[^a-z0-9]+', '-', label.lower())}.txt")
    source = _the_source(machine) or {}
    expect(source.get("access") == "token", f"looked up with its token, {address} was not added with it — the sheet "
                                            f"said {said!r}; uDeck asked {_described_gitlab(asked)}")  # fmt: skip
    shown = _wait_until(machine, f"source.{source['id']}.name", lambda said: _strip(said) == name, CATALOGUE_SECONDS)
    expect(_strip(shown) == name, f"added with its token, {address}'s block is named {shown!r}, not {name!r}")
    return asked


def _add_with_its_token(scene, sid, label):
    """What the token step added at once (0.8.7; until then, **Add** pressed on what it found): the source's block
    named, its entry `access: token` under `sid` — the runner's Keychain refusing uDeck is the token step's lab problem —
    and its first read with the token to its end."""
    machine = scene.machine
    before = _count(scene)
    source = _the_source(machine) or {}
    expect(source.get("id") == sid and source.get("access") == "token", f"added with its token, {SOURCES_FILE} says {source!r}")
    _wait_until(machine, f"source.{sid}.name", lambda said: bool(said), CATALOGUE_SECONDS)
    # The read Add starts, to its end: while it runs the block's Check now and Token… are not offered, and a change
    # of the fake's would land in it rather than in what the check presses next.
    state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
    read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") is not None,
                          CATALOGUE_SECONDS)  # fmt: skip
    expect(read, f"{CATALOGUE_SECONDS}s after Add, the source had not been read with its token: {_read_json(machine, state_file)!r}")
    machine.sleep(1)
    return _since(scene, before)


def _expect_the_token_only_at(heard, routes, what):
    """Every request that carried a token was taken, and was one of `routes` (path prefixes): a token goes to its own
    source's API alone — never the raw host, the official repository or another source."""
    carried = [r for r in heard if r.credential != "none"]
    astray = [r for r in carried if r.credential != "accepted" or not any(r.raw_path.startswith(route) for route in routes)]
    expect(not astray, f"{what}: a token went where it may not, or was refused: {_described_gitlab(astray)}")
    return carried


def check_source_private_github(machine, check_dir, lab):
    """A private GitHub repository: not found without a token; its token step — the page that makes one, exactly — and
    the fixture token; added, read and installed from with it through the API alone; then its token forgotten.

    someone/private-plugins, private in the fake, looked up without a token says it could not be found or is private,
    and **Make a token on github.com** carries GitHub's pre-filled page exactly. The fixture token typed in and looked
    up: the sheet names it *Team plugins*; **Add** keeps the token — `sources.json` says `access: token` — and the
    log holds every request with the token taken, on `/api/repos/someone/private-plugins` (the one check) and
    `/api/repositories/900000301/…` alone: its passport and files through `contents`, never the raw host. team-clock
    installs from it — its files through `contents` with the token, nothing from the raw host, which answers a private
    repository's files 404. **Token…** → **Forget the token**: `access: none`, the source read without one again — not
    found — and no request carries a token from then on. uDeck quit, `access: token` written back by hand and uDeck
    launched again: **Check now** says it keeps no token for the source, and nothing is asked of it.

    **Red for**: a token sent anywhere but its source's own API, a private repository's file taken from the raw host,
    a token kept that read nothing, a forgotten token still sent or still in the Keychain, and a source whose token is
    missing read without one.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.source_id(PRIVATE)
        sid = _source_id(PRIVATE, number)
        start = _count(scene)
        looked = _the_token_step(scene, f"github.com/{PRIVATE}", GITHUB_TOKEN_PAGE,
                                 _secret(scene, "github-private", PRIVATE_TOKEN), TEAM_NAME, "the private repository")
        expect(any(r.raw_path == f"/api/repos/{PRIVATE}" and r.credential == "accepted" for r in looked),
               f"the token's check was not the repository by its name, taken: {_described_gitlab(looked)}")
        added = _add_with_its_token(scene, sid, "the private repository")
        routes = [f"/api/repos/{PRIVATE}", f"/api/repositories/{number}"]
        carried = _expect_the_token_only_at(_since(scene, start), routes, "adding the private repository")
        expect(any("/contents/" in r.raw_path for r in carried), f"no file was read through contents: {_described_gitlab(added)}")
        raw = [r for r in _since(scene, start) if r.raw_path.startswith(f"/raw/{PRIVATE}")]
        expect(not raw, f"the private repository's files were asked of the raw host: {_described_gitlab(raw)}")
        record, asked = _install_from_the_source(scene, sid, TEAM_CLOCK, "team-clock from the private repository")
        expect(record.get("source") == sid, f"team-clock's record is {record!r}")
        _expect_the_token_only_at(asked, routes, "installing team-clock")
        expect(all(r.credential == "accepted" for r in asked if r.raw_path.startswith(f"/api/repositories/{number}")),
               f"installing from the private repository, a request went without its token: {_described_gitlab(asked)}")
        # Its files came through contents, every one with the token — and not one from the raw host, which the fake
        # answers 404 for a private repository as GitHub does.
        files = [r for r in asked if r.raw_path.startswith(f"/api/repositories/{number}/contents/")]
        expect(files and all(r.credential == "accepted" for r in files),
               f"installing team-clock, its files did not come through contents with the token: {_described_gitlab(asked)}")
        raw = [r for r in asked if r.raw_path.startswith("/raw/")]
        expect(not raw, f"installing from the private repository, the raw host was asked: {_described_gitlab(raw)}")

        forgot = _count(scene)
        _open_token(machine, sid, "to forget the token")
        _press(machine, f"source.{sid}.token.forget", "pressing Forget the token")
        gone = _wait_for_disk(machine, lambda: (_the_source(machine) or {}).get("access") == "none", CATALOGUE_SECONDS)
        expect(gone, f"after Forget the token, {SOURCES_FILE} says {_the_source(machine)!r}")
        said = _wait_until(machine, f"source.{sid}.state", lambda said: bool(said) and "could not be found" in said,
                           CATALOGUE_SECONDS)  # fmt: skip
        after = _since(scene, forgot)
        _keep_the_pane(machine, check_dir, lab, "the-token-forgotten.txt")
        expect(not [r for r in after if r.credential != "none"],
               f"after the token was forgotten, a request still carried one: {_described_gitlab(after)}")
        expect(said is not None, f"read without its token, the private source's block says {said!r}")

        # Forgotten in the Keychain, not only in sources.json: uDeck quit, the entry set back to `access: token` by
        # hand, and uDeck launched again keeps no token for the source — it says so, and asks nothing of it.
        app.quit_app(machine, "ending uDeck to see the forgotten token is gone from the Keychain")
        listed = _read_json(machine, SOURCES_FILE) or {}
        for entry in listed.get("sources") or []:
            if entry.get("id") == sid:
                entry["access"] = "token"
        _write_file(machine, SOURCES_FILE, json.dumps(listed, indent=2))
        relaunched = _count(scene)
        app.launch(machine)
        ui.plugins_pane(machine, "opening Settings → Plugins after the relaunch")
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source set back to a token by hand")
        missing = _wait_until(machine, f"source.{sid}.state", lambda said: bool(said) and TOKEN_MISSING in said,
                              CATALOGUE_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "a-token-gone-from-the-keychain.txt")
        expect(missing is not None and TOKEN_MISSING in missing,
               f"set back to a token after Forget, the source's block says {missing!r}: the token was not forgotten in "
               f"the Keychain, or uDeck read the source without it")  # fmt: skip
        asked = [r for r in _since(scene, relaunched)
                 if r.raw_path.startswith((f"/api/repositories/{number}", f"/api/repos/{PRIVATE}", f"/raw/{PRIVATE}"))]
        expect(not asked, f"a source whose token is missing was asked anyway: {_described_gitlab(asked)}")
    finally:
        scene.close()


def check_source_private_gitlab(machine, check_dir, lab):
    """A private GitLab project: not found without a token; the fixture token in PRIVATE-TOKEN; added and installed from.

    tools/udeck-private on gitlab.example.test, looked up without a token, could not be found or is private; **Make a
    token on gitlab.example.test** carries GitLab's pre-filled page exactly. The fixture token looked up and added:
    `access: token`, and every request carrying it taken, on the project's own routes on its own port. gl-hello
    installs from it through the files API, every file with the token.

    **Red for**: a GitLab token sent anywhere but its project, or in a header GitLab does not read for it.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_PRIVATE)
        sid = _source_id("tools/udeck-private", number, host=GL_HOST, provider="gitlab")
        start = _count(scene)
        _the_token_step(scene, GL_PRIVATE, GITLAB_TOKEN_PAGE, _secret(scene, "gitlab-private", GL_PRIVATE_TOKEN), GL_NAME,
                        "the private project")
        _add_with_its_token(scene, sid, "the private project")
        routes = ["/api/v4/projects/tools%2Fudeck-private", f"/api/v4/projects/{number}", "/api/graphql"]
        _expect_the_token_only_at(_since(scene, start), routes, "adding the private project")
        _expect_on_its_port(_since(scene, start), GL_HOST, "adding the private project")
        record, asked = _install_from_the_source(scene, sid, GL_HELLO, "gl-hello from the private project")
        expect(record.get("source") == sid, f"gl-hello's record is {record!r}")
        files = [r for r in asked if r.raw_path.startswith(f"/api/v4/projects/{number}/repository/files/")]
        expect(files and all(r.credential == "accepted" for r in files),
               f"installing from the private project, its files went without its token: {_described_gitlab(asked)}")
        _expect_the_token_only_at(asked, routes, "installing gl-hello")

        # Its address changed by hand to another host while uDeck runs — its id derived anew, as `sources.json` must
        # have it (an id carries its host): the token checked with gitlab.example.test goes nowhere else. The new
        # source keeps no token, says so, and nothing is asked of gitlab.com — with a token or without.
        moved_sid = _source_id("tools/udeck-private", number, host=GL_COM, provider="gitlab")
        listed = _read_json(machine, SOURCES_FILE) or {}
        for entry in listed.get("sources") or []:
            if entry.get("id") == sid:
                entry["id"], entry["host"] = moved_sid, GL_COM
        _write_file(machine, SOURCES_FILE, json.dumps(listed, indent=2))
        edited = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the source whose address was changed by hand")
        _wait_until(machine, f"source.{moved_sid}.checkNow", lambda said: said is not None, NOTICED_SECONDS, present=True)
        _press(machine, f"source.{moved_sid}.checkNow", "pressing Check now on the source at its new address")
        missing = _wait_until(machine, f"source.{moved_sid}.state", lambda said: bool(said) and TOKEN_MISSING in said,
                              CATALOGUE_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "the-address-changed-by-hand.txt")
        expect(missing is not None and TOKEN_MISSING in missing,
               f"its address changed to {GL_COM} by hand, the source's block says {missing!r}")
        after = _since(scene, edited)
        astray = [r for r in after if r.credential != "none" or r.site == GL_COM or r.port == config.GITLAB_PORTS[GL_COM]]
        expect(not astray, f"after the address was changed by hand, uDeck sent a token or asked {GL_COM}: "
                           f"{_described_gitlab(astray)}")  # fmt: skip
    finally:
        scene.close()


def check_source_token_wrong_provider(machine, check_dir, lab):
    """A GitHub-shaped token pasted for a GitLab project is refused before any request: nothing carries it.

    tools/udeck-private looked up without a token; a `ghp_` token typed into its token step and looked up: the sheet
    says *This looks like a GitHub token, and gitlab.example.test is GitLab: uDeck did not send it.*, and no request
    carries a token.

    **Red for**: a token sent to a host whose provider its prefix proves it is not.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        said, _, _ = _look_up_a_source(scene, f"https://{GL_PRIVATE}", "the private project, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=GL_PRIVATE), f"{GL_PRIVATE} without a token came to {said!r}")
        ui.enter_secret(machine, "sources.add.tokenField", _secret(scene, "github-shaped", "ghp_lab_github_shaped_fixture"),
                        "typing a GitHub-shaped fixture token")
        before = _count(scene)
        ui.press_return(machine, "pressing Return in the token field")
        wanted = WRONG_PROVIDER.format(host=GL_HOST)
        said = _wait_until(machine, "sources.add.result", lambda said: said == wanted, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "a-token-of-the-other-provider.txt")
        expect(said == wanted, f"a GitHub-shaped token for a GitLab project came to {said!r}, not {wanted!r}")
        sent = [r for r in _since(scene, before) if r.credential != "none"]
        expect(not sent, f"the token was sent: {_described_gitlab(sent)}")
    finally:
        scene.close()


def _the_private_repository_added(scene, label, token=PRIVATE_TOKEN, name="github-private", paste=False):
    """someone/private-plugins looked up with `token` and added: its number, its id, and uDeck's requests from the
    lookup on."""
    machine = scene.machine
    _the_catalogue_read(scene, since=0, commit="c1")
    ui.plugins_pane(machine, "opening Settings → Plugins")
    number = scene.github.source_id(PRIVATE)
    sid = _source_id(PRIVATE, number)
    start = _count(scene)
    _the_token_step(scene, f"github.com/{PRIVATE}", GITHUB_TOKEN_PAGE, _secret(scene, name, token), TEAM_NAME, label,
                    paste=paste)
    _add_with_its_token(scene, sid, label)
    _expect_the_token_only_at(_since(scene, start), [f"/api/repos/{PRIVATE}", f"/api/repositories/{number}"], label)
    return number, sid


def _the_private_project_added(scene, label, paste=False):
    """tools/udeck-private looked up with its token — typed, or pasted — and added: its number and its id."""
    machine = scene.machine
    _the_catalogue_read(scene, since=0, commit="c1")
    ui.plugins_pane(machine, "opening Settings → Plugins")
    number = scene.github.project_id(GL_PRIVATE)
    sid = _source_id("tools/udeck-private", number, host=GL_HOST, provider="gitlab")
    start = _count(scene)
    secret = _secret(scene, "gitlab-private", GL_PRIVATE_TOKEN)
    _the_token_step(scene, GL_PRIVATE, GITLAB_TOKEN_PAGE, secret, GL_NAME, label, paste=paste)
    _add_with_its_token(scene, sid, label)
    routes = ["/api/v4/projects/tools%2Fudeck-private", f"/api/v4/projects/{number}", "/api/graphql"]
    _expect_the_token_only_at(_since(scene, start), routes, label)
    return number, sid, secret


def _of_the_private_repository(requests, number):
    """`requests` that ask anything of someone/private-plugins: by its number, by its name, or of the raw host."""
    return [r for r in requests
            if r.raw_path.startswith((f"/api/repositories/{number}", f"/api/repos/{PRIVATE}", f"/raw/{PRIVATE}"))]


def check_source_token_rejected(machine, check_dir, lab):
    """A token the host stops taking: 401 once, said, and nothing more sent for the source — at launch, when Settings
    opens, on the minute's clock or by Install — until a new token is given under Token…, which reads it again.

    someone/private-plugins added with its fixture token; the fake rotates the token, and **Check now** is refused:
    one request, 401, and the source's block says *github.com did not accept the token for …*. uDeck quit, the source's
    state made two days old — due at launch, when Settings opens and on the clock — and launched again: in
    `REFUSED_QUIET_SECONDS`, with Settings → Plugins open, nothing is asked of the source; **Install** on team-clock
    in its block asks nothing either, and says the same. **Token…** with the new token: taken, and the source read
    with it — every request carrying it accepted.

    **Red for**: a refused token sent again by anything but a press, a source read without its token after its token
    was refused, and a new token under Token… that does not end the refusal.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        number, sid = _the_private_repository_added(scene, "the private repository")
        address = f"github.com/{PRIVATE}"
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        scene.github.tell("rotating the private repository's token", tokens={PRIVATE: ROTATED_TOKEN})
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now with the token rotated")
        wanted = TOKEN_REJECTED.format(address=address)
        said = _wait_until(machine, f"source.{sid}.state", lambda said: bool(said) and wanted in said, CATALOGUE_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "a-token-refused.txt")
        expect(said is not None and wanted in said, f"with its token rotated, the source's block says {said!r}")
        refused = _of_the_private_repository(_since(scene, before), number)
        expect([r.credential for r in refused] == ["rejected"],
               f"Check now with the token rotated: uDeck asked {_described_gitlab(refused)} — one refused request, "
               f"and nothing after it, was wanted")  # fmt: skip
        persisted = (_read_json(machine, state_file) or {}).get("lastError")
        expect(_error_kind(persisted) == "unauthorized", f"the refusal is not kept in {state_file}: lastError {persisted!r}")

        # Due by every schedule — and refused: nothing nobody pressed for is sent.
        app.quit_app(machine, "ending uDeck with the source's token refused")
        _age_a_state(machine, state_file, AGED_DAYS, "lastSuccess", "lastAttempt")
        relaunched = _count(scene)
        app.launch(machine)
        ui.plugins_pane(machine, "opening Settings → Plugins with the refused source due")
        machine.sleep(REFUSED_QUIET_SECONDS)
        asked = _of_the_private_repository(_since(scene, relaunched), number)
        expect(not asked, f"{REFUSED_QUIET_SECONDS}s after a launch with the refused source due, Settings → Plugins "
                          f"open, uDeck asked {_described_gitlab(asked)}")  # fmt: skip
        pressed = _count(scene)
        _press(machine, f"source.{sid}.plugin.{TEAM_CLOCK}.install", "pressing Install on team-clock of the refused source")
        problem = _wait_until(machine, f"source.{sid}.plugin.{TEAM_CLOCK}.problem", lambda said: bool(said), NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "install-from-a-refused-source.txt")
        asked = _of_the_private_repository(_since(scene, pressed), number)
        expect(not asked, f"Install from the refused source asked {_described_gitlab(asked)}")
        expect(problem is not None and wanted in problem, f"Install from the refused source says {problem!r}")
        record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(TEAM_CLOCK)
        expect(record is None, f"team-clock was installed from the refused source: {record!r}")

        # A new token under Token…: taken, and the source read with it.
        given = _count(scene)
        _open_token(machine, sid, "on the refused source")
        ui.enter_secret(machine, f"source.{sid}.token.tokenField", _secret(scene, "github-rotated", ROTATED_TOKEN),
                        "typing the new fixture token under Token…")
        ui.press_return(machine, "pressing Return in Token…'s field")
        read = _wait_until(machine, f"source.{sid}.state", lambda said: bool(said) and "did not accept" not in said,
                           CATALOGUE_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "a-new-token-under-token.txt")
        expect(read is not None and "did not accept" not in read, f"after a new token under Token…, the block says {read!r}")
        asked = _of_the_private_repository(_since(scene, given), number)
        expect(asked and all(r.credential == "accepted" for r in asked),
               f"after a new token under Token…, uDeck asked {_described_gitlab(asked)}")
        error = (_read_json(machine, state_file) or {}).get("lastError")
        expect(error is None, f"read with the new token, {state_file} still says lastError {error!r}")
    finally:
        scene.close()


def check_source_token_scope(machine, check_dir, lab):
    """A GitLab token whose only scope is read_repository: GitLab's 403 insufficient_scope, said as the scope it wants.

    tools/udeck-private looked up without a token; a token GitLab knows for it with read_repository alone typed into
    its token step: the fake answers as GitLab does — 403, `insufficient_scope`, naming `api read_api` — and the sheet
    says *The token for … may not read it: gitlab.example.test wants a token with read_api.* No request carrying it
    was taken, and nothing is added.

    **Red for**: a scope refusal said as a bare 403, or as anything that is not the scope GitLab named.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        scene.github.tell("giving the private project a token of too narrow a scope",
                          read_repository_tokens={GL_PRIVATE: NARROW_TOKEN})
        said, _, _ = _look_up_a_source(scene, f"https://{GL_PRIVATE}", "the private project, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=GL_PRIVATE), f"{GL_PRIVATE} without a token came to {said!r}")
        ui.enter_secret(machine, "sources.add.tokenField", _secret(scene, "gitlab-narrow", NARROW_TOKEN),
                        "typing a read_repository-only fixture token")
        before = _count(scene)
        ui.press_return(machine, "pressing Return in the token field")
        wanted = TOKEN_SCOPE.format(address=GL_PRIVATE, host=GL_HOST)
        said = _wait_until(machine, "sources.add.result", lambda said: said == wanted, OPERATION_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "a-token-of-too-narrow-a-scope.txt")
        expect(said == wanted, f"a read_repository-only token came to {said!r}, not {wanted!r}")
        asked = _since(scene, before)
        carried = [r for r in asked if r.credential != "none"]
        expect(carried and all(r.credential == "rejected" and r.status == 403 for r in carried),
               f"the narrow token: uDeck asked {_described_gitlab(asked)}")
        _expect_on_its_port(asked, GL_HOST, "looking up with the narrow token")
        expect(_the_source(machine) is None, f"a token that may not read the project added it: {_the_source(machine)!r}")
    finally:
        scene.close()


def check_source_token_classic_repo(machine, check_dir, lab):
    """A classic GitHub token with the repo scope: added, and the source says once that it can also write.

    someone/private-plugins's token is a classic one (`ghp_`), which the fake answers with `X-OAuth-Scopes: repo` as
    GitHub does; looked up with it and added, the source's block says *This classic token has the repo scope: …*.

    **Red for**: a token that can write kept without a word.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        scene.github.tell("making the private repository's token a classic one", tokens={PRIVATE: CLASSIC_TOKEN})
        _, sid = _the_private_repository_added(scene, "the private repository, with a classic token",
                                               token=CLASSIC_TOKEN, name="github-classic")
        said = _wait_until(machine, f"source.{sid}.notice", lambda said: bool(said) and WRITE_SCOPE in said, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "a-classic-token-kept.txt")
        expect(said is not None and WRITE_SCOPE in said, f"a classic token with the repo scope kept, the block says {said!r}")
    finally:
        scene.close()


def check_source_token_clipboard(machine, check_dir, lab):
    """A token pasted from the clipboard is taken off it once it is kept, and the source says so.

    tools/udeck-private's token put on the pasteboard and pasted with ⌘V into the token step — the pasteboard holding
    it then —, looked up and added: the pasteboard no longer holds it, and the source's block says *The token was
    removed from the clipboard.*

    **Red for**: a kept token left on the pasteboard, where any app can read it.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _, sid, secret = _the_private_project_added(scene, "the private project, its token pasted", paste=True)
        said = _wait_until(machine, f"source.{sid}.notice", lambda said: bool(said) and CLIPBOARD_CLEARED in said,
                           NOTICED_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "a-pasted-token-kept.txt")
        expect(not ui.pasteboard_holds(machine, secret, "reading the pasteboard after Add"),
               "the token was kept, and the pasteboard still holds it")
        expect(said is not None and CLIPBOARD_CLEARED in said, f"a pasted token kept, the block says {said!r}")
    finally:
        scene.close()


def check_source_token_not_across_redirect(machine, check_dir, lab):
    """A source read with a token that says it moved: the token is not taken to the new address.

    someone/private-plugins added with its token; the fake then answers every request of it 301, to the same route
    of another number. **Check now**: one 301, nothing asked at the new address — with the token or without —, and the
    block says *github.com/someone/private-plugins says it has moved. uDeck does not take a token to another address: …*

    GitHub itself answers a moved repository's old name 301 to its number, not a number to another; the fake's 301 on
    the route uDeck uses proves uDeck's refusal of any redirect with a token, which is what S4-19 asks.

    **Red for**: a token followed across a redirect, or a move read as another failure.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        number, sid = _the_private_repository_added(scene, "the private repository")
        scene.github.tell("moving the private repository", moved={PRIVATE: MOVED_TO})
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the moved repository")
        wanted = MOVED.format(address=f"github.com/{PRIVATE}")
        said = _wait_until(machine, f"source.{sid}.state", lambda said: bool(said) and wanted in said, CATALOGUE_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "a-source-that-moved.txt")
        asked = _since(scene, before)
        followed = [r for r in asked if r.raw_path.startswith(f"/api/repositories/{MOVED_TO}")]
        expect(not followed, f"uDeck followed the move: {_described_gitlab(followed)}")
        expect([r.status for r in _of_the_private_repository(asked, number)] == [301],
               f"Check now on the moved repository: uDeck asked {_described_gitlab(asked)}")
        expect(said is not None and wanted in said, f"the moved repository's block says {said!r}, not {wanted!r}")
    finally:
        scene.close()


def check_source_token_kept(machine, check_dir, lab):
    """A token kept: after a relaunch the source is read with it, nothing pasted; it is in the Keychain and nowhere else.

    tools/udeck-private added with its token; uDeck quit and launched again; **Check now** reads it with the token —
    every request carrying it taken. uDeck's Keychain item of tokens is there (asked by its metadata, nothing
    decrypted); the token is in no file under ~/.udeck or uDeck's caches, and in no line uDeck logged.

    **Red for**: a token forgotten by a relaunch, a source read without its token after one, and a token written to a
    file or a log.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        number, sid, secret = _the_private_project_added(scene, "the private project")
        app.quit_app(machine, "ending uDeck with the token kept")
        relaunched = _count(scene)
        app.launch(machine)
        ui.plugins_pane(machine, "opening Settings → Plugins after the relaunch")
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        succeeded = (_read_json(machine, state_file) or {}).get("lastSuccess")
        machine.sleep(1.1)  # the state's times are whole seconds: the next read's is another
        _press(machine, f"source.{sid}.checkNow", "pressing Check now after the relaunch")
        read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") != succeeded,
                              CATALOGUE_SECONDS)  # fmt: skip
        asked = [r for r in _since(scene, relaunched) if r.site == GL_HOST]
        expect(read and asked and all(r.credential == "accepted" for r in asked),
               f"after a relaunch, Check now on the source asked {_described_gitlab(asked)}")
        expect(_the_token_item_is_there(machine, "asking the Keychain for uDeck's item of tokens"),
               "the token was kept, and uDeck's Keychain item of tokens is not there")
        # uDeck's own folder, and where URLSession, AppKit and UserDefaults would keep anything of uDeck's on disk —
        # none of it on this Mac: the guest's.
        places = (f"{UDECK_HOME} ~/Library/HTTPStorages/{app.BUNDLE_ID} ~/Library/Caches/{app.BUNDLE_ID} "
                  f"~/Library/Preferences/{app.BUNDLE_ID}.plist ~/Library/Application\\ Support/{app.BUNDLE_ID}")
        step = "looking for the token under ~/.udeck and uDeck's caches"
        found = machine.ssh.run(f"for p in {places}; do [ -e \"$p\" ] && grep -rlF -f {shlex.quote(secret)} \"$p\"; "
                                f"r=$?; [ $r -gt 1 ] && exit $r; done; exit 0", step, check=False)  # fmt: skip
        if found.returncode > 1:
            raise LabError(step, f"grep exited {found.returncode}: {found.stderr.strip()!r}")
        expect(not found.stdout.strip(), f"the token is in files on disk: {found.stdout.strip()!r}")
        logged = scene.log.read(scene.mark, "reading what uDeck logged")
        expect(GL_PRIVATE_TOKEN not in logged, "uDeck logged the token")
        expect(f"({sid})" in logged or sid in logged, "uDeck's log says nothing of the source: it proves nothing of the token")
    finally:
        scene.close()


def check_source_token_after_the_limit(machine, check_dir, lab):
    """A token kept under Token… after the address's hour ran out: read with it at once, on the token's own hour.

    someone/private-plugins listed without a token, the address's hour used up in the fake: the read at launch is
    refused for the limit, and the source's state keeps the block. **Token…** with its token: the token is kept, and
    the source is read with it straight away — every request carrying it taken, on the token's own hour (the fake
    counts a token's requests apart, as GitHub does), the read ending without an error.

    **Red for**: a token held back by the limit the source's reads without one ran into — nothing sent with it until
    the address's hour ends (run 43521794191, the smoke against the real GitHub).
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        number = scene.github.source_id(PRIVATE)
        sid = _source_id(PRIVATE, number)
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        app.quit_app(machine, "ending uDeck to list the private repository without a token")
        listed = {"version": 1, "sources": [{"id": sid, "provider": "github", "host": "github.com", "path": PRIVATE,
                                             "remoteID": number, "access": "none", "trustedAt": None,
                                             "addedAt": "2026-11-13T00:00:00Z"}]}
        _write_file(machine, SOURCES_FILE, json.dumps(listed, indent=2))
        now = int(machine.ssh.run("/bin/date +%s", "reading the guest's clock").stdout.strip())
        scene.github.tell("using up the address's hour", limit_until=now + 3600)
        app.launch(machine)
        ui.plugins_pane(machine, "opening Settings → Plugins with the address's hour used up")
        limited = _wait_for_disk(machine, lambda: _error_kind((_read_json(machine, state_file) or {}).get("lastError"))
                                 == "rateLimited", CATALOGUE_SECONDS)  # fmt: skip
        expect(limited, f"with the address's hour used up, the read at launch left {_read_json(machine, state_file)!r}")
        machine.sleep(1.1)  # the state's times are whole seconds: the next read's is another

        given = _count(scene)
        _open_token(machine, sid, "on the source held by the address's limit")
        ui.enter_secret(machine, f"source.{sid}.token.tokenField", _secret(scene, "github-private", PRIVATE_TOKEN),
                        "typing the fixture token under Token…")
        ui.press_return(machine, "pressing Return in Token…'s field")
        read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") is not None
                              and (_read_json(machine, state_file) or {}).get("lastError") is None, CATALOGUE_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "a-token-after-the-limit.txt")
        asked = _of_the_private_repository(_since(scene, given), number)
        state = _read_json(machine, state_file) or {}
        expect((_the_source(machine) or {}).get("access") == "token", f"the token was not kept: {_the_source(machine)!r}")
        expect(read, f"a token kept after the address's hour ran out, the source's read left {state!r}; uDeck asked "
                     f"{_described_gitlab(asked)}")  # fmt: skip
        reads = [r for r in asked if "/commits/" in r.raw_path or "/git/trees/" in r.raw_path or "/contents/" in r.raw_path]
        expect(reads and all(r.credential == "accepted" and r.status in (200, 304) for r in asked),
               f"after the token was kept, the source was not read with it: {_described_gitlab(asked)}")
        left = (state.get("rateLimit") or {}).get("remaining")
        expect(isinstance(left, int) and left > LIMIT_WITHOUT_A_TOKEN,
               f"read with the token, the source's state says {left!r} left of the hour — the address's, not the token's")
    finally:
        scene.close()


# --- Sign in (stage 4, R6: S4-23) ------------------------------------------------------------------------------------

# The lab's own applications (config.LAB_SIGN_IN) and a GitLab of one's own's, pasted into its source.
GH_SLUG = config.LAB_SIGN_IN["UDeckGitHubAppSlug"]
GH_INSTALL_PAGE = f"https://github.com/apps/{GH_SLUG}/installations/new"
SELF_HOSTED_APPLICATION = "lab-udeck-self-hosted"
# Where a token from Sign in is renewed, and a device code exchanged, on each site — nowhere else (S4-19).
TOKEN_ENDPOINTS = {"github.com": "/login/oauth/access_token", GL_HOST: "/oauth/token", GL_COM: "/oauth/token"}
SIGN_IN_SECONDS = 60
SIGNED_OUT = "Signed out of {host}: sign in again."
CODE_EXPIRED = "The code expired; start again."
DECLINED = "Sign-in was declined."
APP_NOT_INSTALLED = ("Signed in, but the uDeck app is not installed for someone, so it cannot read private-plugins. "
                     "Install it on someone, choosing private-plugins.")


def _sign_in(scene, prefix, label, window=ui.SETTINGS_WINDOW):
    """**Sign in** under `prefix` (`sources.add` or `source.<sid>`) pressed, and the code uDeck shows read off the
    screen — `<prefix>.signIn.code` — once it shows one: the code, and what **Copy the code and open…** would open."""
    machine = scene.machine
    _press(machine, f"{prefix}.signIn", f"pressing Sign in: {label}", window)
    code = _wait_until(machine, f"{prefix}.signIn.code", lambda said: bool(said) and said.startswith("LAB-"),
                       SIGN_IN_SECONDS, window=window)  # fmt: skip
    expect(code is not None and code.startswith("LAB-"),
           f"Sign in showed no code: {label}; it says "
           f"{ui.reads(machine, f'{prefix}.signIn.state', f'reading what Sign in says: {label}', window)!r}")
    page = ui.reads(machine, f"{prefix}.signIn.copyAndOpen", f"reading where Copy the code and open goes: {label}",
                    window)
    return code, page


def _oauth(scene, sites, label):
    """The fake told how each site's Sign in goes — `sites` whole, as `oauth` in its state."""
    scene.github.tell(f"telling the fake how Sign in goes: {label}", oauth=sites)


def _expect_secrets_only_at_token_endpoints(heard, what, site):
    """Every request that carried a refresh token or a device code — in its form or its address — went to the token
    endpoint of `site`, the one it was signed in at, on that site's own port: never another host's, never the API, the
    raw host or anywhere else (S4-19)."""
    carried = [r for r in heard if r.oauth_secret != "none" or r.query_secret != "none"]
    astray = [r for r in carried if r.site != site or r.raw_path != TOKEN_ENDPOINTS[site] or r.method != "POST"
              or r.query_secret != "none"]
    expect(not astray, f"{what}: a refresh token or a device code went where it may not: {_described_gitlab(astray)}")
    return carried


def _the_access(machine, sid):
    return ((_read_json(machine, SOURCES_FILE) or {}).get("sources") or [{}])[0].get("access") \
        if (_the_source(machine) or {}).get("id") == sid else None


def check_source_sign_in_github(machine, check_dir, lab):
    """Sign in with GitHub on a private repository: the code shown, approved through the fake, the token kept and the
    repository read with it — and read with it again as it is: a GitHub App's token never ends, and is never renewed.

    someone/private-plugins, private, looked up without a token: its token step offers **Sign in with GitHub** before
    the token's field. Pressed, it shows the fake's code, large, and **Copy the code and open
    https://github.com/login/device**; the lab approves the code in the fake's state, after one `slow_down` — the next
    poll five seconds later. The sheet then names the repository *Team plugins*; **Add** keeps the token —
    `sources.json` says `access: signIn` — and the source is read with it. **Check now** reads it again with the same
    token; no refresh token is ever sent (GitHub renews only with the app's client secret, which uDeck does not have,
    so the uDeck Plugins app's tokens do not expire). Every request that carried a device code went to github.com's
    token endpoint on its own port; every one that carried the token, to the repository's own API routes.

    **Red for**: no Sign in where the build has the GitHub App, a code not shown, polls not slowed, a token kept
    before it read the repository, a renewal attempted, and a token sent anywhere but its source's API.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _oauth(scene, {"github.com": {"slow_down": True, "installed": [PRIVATE]}}, "github.com, slowed down once")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.source_id(PRIVATE)
        sid = _source_id(PRIVATE, number)
        start = _count(scene)
        said, _, _ = _look_up_a_source(scene, f"https://github.com/{PRIVATE}", "the private repository, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=f"github.com/{PRIVATE}"),
               f"github.com/{PRIVATE} without a token came to {said!r}")
        code, page = _sign_in(scene, "sources.add", "the private repository")
        expect(page == "https://github.com/login/device", f"Copy the code and open goes to {page!r}")
        _oauth(scene, {"github.com": {"slow_down": True, "installed": [PRIVATE], "decisions": {code: "approved"}}},
               f"approving {code}")
        # What Sign in read is added at once (0.8.7): nothing more is pressed.
        kept = _wait_for_disk(machine, lambda: _the_access(machine, sid) == "signIn", SIGN_IN_SECONDS + CATALOGUE_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "signed-in-added.txt")
        expect(kept, f"signed in, the source was not added with nothing more pressed: {SOURCES_FILE} says "
                     f"{_the_source(machine)!r}, the sheet {ui.reads(machine, 'sources.add.result', 'reading the sheet')!r}")
        shown = _wait_until(machine, f"source.{sid}.name", lambda said: _strip(said) == TEAM_NAME, CATALOGUE_SECONDS)
        expect(_strip(shown) == TEAM_NAME, f"signed in and added, the source's block is named {shown!r}, not {TEAM_NAME!r}")
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") is not None,
                              CATALOGUE_SECONDS)  # fmt: skip
        expect(read, f"signed in, the source was not read: {_read_json(machine, state_file)!r}")
        expect(_the_token_item_is_there(machine, "asking the Keychain for uDeck's item of tokens"),
               "signed in, and uDeck's Keychain item of tokens is not there")
        heard = _since(scene, start)
        polls = [r for r in heard if r.raw_path == TOKEN_ENDPOINTS["github.com"]]
        slowed = [index for index, r in enumerate(polls) if r.oauth_error == "slow_down"]
        # One slow_down, the lab's: the fake says it to any poll before its interval is up, too.
        expect(len(slowed) == 1 and polls[-1].oauth_error == "" and slowed[0] + 1 < len(polls)
               and polls[slowed[0] + 1].at - polls[slowed[0]].at >= 5.5,
               f"the polls did not slow down by five seconds once told: "
               f"{[(round(r.at, 1), r.oauth_error) for r in polls]}")
        routes = [f"/api/repos/{PRIVATE}", f"/api/repositories/{number}"]
        _expect_the_token_only_at(heard, routes, "signing in and adding the private repository")

        # A GitHub App's token from Sign in never ends (the app's tokens do not expire): Check now sends it as it is,
        # and nothing is ever renewed.
        again = _count(scene)
        succeeded = (_read_json(machine, state_file) or {}).get("lastSuccess")
        machine.sleep(1.1)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now with the token Sign in got")
        reread = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") != succeeded,
                                CATALOGUE_SECONDS)  # fmt: skip
        after = _since(scene, again)
        sent = [r for r in after if r.raw_path.startswith(f"/api/repositories/{number}")]
        expect(reread and sent and all(r.credential == "accepted" for r in sent)
               and not [r for r in after if r.oauth_secret != "none"],
               f"Check now with the token Sign in got: read {reread}, {_described_gitlab(after)}")
        whole = _since(scene, start)
        expect(not [r for r in whole if r.oauth_secret == "refresh_token"],
               f"a GitHub token was renewed, which GitHub does only with the app's secret: {_described_gitlab(whole)}")
        _expect_secrets_only_at_token_endpoints(whole, "signing in and reading", "github.com")
        _expect_the_token_only_at(whole, routes, "signing in and reading")
        _keep_the_pane(machine, check_dir, lab, "signed-in-read-again.txt")
    finally:
        scene.close()


def check_source_sign_in_app_not_installed(machine, check_dir, lab):
    """Signed in with GitHub, and the uDeck app not installed where the repository is: the install sentence, and the
    button's page; installed, **Look up again** reads it with the same token — no new code.

    someone/private-plugins looked up without a token, **Sign in with GitHub**, the code approved — and the fake says
    the app is installed nowhere, so the repository answers its token 404, as GitHub does. The step says *Signed in,
    but the uDeck app is not installed for someone, so it cannot read private-plugins. Install it on someone, choosing
    private-plugins.*, and its button opens the lab app's install page. The fake then says it is installed; **Look up
    again** shows *Team plugins*, and no device code was asked for again.

    **Red for**: a 404 after Sign in said as anything else, the install button missing or pointing elsewhere, and a
    second code wanted after the app was installed.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _oauth(scene, {"github.com": {}}, "github.com, its app installed nowhere")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        said, _, _ = _look_up_a_source(scene, f"https://github.com/{PRIVATE}", "the private repository, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=f"github.com/{PRIVATE}"), f"without a token: {said!r}")
        code, _ = _sign_in(scene, "sources.add", "the app installed nowhere")
        _oauth(scene, {"github.com": {"decisions": {code: "approved"}}}, f"approving {code}")
        said = _wait_until(machine, "sources.add.signIn.state", lambda said: said == APP_NOT_INSTALLED, SIGN_IN_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "signed-in-app-not-installed.txt")
        expect(said == APP_NOT_INSTALLED, f"signed in where the app is not installed, the step says {said!r}")
        install = ui.reads(machine, "sources.add.signIn.install", "reading where the install button goes")
        expect(install == GH_INSTALL_PAGE, f"the install button goes to {install!r}, not {GH_INSTALL_PAGE!r}")
        _oauth(scene, {"github.com": {"decisions": {code: "approved"}, "installed": [PRIVATE]}}, "the app installed")
        before = _count(scene)
        _press(machine, "sources.add.signIn.lookUpAgain", "pressing Look up again")
        # What it then reads is added at once (0.8.7), as after any Sign in.
        added = _wait_for_disk(machine, lambda: (_the_source(machine) or {}).get("access") == "signIn",
                               SIGN_IN_SECONDS + CATALOGUE_SECONDS)
        again = _since(scene, before)
        source = _the_source(machine) or {}
        expect(added, f"with the app installed, Look up again added nothing: {SOURCES_FILE} says {source!r}")
        shown = _wait_until(machine, f"source.{source['id']}.name", lambda said: _strip(said) == TEAM_NAME, CATALOGUE_SECONDS)
        expect(_strip(shown) == TEAM_NAME, f"with the app installed, Look up again added a source named {shown!r}")
        expect(not [r for r in again if r.raw_path == "/login/device/code"], "Look up again asked for another code")
    finally:
        scene.close()


def check_source_sign_in_gitlab_com(machine, check_dir, lab):
    """Sign in with GitLab under **Token…** of a gitlab.com source: the device grant with read_api, the token kept,
    the project read with it in Authorization: Bearer — and renewed before it ends.

    someone/gl-plugins on gitlab.com added without a token; **Token…** offers **Sign in with GitLab** before the
    token's field; pressed, the code shows, and **Copy the code and open** carries gitlab.com's page with the code in
    it. Approved, `sources.json` says `access: signIn` and the project is read with the token, every request carrying
    it taken. The fake's tokens last 75 s: a minute later **Check now** renews it at `/oauth/token` on gitlab.com's
    port first, then reads with the new one. No refresh token or device code went anywhere else.

    **Red for**: no Sign in for gitlab.com where the build has its application, a device code asked without read_api,
    a token not kept, and a refresh token sent anywhere but gitlab.com's token endpoint.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _oauth(scene, {GL_COM: {"token_expires_in": 75}}, "gitlab.com, its tokens lasting 75 s")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_a_gitlab(scene, GL_ON_COM, GL_ON_COM_NAME, "adding someone/gl-plugins on gitlab.com",
                               plugin=GL_COM_PLUGIN)
        start = _count(scene)
        _open_token(machine, sid, "to sign in with GitLab")
        code, page = _sign_in(scene, f"source.{sid}", "gitlab.com")
        expect(page == f"https://{GL_COM}/oauth/device?user_code={code}", f"Copy the code and open goes to {page!r}")
        _oauth(scene, {GL_COM: {"token_expires_in": 75, "decisions": {code: "approved"}}}, f"approving {code}")
        kept = _wait_for_disk(machine, lambda: _the_access(machine, sid) == "signIn", SIGN_IN_SECONDS)
        expect(kept, f"signed in, {SOURCES_FILE} says {_the_source(machine)!r}")
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        machine.sleep(20)
        renewing = _count(scene)
        succeeded = (_read_json(machine, state_file) or {}).get("lastSuccess")
        machine.sleep(1.1)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now once the token is due a renewal")
        read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") != succeeded,
                              CATALOGUE_SECONDS)  # fmt: skip
        renewed = _since(scene, renewing)
        refreshes = [r for r in renewed if r.oauth_secret == "refresh_token"]
        expect(read and len(refreshes) == 1 and refreshes[0].status == 200,
               f"Check now on a token due a renewal: {[(r.raw_path, r.status, r.oauth_error) for r in renewed]}")
        whole = _since(scene, start)
        devices = [r for r in whole if r.raw_path == "/oauth/authorize_device"]
        expect(devices and all(r.site == GL_COM and r.status == 200 for r in devices),
               f"the device code was not asked of gitlab.com with read_api: {_described_gitlab(devices)}")
        reads = [r for r in whole if r.site == GL_COM and r.raw_path.startswith("/api/")]
        expect(reads and all(r.credential == "accepted" for r in reads),
               f"signed in, gitlab.com was read without the token or refused it: {_described_gitlab(reads)}")
        _expect_secrets_only_at_token_endpoints(whole, "signing in at gitlab.com and renewing", GL_COM)
        _keep_the_pane(machine, check_dir, lab, "signed-in-gitlab-com.txt")
    finally:
        scene.close()


def check_source_sign_in_self_hosted(machine, check_dir, lab):
    """A GitLab of one's own: no Sign in until its application id is pasted — then Sign in with GitLab, and the id kept.

    tools/udeck-private on gitlab.example.test, private, looked up without a token: its token step has the field
    *Application ID on gitlab.example.test* and no **Sign in** at all — the build has no application there. The lab's
    id pasted, **Sign in with GitLab** appears; pressed and approved, the sheet names the project, **Add** keeps the
    token — `access: signIn`, `signInClientID` the id pasted — and the project is read with it.

    **Red for**: a Sign in button without an application to sign in as, none once the id is there, and the id not
    kept with the source.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _oauth(scene, {GL_HOST: {"client_id": SELF_HOSTED_APPLICATION, "token_expires_in": 75}},
               "the self-hosted GitLab's application, its tokens lasting 75 s")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_PRIVATE)
        sid = _source_id("tools/udeck-private", number, host=GL_HOST, provider="gitlab")
        said, _, _ = _look_up_a_source(scene, f"https://{GL_PRIVATE}", "the private project, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=GL_PRIVATE), f"without a token: {said!r}")
        _wait_until(machine, "sources.add.signIn.application", lambda said: said is not None, NOTICED_SECONDS, present=True)
        dump = _read_the_screen(machine, "looking for Sign in before an application id is pasted")
        expect(ui.element(dump, "sources.add.signIn.application") is not None,
               "the token step of a GitLab of one's own has no field for its application id")
        expect(ui.element(dump, "sources.add.signIn") is None,
               "Sign in is offered on a GitLab of one's own with no application to sign in as")
        ui.click(machine, "sources.add.signIn.application", "putting the cursor in the application id's field")
        ui.type_text(machine, SELF_HOSTED_APPLICATION, "typing the self-hosted GitLab's application id")
        _wait_until(machine, "sources.add.signIn", lambda said: said is not None, NOTICED_SECONDS, present=True)
        code, page = _sign_in(scene, "sources.add", "the self-hosted GitLab")
        expect(page == f"https://{GL_HOST}/oauth/device?user_code={code}", f"Copy the code and open goes to {page!r}")
        _oauth(scene, {GL_HOST: {"client_id": SELF_HOSTED_APPLICATION, "token_expires_in": 75,
                                 "decisions": {code: "approved"}}}, f"approving {code}")
        # What Sign in read is added at once (0.8.7): nothing more is pressed.
        kept = _wait_for_disk(machine, lambda: _the_access(machine, sid) == "signIn", SIGN_IN_SECONDS + CATALOGUE_SECONDS)
        source = _the_source(machine) or {}
        expect(kept and source.get("signInClientID") == SELF_HOSTED_APPLICATION,
               f"signed in, with nothing more pressed, {SOURCES_FILE} says {source!r}")
        shown = _wait_until(machine, f"source.{sid}.name", lambda said: _strip(said) == GL_NAME, CATALOGUE_SECONDS)
        expect(_strip(shown) == GL_NAME, f"signed in and added, the source's block is named {shown!r}, not {GL_NAME!r}")
        state_file = f"{UDECK_HOME}/catalogue/{sid}/state.json"
        read = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") is not None,
                              CATALOGUE_SECONDS)  # fmt: skip
        expect(read, f"signed in, the private project was not read: {_read_json(machine, state_file)!r}")
        machine.sleep(20)
        renewing = _count(scene)
        succeeded = (_read_json(machine, state_file) or {}).get("lastSuccess")
        machine.sleep(1.1)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now once the token is due a renewal")
        reread = _wait_for_disk(machine, lambda: (_read_json(machine, state_file) or {}).get("lastSuccess") != succeeded,
                                CATALOGUE_SECONDS)  # fmt: skip
        renewed = _since(scene, renewing)
        refreshes = [r for r in renewed if r.oauth_secret == "refresh_token"]
        reads = [r for r in renewed if r.site == GL_HOST and r.raw_path.startswith(("/api/v4/", "/api/graphql"))]
        expect(reread and len(refreshes) == 1 and refreshes[0].status == 200 and reads
               and all(r.credential == "accepted" for r in reads) and refreshes[0].at <= reads[0].at,
               f"Check now on a token due a renewal: {[(r.raw_path, r.status, r.credential) for r in renewed]}")
        whole = _since(scene, 0)
        _expect_secrets_only_at_token_endpoints(whole, "signing in at a GitLab of one's own and renewing", GL_HOST)
        _keep_the_pane(machine, check_dir, lab, "signed-in-self-hosted.txt")
    finally:
        scene.close()


def check_source_sign_in_hidden(machine, check_dir, lab):
    """A build without the applications' ids offers no Sign in at all — not a disabled button: neither in the token
    step of a private GitHub repository nor under **Token…** of a gitlab.com source.

    The lab build installed, its Info.plist stripped of `UDeckGitHubAppClientID`, `UDeckGitHubAppSlug` and
    `UDeckGitLabComClientID` and the bundle signed again, ad hoc, as make-app.sh signs it. someone/private-plugins
    looked up without a token: its token step has the token's field and no `sources.add.signIn`, and its
    collaborator's line does not mention Sign in. someone/gl-plugins on gitlab.com added; **Token…** has the
    token's field and no `source.<sid>.signIn`.

    **Red for**: a Sign in button where there is no application to sign in as.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        bundle = f"{app.GUEST_APPLICATIONS}/{app.APP}"
        plist = f"{bundle}/Contents/Info.plist"
        step = "taking the Sign in applications out of the installed build"
        for key in config.LAB_SIGN_IN:
            machine.ssh.run(f"/usr/libexec/PlistBuddy -c {shlex.quote(f'Delete :{key}')} {shlex.quote(plist)}", step)
        machine.ssh.run(f"codesign --force --sign - --preserve-metadata=entitlements,requirements,flags,runtime "
                        f"{shlex.quote(bundle)}", "signing the build again, ad hoc")  # fmt: skip
        left = machine.ssh.run(f"/usr/libexec/PlistBuddy -c Print {shlex.quote(plist)}", step).stdout
        if any(key in left for key in config.LAB_SIGN_IN):
            raise LabError(step, "the build still names a Sign in application")
        app.launch(machine)
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        said, _, _ = _look_up_a_source(scene, f"https://github.com/{PRIVATE}", "the private repository, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=f"github.com/{PRIVATE}"), f"without a token: {said!r}")
        _wait_until(machine, "sources.add.tokenField", lambda said: said is not None, NOTICED_SECONDS, present=True)
        dump = _read_the_screen(machine, "looking for Sign in in the token step of a build without applications")
        expect(ui.element(dump, "sources.add.tokenField") is not None, "the token step has no token field")
        expect(ui.element(dump, "sources.add.signIn") is None, "a build without the GitHub App offers Sign in with GitHub")
        help_ = ui.says(ui.element(dump, "sources.add.tokenHelp")) or ""
        expect("Sign in" not in help_, f"the token step's help mentions Sign in: {help_!r}")
        _close_the_source_sheet(scene, "after the private repository")
        sid, _ = _add_a_gitlab(scene, GL_ON_COM, GL_ON_COM_NAME, "adding someone/gl-plugins on gitlab.com",
                               plugin=GL_COM_PLUGIN)
        _open_token(machine, sid, "to look for Sign in with GitLab")
        dump = _read_the_screen(machine, "looking for Sign in under Token… of a build without applications")
        _keep_the_pane(machine, check_dir, lab, "sign-in-hidden.txt")
        expect(ui.element(dump, f"source.{sid}.token.tokenField") is not None, "Token… has no token field")
        expect(ui.element(dump, f"source.{sid}.signIn") is None,
               "a build without the gitlab.com application offers Sign in with GitLab")
    finally:
        scene.close()


def check_source_sign_in_refused(machine, check_dir, lab):
    """Sign in that comes to nothing: declined, expired, and a token endpoint that redirects — each said in its own
    words, nothing kept, and no secret replayed.

    someone/private-plugins' token step, three times. (1) The lab denies the code: *Sign-in was declined.* (2) The
    fake's codes expire in 4 s: *The code expired; start again.* (3) The fake answers the token endpoint with a 307 to
    `/elsewhere`: the step says the host answered with a redirect, which uDeck does not follow, quoting nothing of the
    answer — and nothing asks `/elsewhere`. After all three, no source is added and uDeck's Keychain item of tokens is
    not there.

    **Red for**: a decline or an expiry said as anything else, a redirect followed with a secret, an answer's body
    quoted, and anything kept from a sign-in that got no token.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", tokens=True)
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        _oauth(scene, {"github.com": {}}, "github.com, every code pending")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        start = _count(scene)
        said, _, _ = _look_up_a_source(scene, f"https://github.com/{PRIVATE}", "the private repository, without a token")
        expect(said == NOT_FOUND_OR_PRIVATE.format(address=f"github.com/{PRIVATE}"), f"without a token: {said!r}")
        code, _ = _sign_in(scene, "sources.add", "to be declined")
        _oauth(scene, {"github.com": {"decisions": {code: "denied"}}}, f"denying {code}")
        said = _wait_until(machine, "sources.add.signIn.state", lambda said: said == DECLINED, SIGN_IN_SECONDS)
        expect(said == DECLINED, f"a declined sign-in says {said!r}")
        _oauth(scene, {"github.com": {"code_expires_in": 4}}, "github.com, its codes expiring in 4 s")
        _sign_in(scene, "sources.add", "to expire")
        said = _wait_until(machine, "sources.add.signIn.state", lambda said: said == CODE_EXPIRED, SIGN_IN_SECONDS)
        expect(said == CODE_EXPIRED, f"an expired code says {said!r}")
        _oauth(scene, {"github.com": {"redirect": True}}, "github.com's token endpoint redirecting")
        _sign_in(scene, "sources.add", "to be redirected")
        said = _wait_until(machine, "sources.add.signIn.state", lambda said: bool(said) and "redirect" in said,
                           SIGN_IN_SECONDS)  # fmt: skip
        _keep_the_pane(machine, check_dir, lab, "sign-in-refused.txt")
        expect(said == "github.com answered the sign-in with a redirect (HTTP 307); uDeck never follows one with a secret.",
               f"a redirected sign-in says {said!r}")
        heard = _since(scene, start)
        expect(not [r for r in heard if r.raw_path == "/elsewhere"], "the redirect was followed")
        _expect_secrets_only_at_token_endpoints(heard, "three sign-ins that came to nothing", "github.com")
        expect(_the_source(machine) is None, f"a sign-in that got no token added {_the_source(machine)!r}")
        expect(not _the_token_item_is_there(machine, "asking the Keychain for uDeck's item of tokens"),
               "a sign-in that got no token left uDeck's Keychain item of tokens")
    finally:
        scene.close()


def check_source_gitlab_empty(machine, check_dir, lab):
    """A GitLab project with a passport and no plugins/ — the shape of a project made from the template: it offers no plugins yet, and each read lists its root alone, never path=plugins.

    tools/empty looked up and added: its block says *The repository offers no
    plugins yet.* The read after **Add** made one tree request, the root's,
    without `path=plugins` — GitLab answers that path `404 invalid revision or
    path Not Found` — and **Check now** asks no `path=plugins` either.

    **Red for**: a root without plugins/ asked about plugins/ anyway, an empty
    catalogue said as a failure, and a passport-only project refused.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        number = scene.github.project_id(GL_EMPTY)
        sid, added = _add_a_gitlab(scene, GL_EMPTY, GL_EMPTY_NAME, "adding tools/empty", link=f"https://{GL_EMPTY}",
                                   plugin=None)
        empty = _wait_until(machine, f"source.{sid}.empty", lambda said: said == EMPTY, CATALOGUE_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "an-empty-gitlab-project.txt", showing=f"source.{sid}.empty")
        expect(empty == EMPTY, f"tools/empty's block says {empty!r}, not {EMPTY!r}")
        trees = [r for r in added if r.raw_path == f"/api/v4/projects/{number}/repository/tree"]
        expect(len(trees) == 1 and "path=" not in trees[0].query,
               f"the read after Add asked {_described_gitlab(trees)} of the listing: the root once, and no path=plugins")
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the empty project")
        read = _wait_for_disk(machine, lambda: any(r.raw_path.endswith("/repository/branches/main") for r in _since(scene, before)),
                              OPERATION_SECONDS)  # fmt: skip
        machine.sleep(config.SETTLE_SECONDS)
        heard = _since(scene, before)
        expect(read, f"Check now on tools/empty asked {_described_gitlab(heard)}, and not its head")
        trees = [r for r in heard if r.raw_path == f"/api/v4/projects/{number}/repository/tree"]
        expect(len(trees) <= 1 and not [r for r in trees if "path=" in r.query],
               f"Check now asked {_described_gitlab(trees)} of the listing")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_gitlab_com_limit(machine, check_dir, lab):
    """gitlab.com's hour used up while its minute still has hundreds: the source says item 9 with gitlab.com's hint, nothing more goes to gitlab.com, and the official catalogue reads on.

    someone/gl-plugins on gitlab.com looked up and added: its `state.json`
    keeps both of gitlab.com's limiters, each by its name. The fake is told the
    hour is used up by something else on the connection; **Check now** on the
    block gets gitlab.com's `429`, naming the hour, and the block says
    *"gitlab.com asked uDeck to wait: its limit of requests from this network,
    or for this token, is used up. … Without a token gitlab.com allows only a
    few requests an hour from one network; a token raises the limit."* — the
    hour's remaining 0 and the minute's in the hundreds in `state.json`. Then
    **Check now** again and **Install** of gl-com, and twenty seconds more:
    nothing reaches gitlab.com's port. **Check now** of the official catalogue
    reads it, and it says no trouble.

    **Red for**: one limiter's hundreds hiding the other's nothing, a limit
    said as GitHub's, a GitLab asked again before its reset, and a GitLab's
    block stopping GitHub.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        sid, _ = _add_a_gitlab(scene, GL_ON_COM, GL_ON_COM_NAME, "adding someone/gl-plugins on gitlab.com",
                               link=f"https://{GL_ON_COM}", plugin=GL_COM_PLUGIN)
        state = _read_json(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json") or {}
        limiters = (state.get("rateLimit") or {}).get("limiters") or {}
        expect(sorted(limiters) == sorted([GL_MINUTE, GL_HOUR]),
               f"the source's state keeps {sorted(limiters)} of gitlab.com's limiters, not both: {state.get('rateLimit')!r}")

        scene.github.tell("using up gitlab.com's hour", gitlab={GL_COM: {"spent": 60}})
        before = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now on the gitlab.com source")
        said = _wait_until(machine, f"source.{sid}.state", lambda said: (said or "").startswith(GITLAB_LIMITED.format(host=GL_COM)),
                           OPERATION_SECONDS)  # fmt: skip
        limited = _since(scene, before)
        _keep_the_pane(machine, check_dir, lab, "gitlab-com-limited.txt")
        expect(said is not None and said.startswith(GITLAB_LIMITED.format(host=GL_COM)) and said.endswith(GITLAB_COM_HINT),
               f"with gitlab.com's hour used up the source says {said!r}; uDeck asked {_described_gitlab(limited)}")
        expect([r.status for r in limited if r.site == GL_COM] == [429],
               f"Check now asked gitlab.com {_described_gitlab(limited)}: one request, and its 429")
        rate = (_read_json(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json") or {}).get("rateLimit") or {}
        hour, minute = (rate.get("limiters") or {}).get(GL_HOUR) or {}, (rate.get("limiters") or {}).get(GL_MINUTE) or {}
        expect(hour.get("remaining") == 0 and (minute.get("remaining") or 0) >= 400 and rate.get("blockedUntil"),
               f"after the 429 the source's limit is {rate!r}: the hour's 0 kept apart from the minute's hundreds, and blocked")

        after = _count(scene)
        _press(machine, f"source.{sid}.checkNow", "pressing Check now again while gitlab.com is blocked")
        _press(machine, f"source.{sid}.plugin.{GL_COM_PLUGIN}.install", "installing gl-com while gitlab.com is blocked")
        problem = _wait_until(machine, f"source.{sid}.plugin.{GL_COM_PLUGIN}.problem", lambda said: bool(said), OPERATION_SECONDS)
        machine.sleep(LEFT_ALONE_SECONDS)
        asked = [r for r in _since(scene, after) if r.site == GL_COM or r.port == config.GITLAB_PORTS[GL_COM]]
        expect(not asked, f"with gitlab.com blocked until its hour resets, uDeck asked it {_described_gitlab(asked)}")
        expect(problem is not None and problem.startswith(GITLAB_LIMITED.format(host=GL_COM)),
               f"Install of gl-com while gitlab.com is blocked says {problem!r}")

        before = _count(scene)
        _press(machine, "catalogue.checkNow", "pressing Check now on the official catalogue")
        main = f"/api/repos/{config.PLUGINS_REPOSITORY}/commits/main"
        read = _wait_for_disk(machine, lambda: any(r.path == main for r in _since(scene, before)), OPERATION_SECONDS)
        expect(read, f"with gitlab.com blocked, Check now of the official catalogue asked {described(_since(scene, before))}")
        trouble = _wait_until(machine, "catalogue.trouble", lambda said: said is None, NOTICED_SECONDS)
        expect(trouble is None, f"with gitlab.com blocked, the official catalogue says {trouble!r}")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_source_gitlab_not_gitlab(machine, check_dir, lab):
    """A host the map sends to something that is no GitLab — a web server's plain 404: Look up says item 13, after one request, and offers no Add.

    The fake answers gitlab.example.test's port as a web server with no GitLab
    behind it would: `404 page not found`, plain text, to everything. **Look
    up** of `https://gitlab.example.test/tools/udeck-plugins` asks
    `/api/v4/projects/tools%2Fudeck-plugins` once and says
    *"gitlab.example.test did not answer as GitLab. uDeck reads sources on
    github.com and on GitLab — gitlab.com or your own."*

    **Red for**: a host that is no GitLab said to have no such project, asked
    again, or offered for **Add**.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", gitlab={GL_HOST: {"plain": True}})
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        said, heard, dump = _look_up_a_source(scene, GL_PROJECT_PAGE, "a host that is no GitLab")
        words = NOT_GITLAB.format(host=GL_HOST)
        expect(said == words, f"Look up of {GL_PROJECT_PAGE} says {said!r}, not {words!r}")
        expect(ui.element(dump, "sources.add.confirm") is None, "Look up of a host that is no GitLab offers Add")
        expect([(r.raw_path, r.status, r.port) for r in heard]
               == [("/api/v4/projects/tools%2Fudeck-plugins", 404, config.GITLAB_PORTS[GL_HOST])],
               f"Look up asked {_described_gitlab(heard)}: the project by its path once, on its port")
        _expect_no_credential(scene)
    finally:
        scene.close()


def check_link_offers_gitlab_source(machine, check_dir, lab):
    """**Install from a link…** of a GitLab project's page: item 16's sentence before any request, and **Add as a source…**, which opens Add a source… filled in with the project's page — and once it is added, the same link is refused with no request.

    `https://gitlab.example.test/group/sub/team/-/tree/main` pasted into
    **Install from a link…** says *"gitlab.example.test is not GitHub. A GitLab
    project can be added as a source of its own."*, asking nothing; **Add as a
    source…** opens **Add a source…** with `https://gitlab.example.test/group/sub/team`
    in its field, adds nothing, and **Look up** there finds the project. Added,
    the same link says *"Installing from a branch or a merge request of a source
    is not possible yet; …"*, asking nothing.

    **Red for**: a GitLab link refused with nothing to do about it, asked of
    anybody, added before **Add** is pressed, or — into a project added —
    offered as one to add.
    """
    scene = _prepare(machine, check_dir, lab, main="c1")
    try:
        _the_catalogue_read(scene, since=0, commit="c1")
        ui.plugins_pane(machine, "opening Settings → Plugins")
        heard, dump = _look_up(scene, GL_TEAM_LINK, "a GitLab project's link", came_to="link.refused")
        said = ui.says(ui.element(dump, "link.refused"))
        words = NOT_GITHUB.format(host=GL_HOST)
        expect(said == words, f"{GL_TEAM_LINK} is refused with {said!r}, not {words!r}")
        expect(not heard, f"a GitLab link on Install from a link… asked {_described_gitlab(heard)}")
        _press(machine, "link.addAsASource", "pressing Add as a source…")
        page = f"https://{GL_TEAM}"
        filled = _wait_until(machine, "sources.add.field", lambda said: said == page, NOTICED_SECONDS)
        _keep_the_pane(machine, check_dir, lab, "add-a-gitlab-project-as-a-source.txt")
        expect(filled == page, f"Add as a source… opened the sheet with {filled!r}, not {page!r}")
        expect(not _exists(machine, SOURCES_FILE), "Add as a source… added the source before Add was pressed")
        before = _count(scene)
        _press(machine, "sources.add.lookUp", "pressing Look up on the address filled in")
        found = _wait_until(machine, "sources.add.result", lambda said: _strip(said) == GL_TEAM_NAME, OPERATION_SECONDS)
        expect(_strip(found) == GL_TEAM_NAME, f"Look up of {page} shows {found!r}; uDeck asked "
                                              f"{_described_gitlab(_since(scene, before))}")  # fmt: skip
        _add_a_gitlab(scene, GL_TEAM, GL_TEAM_NAME, "adding it from the link", plugin=GL_TEAM_PLUGIN, looked_up=True)
        _close_the_link_sheet(scene, "before the link into the project added")
        heard, dump = _look_up(scene, GL_TEAM_LINK, "a branch of a GitLab source added", came_to="link.refused")
        said = ui.says(ui.element(dump, "link.refused"))
        expect(said == BRANCH_NOT_YET, f"a link into a GitLab source added is refused with {said!r}, not {BRANCH_NOT_YET!r}")
        expect(ui.element(dump, "link.addAsASource") is None, "a link into a GitLab source added offers Add as a source…")
        expect(not heard, f"a link into a GitLab source added asked {_described_gitlab(heard)}")
        _expect_no_credential(scene)
    finally:
        scene.close()


# --- The GitLab checks' helpers --------------------------------------------------------------


def _add_a_gitlab(scene, key, name, label, plugin=GL_HELLO, looked_up=False, link=None):
    """The GitLab project `key` (`host/path`) looked up at `link` — unless it was — and added: its id, and uDeck's
    requests from **Add** on, once its block is named from its passport and, with `plugin`, that row offers Install."""
    machine = scene.machine
    host, _, path = key.partition("/")
    if not looked_up:
        said, _, _ = _look_up_a_source(scene, link or f"https://{key}", label)
        expect(said == name, f"Look up of {link or key} shows {said!r}, not {name!r}")
    sid = _source_id(path, scene.github.project_id(key), host=host, provider="gitlab")
    before = _count(scene)
    _press(machine, "sources.add.confirm", f"pressing Add: {label}")
    shown = _wait_until(machine, f"source.{sid}.name", lambda said: _strip(said) == name, CATALOGUE_SECONDS)
    if plugin:
        row = _wait_until(machine, f"source.{sid}.plugin.{plugin}.install", lambda said: said is not None, CATALOGUE_SECONDS,
                          present=True)  # fmt: skip
        expect(row is not None, f"the source's block lists no {plugin} to install; uDeck asked {_described_gitlab(_since(scene, before))}")
    added = _since(scene, before)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-source-{re.sub(r'[^a-z0-9]+', '-', label.lower())}.txt")
    expect(_strip(shown) == name, f"the source's block is named {shown!r}, not {name!r}; uDeck asked {_described_gitlab(added)}")
    return sid, added


def _of_the_project(request, number):
    """Whether a GitLab request is of project `number`, by its number."""
    return request.raw_path == f"/api/v4/projects/{number}" or request.raw_path.startswith(f"/api/v4/projects/{number}/")


def _expect_on_its_port(heard, host, what):
    """Every one of `heard` that is GitLab's API is `host`'s, on `host`'s own port — and nothing else is: a GitLab's
    requests go to its own origin, and a GitLab is asked nothing of GitHub's."""
    port = config.GITLAB_PORTS[host]
    astray = [r for r in heard if (r.path.startswith("/api/v4/") or r.site) and (r.port != port or r.site != host)]
    expect(not astray, f"{what}: uDeck asked {_described_gitlab(astray)} somewhere else than {host} on port {port}")
    others = [r for r in heard if not r.site]
    expect(not others, f"{what}: uDeck also asked {_described_gitlab(others)}, which is no part of {host}")


def _page(request):
    """The page a GitLab listing was asked for."""
    for part in request.query.split("&"):
        name, _, value = part.partition("=")
        if name == "page" and value.isdigit():
            return int(value)
    return 1


def _described_gitlab(requests):
    """Requests as a report says them, the path as it was sent and the port it came in on."""
    return "; ".join(f"{r.method} {r.raw_path or r.path}{'?' + r.query if r.query else ''} → {r.status} on {r.port}"
                     for r in requests) or "none"


# --- The sources' helpers ------------------------------------------------------------------


def _the_pane_from_its_top(machine, label, language=None):
    """Settings → Plugins chosen afresh, from another section, so that its scroll starts at the top: scrolled down to a
    source's block, the official catalogue's switch sat under the window's title bar, where a click at it landed on the
    title (run 39102938550, plugins.source-official-off). `language` is uDeck's when it is not English."""
    _press(machine, "section.general", f"choosing General: {label}", language.settings_window if language else ui.SETTINGS_WINDOW)
    ui.plugins_pane(machine, f"choosing Plugins again: {label}", language=language)


def _strip(text):
    """`text` without the isolate a passport's name is shown inside (`SourceName`)."""
    for mark in ISOLATES:
        text = (text or "").replace(mark, "")
    return text


def _source_id(path, remote_id, host="github.com", provider="github"):
    """A source's id as uDeck derives it (`SourceID.derive`): the host and the path's last segment, then 8 hexadecimal
    digits of SHA-256 over provider, host and number."""
    slug = ""
    for character in f"{host}-{path.split('/')[-1]}".lower():
        kept = character if character in "abcdefghijklmnopqrstuvwxyz0123456789.-" else "-"
        if kept == "-" and slug.endswith("-"):
            continue
        slug += kept
    slug = slug.lstrip("-.")[:40].rstrip("-") or "source"
    identity = "\n".join((provider, host.lower(), str(remote_id)))
    return f"{slug}-{hashlib.sha256(identity.encode()).hexdigest()[:8]}"


def _the_source(machine):
    """The one source `sources.json` lists, or None."""
    listed = (_read_json(machine, SOURCES_FILE) or {}).get("sources") or []
    return listed[0] if len(listed) == 1 else None


def _open_the_source_sheet(scene, label, window=ui.SETTINGS_WINDOW):
    machine = scene.machine
    if ui.element(_read_the_screen(machine, f"looking for the source sheet: {label}", window), "sources.add.field") is None:
        _press(machine, "sources.add", f"pressing Add a source…: {label}", window)
    try:
        ui.wait_for(machine, "sources.add.field", f"waiting for the source field: {label}", window)
    except NotThere as error:
        raise CheckFailed(f"Add a source… offers no field to paste an address into: {error.reason}") from None


def _close_the_source_sheet(scene, label, window=ui.SETTINGS_WINDOW):
    _press(scene.machine, "sources.add.close", f"closing the source sheet: {label}", window)
    scene.machine.sleep(config.SETTLE_SECONDS)


def _look_up_a_source(scene, address, label, results=("sources.add.result",), window=ui.SETTINGS_WINDOW):
    """`address` typed into **Add a source…** and looked up: what the sheet says it came to, isolates taken out, uDeck's
    requests from the press on, and the walk. `results` are the identifiers that say it, the first found read: a name
    shown as the address beside it reads alike, and may come back under the address's identifier (`_row_of`)."""
    machine = scene.machine
    _open_the_source_sheet(scene, label, window)
    ui.click(machine, "sources.add.field", f"putting the cursor in the source field: {label}", window)
    ui.type_text(machine, address, f"typing {address}: {label}")
    typed = _wait_until(machine, "sources.add.field", lambda said: said == address, config.UI_CHANGE_SECONDS, window=window)
    if typed != address:
        raise LabError(f"typing the address: {label}", f"the field reads {typed!r} after {address!r} was typed into it")
    before = _count(scene)
    _press(machine, "sources.add.lookUp", f"pressing Look up: {label}", window)
    deadline = machine.clock() + OPERATION_SECONDS
    while True:
        dump = _read_the_screen(machine, f"reading what the address came to: {label}", window)
        if any(ui.element(dump, one) is not None for one in results) or machine.clock() >= deadline:
            break
        machine.sleep(1)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-source-sheet-{re.sub(r'[^a-z0-9]+', '-', label.lower())}.txt",
                   window=window)
    result = next((ui.element(dump, one) for one in results if ui.element(dump, one) is not None), None)
    if result is None:
        raise CheckFailed(f"{address} came to nothing within {OPERATION_SECONDS}s; uDeck asked {described(_since(scene, before))}")
    return _strip(ui.says(result)), _since(scene, before), dump


def _add_the_team(scene, label, head="t1", looked_up=False, since=None, window=ui.SETTINGS_WINDOW):
    """someone/team-plugins looked up — unless it was — and added: its id, and uDeck's requests from **Add** on, once its
    block is named from its passport and its rows are read."""
    machine = scene.machine
    if not looked_up:
        said, _, _ = _look_up_a_source(scene, TEAM_ADDRESS, label, window=window)
        expect(said == TEAM_NAME, f"Look up of {TEAM_ADDRESS} shows {said!r}, not {TEAM_NAME!r}")
    sid = _source_id(TEAM, scene.github.source_id(TEAM))
    before = _count(scene)
    _press(machine, "sources.add.confirm", f"pressing Add: {label}", window)
    name = _wait_until(machine, f"source.{sid}.name", lambda said: _strip(said) == TEAM_NAME, CATALOGUE_SECONDS, window=window)
    # The row's button, which is its own: its mark reads alike with every other Unverified and may be handed over as
    # another's (`_row_of`).
    row = _wait_until(machine, f"source.{sid}.plugin.{TEAM_CLOCK}.install", lambda said: said is not None,
                      CATALOGUE_SECONDS, window=window, present=True)
    added = _since(scene, before)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-source-{re.sub(r'[^a-z0-9]+', '-', label.lower())}.txt",
                   window=window)
    expect(_strip(name) == TEAM_NAME, f"the source's block is named {name!r}, not {TEAM_NAME!r}; uDeck asked {described(added)}")
    expect(row is not None, f"the source's block lists no team-clock to install; uDeck asked {described(added)}")
    head_commit = scene.github.source_commit(TEAM, head)
    state = _read_json(machine, f"{UDECK_HOME}/catalogue/{sid}/state.json") or {}
    expect(state.get("head") == head_commit, f"the source's catalogue is at {state.get('head')}, not {head}'s {head_commit}")
    return sid, added


def _install_from_the_source(scene, sid, plugin, label, window=ui.SETTINGS_WINDOW):
    """**Install** on `plugin`'s row in the source's block: the record it left, and uDeck's requests from the click on."""
    before = _count(scene)
    record = _operate(scene, f"source.{sid}.plugin.{plugin}.install", f"installing {plugin}: {label}",
                      lambda r: r is not None, plugin, window)
    asked = _since(scene, before)
    if record is None:
        problem = ui.reads(scene.machine, f"source.{sid}.plugin.{plugin}.problem", "reading why it was not installed", window)
        raise CheckFailed(f"Install on {plugin} from the source put nothing in installed.json within {OPERATION_SECONDS}s; "
                          f"the row says {problem!r}; uDeck asked {described(asked)}")
    return record, asked


def _a_source(machine, sid):
    """The source `sources.json` lists with this id, or None."""
    listed = (_read_json(machine, SOURCES_FILE) or {}).get("sources") or []
    return next((source for source in listed if source.get("id") == sid), None)


def _trust(scene, sid, label, name=TEAM_NAME, address=TEAM_ADDRESS, copies=(), window=ui.SETTINGS_WINDOW,
           words=TRUST_CONFIRM, trusted=TRUSTED_MARK):
    """**Trust…** on the source's block, its words read, and **Trust**: `trustedAt` once `sources.json` has it, and the
    marks of its block, its rows and the rows of `copies` installed from it once they say it is trusted."""
    machine = scene.machine
    _press(machine, f"source.{sid}.trust", f"pressing Trust…: {label}", window)
    said = _wait_until(machine, f"source.{sid}.trustText", lambda said: bool(said), NOTICED_SECONDS, window=window)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"trust-{re.sub(r'[^a-z0-9]+', '-', label.lower())}.txt",
                   window=window)
    wanted = words.format(name=name, address=address)
    expect(_strip(said) == wanted, f"Trust… said {said!r} before trusting the source, not {wanted!r}")
    _press(machine, f"source.{sid}.trustConfirm", f"pressing Trust: {label}", window)
    written = _wait_for_disk(machine, lambda: bool((_a_source(machine, sid) or {}).get("trustedAt")), NOTICED_SECONDS)
    expect(written, f"after Trust, {SOURCES_FILE} says {_read_json(machine, SOURCES_FILE)!r}")
    mark = trusted.format(name=name)
    marks = _source_marks(machine, sid, lambda marks: marks == {mark}, f"after Trust: {label}", copies=copies, window=window)
    expect(marks == {mark}, f"after Trust, the source's block and rows are marked {marks}, not {mark!r}")
    return (_a_source(machine, sid) or {}).get("trustedAt")


def _texts_of(machine, identifiers, satisfied, label, seconds=NOTICED_SECONDS, window=ui.SETTINGS_WINDOW, places=None):
    """What the controls on the screen whose identifier is one of `identifiers` — or, a callable, one it keeps — say,
    isolates taken out, as a set: once `satisfied` with it, or as it is when `seconds` have passed. For texts that read
    alike, which may come back as one element under any one of their identifiers (`_row_of`): a set of one text says
    that none of them says another, not that each was read.

    Read on each of `places` — a control for each tab of Settings → Plugins, or plugin's card, the texts are on
    (`ui.reach`) — and gathered into one set: by default where each of `identifiers` is, and for a callable the screen
    as it is."""
    keeps = identifiers if callable(identifiers) else (lambda identifier: identifier in identifiers)
    if places is None:
        places = () if callable(identifiers) else tuple(identifiers)
    # One read for each tab the places are on — and each card: a plugin's place is read on its own, an id having
    # dots of its own.
    seen, visits = set(), []
    for place in places:
        where = (ui.plugins_tab_of(place), place if place.startswith("plugin.") else None)
        if where not in seen:
            seen.add(where)
            visits.append(place)
    deadline = machine.clock() + seconds
    while True:
        said = set()
        for place in visits or [None]:
            if place is not None:
                ui.reach(machine, place, f"going to {place}: {label}", window)
            dump = _read_the_screen(machine, f"reading the texts that read alike: {label}", window)
            said |= {_strip(ui.says(row)) for row in ui.controls(dump) if row.identifier and keeps(row.identifier)}
        if satisfied(said) or machine.clock() >= deadline:
            return said
        machine.sleep(1)


def _the_marks(sid, copies=()):
    """The identifiers of the marks that say the same of a source's copies: its block's, its catalogue's rows', and the
    rows of `copies` installed from it."""
    rows = {f"plugin.{plugin}.mark" for plugin in copies}
    return lambda identifier: identifier in rows or (identifier.startswith(f"source.{sid}.") and identifier.endswith(".mark"))


def _source_marks(machine, sid, satisfied, label, seconds=NOTICED_SECONDS, copies=(), window=ui.SETTINGS_WINDOW):
    """What the marks of the source's block, its rows and `copies`' rows say, as one set (`_texts_of`, `_the_marks`) —
    read on Sources, on Catalogue and on each copy's card."""
    return _texts_of(machine, _the_marks(sid, copies), satisfied, label, seconds, window,
                     places=(f"source.{sid}.mark", CATALOGUE_PLACE, *(f"plugin.{copy}.mark" for copy in copies)))


# A control on Catalogue, whatever it lists: where a source's rows are read (`_texts_of`).
CATALOGUE_PLACE = "catalogue.status"


def _stop_trusting(scene, sid, label, name=TEAM_NAME, window=ui.SETTINGS_WINDOW, words=STOP_TRUSTING_CONFIRM,
                   untrusted=NOT_TRUSTED):
    """**Stop trusting…** on the source's block, its words read, and **Stop trusting**: once `trustedAt` is gone and the
    block says *Not trusted…* again."""
    machine = scene.machine
    _press(machine, f"source.{sid}.trust", f"pressing Stop trusting…: {label}", window)
    said = _wait_until(machine, f"source.{sid}.trustText", lambda said: bool(said), NOTICED_SECONDS, window=window)
    wanted = words.format(name=name)
    expect(_strip(said) == wanted, f"Stop trusting… said {said!r}, not {wanted!r}")
    _press(machine, f"source.{sid}.trustConfirm", f"pressing Stop trusting: {label}", window)
    cleared = _wait_for_disk(machine, lambda: (_a_source(machine, sid) or {"trustedAt": "?"}).get("trustedAt") is None,
                             NOTICED_SECONDS)  # fmt: skip
    expect(cleared, f"after Stop trusting, {SOURCES_FILE} says {_read_json(machine, SOURCES_FILE)!r}")
    said = _wait_until(machine, f"source.{sid}.mark", lambda said: said == untrusted, NOTICED_SECONDS, window=window)
    expect(said == untrusted, f"after Stop trusting, the source's block says {said!r}, not {untrusted!r}")


def _status_becomes(machine, plugin, status, seconds=NOTICED_SECONDS):
    """`plugin`'s record once its verification says `status` — or as it is when `seconds` have passed."""
    _wait_for_disk(machine, lambda: ((_record(machine, plugin) or {}).get("verification") or {}).get("status") == status,
                   seconds)  # fmt: skip
    return _record(machine, plugin) or {}


def _expect_a_source_record(record, sid, commit, version, plugin, trusted=False):
    """A record of a copy of the source's default branch: its id, someone/team-plugins as it was named, nobody's guarantee
    — or, `trusted`, the source's."""
    wanted = {"source": sid, "repository": {"provider": "github", "host": "github.com", "path": TEAM},
              "ref": {"kind": "default", "name": "main"}, "commit": commit, "version": version}  # fmt: skip
    wrong = {key: record.get(key, "(missing)") for key, value in wanted.items() if record.get(key, "(missing)") != value}
    expect(not wrong, f"installed.json says {wrong} of {plugin}, where the source's copy has {({k: wanted[k] for k in wrong})}")
    verification = record.get("verification") or {}
    if trusted:
        expect(verification.get("status") == "trusted" and verification.get("by") == sid,
               f"installed.json's verification of {plugin} is {verification!r}: trusted, by {sid}")  # fmt: skip
        return
    expect(verification.get("status") == "unverified" and "by" in verification and verification.get("by") is None,
           f"installed.json's verification of {plugin} is {verification!r}: unverified, by nobody")  # fmt: skip


def _expect_only_the_source(heard, number, what, raw_commit=None, plugin=TEAM_CLOCK, manifests=False):
    """uDeck's requests `heard` are the source's alone: the API by its number, and raw files of `plugin` — at
    `raw_commit`, when given — or, `manifests`, a plugin's manifest or the passport, by its name."""
    stray = []
    for request in heard:
        if request.is_api and request.path.startswith(f"/api/repositories/{number}"):
            continue
        found = request.raw_file(TEAM)
        if found is not None and (raw_commit is None or found[0] == raw_commit) and (
                found[1].startswith(f"plugins/{plugin}/") or (manifests and (found[1] == "udeck-plugins.json"
                                                                          or found[1].endswith("/manifest.json")))):
            continue
        stray.append(request)
    expect(not stray, f"{what}, uDeck also asked {described(stray)}: only the source, by its number, and its files")


def _expect_no_credential(scene):
    """No request in the fake's log carried a credential: a source added without a token is read anonymously."""
    carried = [r for r in scene.github.read_log("reading the fake's log for credentials") if r.credential != "none"]
    expect(not carried, f"requests carried a credential: {described(carried)}")


AGE_A_STATE = """\
import json, sys, time
path, days = sys.argv[1], float(sys.argv[2])
with open(path) as file:
    state = json.load(file)
then = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - days * 86400))
for key in sys.argv[3:]:
    state[key] = then
with open(path + ".new", "w") as file:
    json.dump(state, file, indent=2)
print(then)
"""


def _age_a_state(machine, path, days, *keys):
    """A catalogue's `state.json` with `keys` made `days` old — written beside it and moved over it."""
    step = f"making {', '.join(keys)} of {path} {days} days old"
    said = machine.ssh.run(f"/usr/bin/python3 -c {shlex.quote(AGE_A_STATE)} {path} {days} {' '.join(keys)} && "
                           f"mv {path}.new {path}", step)  # fmt: skip
    if not said.stdout.strip():
        raise LabError(step, f"{path} was not rewritten: {said.stderr.strip()!r}")


def _the_sources_files(machine, sid, label):
    """`sources.json` and every file of `catalogue/<sid>/`, each with its SHA-256: the same text is the same bytes."""
    said = machine.ssh.ask(f"cd {UDECK_HOME} && find sources.json catalogue/{sid} -type f | LC_ALL=C sort | "
                           "while IFS= read -r f; do /usr/bin/shasum -a 256 \"$f\"; done", f"hashing the source's files {label}")
    if said.returncode != 0 or "sources.json" not in said.stdout:
        raise LabError(f"hashing the source's files {label}", f"they could not be read: {said.stderr.strip()!r}")
    return said.stdout


def _the_release(lab, version):
    """The published release `version`, fetched to this Mac and checked against its own appcast — or the lab could not check."""
    catalogue = releases.Catalogue(releases.GitHub(get=lab.web), lab.repo_root, lab.note, get=lab.web)
    try:
        return catalogue.fetch(catalogue.named(version))
    except releases.ReleaseError as error:
        raise LabError(f"fetching uDeck {version} from GitHub", error.reason) from None


class Scene:
    """One check's machine: uDeck installed and running, the fake serving, uDeck's log kept."""

    def __init__(self, machine, check_dir, lab, github, log, mark, started_at):
        self.machine = machine
        self.check_dir = check_dir
        self.lab = lab
        self.github = github
        self.log = log
        self.mark = mark
        self.started_at = started_at

    def close(self):
        """Evidence, then the fake stopped. Never raises: the verdict is already made."""
        # The last screenshot is the lab's own ("at the end"), taken for every check.
        self.github.collect_log(self.check_dir)
        self.log.collect(self.check_dir, self.mark, "collecting uDeck's own account", name="udeck.log")
        for path in (INSTALLED, LAYOUT, GRANTS, PLUGIN_SETTINGS):
            try:
                text = self.machine.ssh.ask(f"cat {path} 2>/dev/null || true", "collecting uDeck's files").stdout
                if text:
                    (self.check_dir / path.rsplit("/", 1)[-1]).write_text(text)
            except (LabError, OSError):
                pass
        try:
            ui.forget_secrets(self.machine, "forgetting the lab's fixture secrets")
        except LabError:
            pass
        self.github.stop()


def _prepare(machine, check_dir, lab, main, launch=True, updates_itself=True, tokens=False, **state):
    """A lab build installed on a machine with nothing of uDeck's in it, the fake serving, and uDeck started.

    The feed is one nobody serves, as for the settings checks: a lab build must
    not be able to update itself against anything real (Q41). `~/.udeck` is taken
    away before uDeck starts — a fresh guest has none, and one shared with an
    earlier check (`--vm per-group`) must not lend this one its plugins.

    `updates_itself` False starts uDeck with **Update verified plugins by
    themselves** off (`settings.json`, `autoUpdateVerified: false`): a check that
    moves `main` to press **Update** on what it offers would otherwise see it
    put in place by itself first.

    `tokens` True, for a check that keeps a token: uDeck's Keychain item of
    tokens gone first (`_no_token_item_left`), so that what the check finds there
    is its own — or the check could not check. Any other check deletes it as far
    as the machine lets it, no more: the item of another check's build is one
    macOS would ask about.
    """
    feed = updates.Feed(machine, lab.note)
    build = lab.builder(feed.url, check_dir.name).build(*VERSION)
    app.install(machine, build.zip, lab.note)
    step = "preparing the machine for a plugin check"
    there = app.installed_version(machine)
    if there != VERSION:
        raise LabError(step, f"the lab installed {VERSION}, but the machine has {there}")
    machine.ssh.run(f"rm -rf {UDECK_HOME} /tmp/udeck-e2e-manifest.json", step)
    if tokens:
        _no_token_item_left(machine, step)
    else:
        _token_item_gone_if_it_can(machine, lab, step)
    if not updates_itself:
        machine.ssh.run(f"mkdir -p {UDECK_HOME}", step)
        _write(machine, SETTINGS, {"autoUpdateVerified": False}, "starting uDeck with updates by themselves off")

    github = FakeGitHub(machine, lab.note)
    github.serve(check_dir, main=main, **state)
    log = panel.GestureLog(machine, lab.note)
    log.keep("asking the guest to keep uDeck's own account")
    mark = log.mark("marking the start")
    started_at = float(machine.ssh.run("/bin/date +%s", step).stdout.strip())
    if launch:
        app.launch(machine)
        machine.screenshot(check_dir, "uDeck running")
    scene = Scene(machine, check_dir, lab, github, log, mark, started_at)
    # The build it installed, for a check that puts it back after another uDeck.
    scene.build = build
    return scene


# What `security find-generic-password` exits with when there is no such item (errSecItemNotFound).
NO_SUCH_ITEM = 44


def _open_token(machine, sid, label):
    """**Token…** on the source pressed until its field is there: the button is not offered while the source is read,
    and a press then lands on nothing."""
    for attempt in range(1, 4):
        _press(machine, f"source.{sid}.token", f"opening Token…: {label} (try {attempt})")
        field = _wait_until(machine, f"source.{sid}.token.tokenField", lambda said: said is not None, NOTICED_SECONDS,
                            present=True)  # fmt: skip
        if field is not None:
            return
    raise CheckFailed(f"Token… on the source opened no field to paste a token into: {label}")


def _error_kind(said):
    """The kind of a state's `lastError` as uDeck writes it — Swift's coding of an enum case, `{"unauthorized": {}}`,
    a case with values carrying them inside — or None when there is none."""
    if isinstance(said, dict) and len(said) == 1:
        return next(iter(said))
    return said if isinstance(said, str) else None


def _the_token_item_is_there(machine, step):
    """Whether uDeck's Keychain item of tokens is in the machine's login keychain — asked by its metadata alone, without
    `-w`: nothing is decrypted, so macOS asks nobody (S4-22). The guest's, never this Mac's. Any answer but "there" and
    "no such item" is the lab's problem, never read as either."""
    done = machine.ssh.run(f"security find-generic-password {TOKENS_ITEM} >/dev/null", step, seconds=20, check=False)
    if done.returncode not in (0, NO_SUCH_ITEM):
        raise LabError(step, f"the Keychain could not be asked (security exited {done.returncode}): {done.stderr.strip()!r}")
    return done.returncode == 0


def _token_item_gone_if_it_can(machine, lab, step):
    """uDeck's Keychain item of tokens deleted as far as the machine lets it, for a check that keeps no token: nothing of
    uDeck's left includes it, since another check's build — another ad-hoc signature — would be asked about by macOS
    if this one read it. Without a verdict: a deletion refused or stalled is said, never this check's failure."""
    try:
        machine.ssh.run(f"security delete-generic-password {TOKENS_ITEM} >/dev/null 2>&1", step, seconds=20, check=False)
    except LabError as error:
        lab.note(f"   uDeck's Keychain item of tokens was not deleted: {error.reason}")


def _no_token_item_left(machine, step):
    """uDeck's Keychain item of tokens, left by an earlier check on this machine, deleted — under a timeout, as the
    fallback S4-22 allows — so that a check that keeps a token finds only its own there. Still there afterwards: the
    check could not check, never a pass on another check's token."""
    if not _the_token_item_is_there(machine, step):
        return
    machine.ssh.run(f"security delete-generic-password {TOKENS_ITEM} >/dev/null 2>&1", step, seconds=20, check=False)
    if _the_token_item_is_there(machine, step):
        raise LabError(step, "uDeck's Keychain item of tokens from an earlier check could not be deleted on this machine")


def _secret(scene, name, token):
    """A fixture token in a file of its own in the guest (`ui.keep_secret`), forgotten when the check closes."""
    return ui.keep_secret(scene.machine, name, token, f"keeping the fixture token {name} for the check")


def _catalogue_files(scene, commit):
    """The paths building the catalogue at `commit` needs: the passport and every plugin's manifest."""
    folders = sorted({path.split("/")[1] for path in scene.github.facts()["commits"][commit]["paths"] if path.startswith("plugins/") and path.count("/") == 1})
    return {"udeck-plugins.json", *(f"plugins/{folder}/manifest.json" for folder in folders)}


def _the_catalogue_read(scene, since, commit, seconds=CATALOGUE_SECONDS):
    """uDeck's requests from `since` on, once they hold the whole catalogue at `commit` — or a failure.

    Not reading the catalogue at launch is uDeck's failure, whichever check
    notices it first: every check here starts from a uDeck that read it by itself.
    """
    wanted = _catalogue_files(scene, commit)
    sha = scene.github.commit(commit)
    deadline = scene.machine.clock() + seconds
    while True:
        heard = _since(scene, since, "listening to the fake")
        got = {r.raw_file()[1] for r in heard if r.raw_file() and r.raw_file()[0] == sha and r.status == 200}
        if wanted <= got:
            return heard
        if scene.machine.clock() >= deadline:
            if not scene.github.answers_now("asking whether the fake is still there"):
                raise LabError("listening to the fake", "the fake no longer answers, so what uDeck did not ask says nothing")
            panel.expect_it_was_still_there(scene.machine, "listening to the fake", "uDeck was gone before it read the catalogue")
            raise CheckFailed(
                f"{seconds}s after it started, with nothing pressed, uDeck had not read the catalogue at {commit}: "
                f"it fetched {sorted(got)} of {sorted(wanted)}; everything it asked: {described(heard)}"
            )
        scene.machine.sleep(1)


def _count(scene, step="reading the fake's log"):
    """Where the fake's log stands now: every request so far, the lab's included."""
    return len(scene.github.read_log(step))


def _since(scene, before, step="reading the fake's log"):
    """uDeck's requests after the first `before` lines of the log (`_count`)."""
    return plugin_repository.uDecks(scene.github.read_log(step)[before:])


def _press(machine, identifier, what, window=ui.SETTINGS_WINDOW):
    """A control uDeck has to offer, pressed — and one it does not offer is uDeck's failure, not the lab's."""
    try:
        return ui.click(machine, identifier, what, window)
    except NotThere as error:
        raise CheckFailed(f"{what}: uDeck does not offer it — {error.reason}") from None


def _wait_until(machine, identifier, satisfied, seconds, window=ui.SETTINGS_WINDOW, present=False):
    """What the control says once `satisfied` by it — or what it said in a walk begun after the time was up (None when absent).

    A verdict against the control comes only from a walk that began at or
    after the deadline. One walk of Settings → Plugins took System Events 40 to
    60 s, much longer than the deadlines here (the accessibility helper takes a
    tenth of a second since 2026-10-12, and the rule stands: a walk still reads
    a pane's controls one after another), and a walk takes the list of a pane's
    controls when it reaches it and reads each one after: a walk begun before
    uDeck changed the control and read after it returns the control as it
    was, twice over, or not at all. Measured in R3 (.build/e2e/kept/,
    `plugins.modified-locally`, `race.txt`): a line appended to `uptime.sh`
    at a chosen moment inside one walk left that walk without the row's mark,
    with the old mark, or with the mark several times, while the next walk
    read **Modified locally** each time. So the deadline is as fine as the
    walk: the control has to say it by the time a walk begun after the
    deadline reads it.
    """
    deadline = machine.clock() + seconds
    while True:
        began = machine.clock()
        dump = _read_the_screen(machine, f"reading {identifier}", window)
        found = ui.element(dump, identifier)
        said = None if found is None else (ui.says(found) if not present else ui.says(found) or identifier)
        if satisfied(said) or began >= deadline:
            return said
        machine.sleep(1)


def _read_the_screen(machine, step, window=ui.SETTINGS_WINDOW):
    """Every control with an identifier on a screen (`ui.identified`): the panel is small, and walked deeper."""
    return ui.identified(machine, step, window, depth=ui.MAX_DEPTH if window == ui.PANEL else ui.IDENTIFIED_DEPTH)


def _row_of(dump, plugin):
    """The controls of `plugin`'s catalogue row that are on the screen.

    By prefix, and not by one identifier every row has: SwiftUI hands the
    accessibility API one element for texts that read alike, so the **Verified**
    label of every catalogue row came back as the installed row's
    `plugin.uptime.mark`, at its place (.build/e2e/20260928-215137Z,
    plugins.install-fetches-one-folder/after-the-install.txt). What a row always
    has of its own is its state, its button or its **Details**.
    """
    return [row for row in ui.controls(ui.showing(dump, f"catalogue.{plugin}.state")) if row.identifier.startswith(f"catalogue.{plugin}.")]


def _wait_for_disk(machine, satisfied, seconds):
    deadline = machine.clock() + seconds
    while True:
        if satisfied():
            return True
        if machine.clock() >= deadline:
            return False
        machine.sleep(1)


def _read_json(machine, path, step="reading uDeck's files"):
    text = machine.ssh.ask(f"cat {path} 2>/dev/null || true", step).stdout
    if not text.strip():
        return None
    try:
        return json.loads(text)
    except ValueError as error:
        raise LabError(step, f"{path} is not JSON ({error}): {text[:200]!r}") from None


def _exists(machine, path, step="looking in ~/.udeck"):
    return machine.ssh.ask(f"test -e {path}", step).returncode == 0


def _count_of_runs(machine, path):
    """The count a plugin keeps of its runs at `path`, as a number; None when there is none, or it is not a number."""
    text = machine.ssh.ask(f"cat {path} 2>/dev/null || true", "reading the plugin's count of its runs").stdout.strip()
    return int(text) if text.isascii() and text.isdigit() else None


def _keep_the_pane(machine, check_dir, lab, name, window=ui.SETTINGS_WINDOW, showing=None):
    """The settings window's walk, kept beside the report, and returned; its screenshot taken with the control
    `showing` scrolled into view first where the machine can scroll (a runner's screen is too short for the pane)."""
    # On the tab — and the card — that holds what the screenshot is for, before
    # the walk kept beside it: the two are of one screen.
    if showing is not None:
        ui.reach(machine, showing, f"going to {showing}", window)
    dump = _read_the_screen(machine, "reading Settings → Plugins", window)
    try:
        (check_dir / name).write_text(dump)
    except OSError as error:
        lab.note(f"   {name} could not be written: {error}")
    if showing is not None and getattr(machine, "scroll", None) is not None:
        ui.in_view(machine, showing, f"bringing {showing} into view", window)
    machine.screenshot(check_dir, name.removesuffix(".txt"))
    return dump


def _install(scene, plugin, pane_open=False, window=ui.SETTINGS_WINDOW):
    """**Install** pressed on a catalogue row: the record it left, and uDeck's requests from the click on."""
    machine = scene.machine
    if not pane_open:
        ui.plugins_pane(machine, "opening Settings → Plugins")
    before = _count(scene)
    record = _operate(scene, f"catalogue.{plugin}.install", f"installing {plugin}", lambda r: r is not None, plugin, window)
    asked = _since(scene, before, "reading the fake's log")
    if record is None:
        problem = ui.reads(machine, f"catalogue.{plugin}.problem", "reading why it was not installed", window)
        raise CheckFailed(f"Install on {plugin} put nothing in installed.json within {OPERATION_SECONDS}s; the row says {problem!r}; uDeck asked {described(asked)}")
    return record, asked


def _operate(scene, identifier, what, done, plugin=UPTIME, window=ui.SETTINGS_WINDOW):
    """A button pressed, and `installed.json`'s record of `plugin` once `done` says it is what the press was for."""
    _press(scene.machine, identifier, what, window)
    record = None
    deadline = scene.machine.clock() + OPERATION_SECONDS
    while True:
        record = ((_read_json(scene.machine, INSTALLED) or {}).get("plugins") or {}).get(plugin)
        if done(record) or scene.machine.clock() >= deadline:
            return record if done(record) else None
        scene.machine.sleep(1)


def _keep_a_dot_env(machine, step):
    """A `.env` of the operator's, with a token of its own, put into the installed folder: the token."""
    # Its own each time: a guest shared with an earlier check keeps its Trash.
    token = f"TOKEN={uuid.uuid4().hex}"
    machine.ssh.run(f"printf '%s\\n' {token} > {UDECK_HOME}/plugins/{UPTIME}/.env", f"keeping a .env beside the plugin {step}")
    return token


def _warned_then_confirmed(scene, button, row, what, version, done):
    """`button` pressed; the warning on `row` says the Trash and `version`; confirmed; the record `done` wants."""
    machine = scene.machine
    _press(machine, button, f"pressing {what}")
    warning = _wait_until(machine, f"{row}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-warning-before-{what.split()[0].lower()}.txt")
    expect(
        warning is not None and TRASH_WARNING.format(id=UPTIME) in warning and version in warning,
        f"with a .env in {UPTIME}'s folder, {what} said {warning!r} before replacing it; it has to say "
        f"{TRASH_WARNING.format(id=UPTIME)!r}… and name {version}",
    )
    record = _operate(scene, f"{row}.confirm", f"confirming {what}", done)
    expect(record is not None, f"{what} was confirmed and installed.json never showed it: {_read_json(machine, INSTALLED)!r}")
    return record


def _expect_it_in_the_trash(machine, token, what):
    """The `.env` with `token` is in the guest's Trash, and no longer in the folder."""
    looked = machine.ssh.ask(f"grep -rl {token} ~/.Trash", "looking in the Trash")
    if looked.returncode > 1:
        raise LabError("looking in the Trash", f"the guest's Trash could not be read: {looked.stderr.strip()!r}")
    expect(looked.stdout.split(), f"the .env that was in {UPTIME}'s folder is not in the Trash after {what}")
    expect(
        not _exists(machine, f"{UDECK_HOME}/plugins/{UPTIME}/.env"),
        f"the .env is still in {UPTIME}'s folder after {what}: it was not what {what} replaced",
    )


def _hold_on_the_card(scene, label):
    """**Hold** pressed on `uptime`'s card in the panel, and left running — one the card does not offer is uDeck's failure."""
    machine = scene.machine
    _open_the_panel(machine, "opening the panel to press Hold")
    hold = f"card.{UPTIME}.action.0"
    try:
        button = ui.wait_for(machine, hold, "waiting for the card's Hold", ui.PANEL)
    except NotThere as error:
        raise CheckFailed(f"{UPTIME}'s card offers no Hold action: {error.reason}") from None
    machine.click(*button.middle, "pressing Hold on the card")
    started = _wait_for_disk(machine, lambda: "started" in _hold_log(machine), NOTICED_SECONDS)
    if not started:
        raise CheckFailed(f"Hold was pressed and the action never started: {_hold_log(machine)!r}")
    _put_the_panel_away(machine, "after pressing Hold")
    if not _hold_is_running(machine):
        raise LabError(label, f"the action ended by itself: {_hold_log(machine)!r}")


def _expect_uDeck_said(scene, mark, words, label, seconds=NOTICED_SECONDS):
    """uDeck's own log, from `mark`, holding `words` — the reason it gives for what it did — or the check fails.

    What a control shows from outside (nothing fetched, the row's words) is the
    same for every reason a plugin does not update itself; this is the one place
    uDeck says which reason it was.
    """
    deadline = scene.machine.clock() + seconds
    while True:
        said = scene.log.read(mark, f"reading uDeck's log {label}")
        if words in said or scene.machine.clock() >= deadline:
            break
        scene.machine.sleep(2)
    lines = [line for line in said.splitlines() if "itself" in line]
    expect(words in said, f"{label}, uDeck's log does not say {words!r}; of updating by itself it says {lines[-6:]!r}")


def _hold_log(machine):
    return machine.ssh.ask(f"cat {HOLD_LOG} 2>/dev/null || true", "reading the action's own log").stdout


def _hold_is_running(machine):
    return machine.ssh.ask("/usr/bin/pgrep -f hold.sh", "asking whether the action runs").returncode == 0


def _status(machine, plugin):
    """`installed.json`'s verification status of `plugin`, or None."""
    record = ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(plugin) or {}
    return (record.get("verification") or {}).get("status")


def _look_up(scene, link, label, came_to="link.head", window=ui.SETTINGS_WINDOW):
    """`link` typed into **Install from a link…** and looked up: uDeck's requests from the press on, and the walk once it says what it came to — `came_to`, the sheet's head, or whatever else a check expects it to come to."""
    machine = scene.machine
    dump = _read_the_screen(machine, f"looking for the link sheet: {label}", window)
    if ui.element(dump, "link.field") is None:
        _press(machine, "plugins.installFromLink", f"pressing Install from a link…: {label}", window)
    try:
        field = ui.wait_for(machine, "link.field", f"waiting for the link field: {label}", window)
    except NotThere as error:
        raise CheckFailed(f"Install from a link… offers no field to paste a link into: {error.reason}") from None
    machine.click(*field.middle, f"putting the cursor in the link field: {label}")
    ui.type_text(machine, link, f"typing {link}: {label}")
    typed = _wait_until(machine, "link.field", lambda said: said == link, config.UI_CHANGE_SECONDS, window)
    if typed != link:
        raise LabError(f"typing the link: {label}", f"the field reads {typed!r} after {link!r} was typed into it")
    before = _count(scene)
    _press(machine, "link.lookUp", f"pressing Look up: {label}", window)
    deadline = machine.clock() + OPERATION_SECONDS
    while True:
        dump = _read_the_screen(machine, f"reading what the link came to: {label}", window)
        found = {row.identifier for row in ui.controls(dump)}
        if found & {"link.head", "link.refused", "link.catalogue"} or machine.clock() >= deadline:
            break
        machine.sleep(1)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-link-sheet-{label.replace(' ', '-')}.txt", window)
    if came_to not in found:
        said = (ui.says(ui.element(dump, "link.refused")) or ui.says(ui.element(dump, "link.catalogue"))
                or ui.says(ui.element(dump, "link.head")))
        raise CheckFailed(f"{link} came to {said or 'nothing'} within {OPERATION_SECONDS}s; uDeck asked "
                          f"{described(_since(scene, before))}")
    return _since(scene, before), dump


def _install_from_the_link(scene, plugin, label):
    """**Install** pressed on `plugin`'s row in the link sheet: the record it left, and uDeck's requests from the click on."""
    before = _count(scene)
    record = _operate(scene, f"link.{plugin}.install", f"installing {plugin} from the link: {label}",
                      lambda r: r is not None and not ((r.get("ref") or {}).get("kind") in (None, "default")), plugin)
    asked = _since(scene, before)
    if record is None:
        problem = ui.reads(scene.machine, f"link.{plugin}.problem", "reading why it was not installed")
        raise CheckFailed(f"Install on {plugin} from {label} put no record of it in installed.json within "
                          f"{OPERATION_SECONDS}s; the row says {problem!r}; uDeck asked {described(asked)}")
    return record, asked


def _close_the_link_sheet(scene, label, window=ui.SETTINGS_WINDOW):
    """The link sheet closed, so that the rows below it are read alone (`_row_of`)."""
    _press(scene.machine, "link.close", f"closing the link sheet: {label}", window)
    scene.machine.sleep(config.SETTLE_SECONDS)


def _expect_only(heard, commit, api, raw, what, every=False, repository=config.PLUGINS_REPOSITORY):
    """uDeck's requests `heard` are the API paths `api` and the raw files `raw` of `repository` — the official one, or a fork — at `commit`: nothing else, from no other repository; `every` raw file once, when asked."""
    stray = []
    files = []
    for request in heard:
        if request.is_api and request.path in api:
            continue
        found = request.raw_file(repository)
        if found is not None and found[0] == commit and found[1] in raw:
            files.append(found[1])
            continue
        stray.append(request)
    expect(not stray, f"{what}, uDeck also asked {described(stray)}; it asks for {sorted(api)} and the files "
                      f"{sorted(raw)} at {commit[:7]}, through {repository}, and nothing else")
    if every:
        missing = sorted(set(raw) - set(files))
        twice = sorted({path for path in files if files.count(path) > 1})
        expect(not missing and not twice,
               f"{what}, uDeck never fetched {missing} and fetched {twice} more than once")  # fmt: skip


def _expect_an_unverified_record(record, ref, commit, version, plugin=UPTIME, repository=config.PLUGINS_REPOSITORY):
    """A record of the official source's copy from a branch or a pull request — of `repository`, the official one or a fork: where it came from, and nobody's guarantee."""
    wanted = {"source": "official", "ref": ref, "commit": commit, "version": version,
              "repository": {"provider": "github", "host": "github.com", "path": repository}}  # fmt: skip
    wrong = {key: record.get(key, "(missing)") for key, value in wanted.items() if record.get(key, "(missing)") != value}
    expect(not wrong, f"installed.json says {wrong} of {plugin}, where the install from the link has to have written "
                      f"{({k: wanted[k] for k in wrong})}")
    verification = record.get("verification") or {}
    expect(verification.get("status") == "unverified" and "by" in verification and verification.get("by") is None,
           f"installed.json's verification of {plugin} is {verification!r}: unverified, by nobody")  # fmt: skip


def _expect_the_row_says(scene, plugin, source, label):
    """`plugin`'s row in Settings: **Unverified**, and where the copy came from."""
    machine = scene.machine
    mark = _wait_until(machine, f"plugin.{plugin}.mark", lambda said: said == UNVERIFIED, NOTICED_SECONDS)
    dump = _keep_the_pane(machine, scene.check_dir, scene.lab, f"{label.replace(' ', '-')}.txt")
    said = ui.says(ui.element(dump, f"plugin.{plugin}.from"))
    expect(mark == UNVERIFIED and said == source,
           f"{plugin}'s row says {mark!r} · {said!r}, not {UNVERIFIED!r} · {source!r}")  # fmt: skip
    expect(ui.element(dump, f"plugin.{plugin}.refPage") is not None,
           f"{plugin}'s row offers no link to the page it came from")


def _the_card_asks(scene, plugin, label, header=UNVERIFIED):
    """The panel opened, and `plugin`'s card read once it asks for consent and stands still: its controls by identifier, and its texts.

    `header` is what the card's header says, None for nothing: a trusted
    source's copy says nothing there, as a verified one does.

    Still, because the checks click **Allow** and **Decline** where this read
    them, and the panel grows from the shortcut on a spring: a card read while
    it grows is read where it is passing through (`ui._settled`, the same rule
    for one control). Measured on GitHub runners on 2026-10-12, once the lab's
    helper stopped walking into the settings window's title-bar buttons, the
    readings that failed read the card 26 to 36 points right of where it came to
    rest, and the click meant for the 66-point **Decline** landed past its edge:
    4 readings of 7 of `plugins.unverified-asks-even-for-nothing` (runs
    38317811235, 38318963221), against 0 of 6 on the tree before (38319657054),
    where the card was read within 11 points of rest. Why the panel was still
    moving later than before is not measured; the likeliest difference is the
    three `ThemeWidgetControlViewService` those walks used to start in uDeck
    first (README, "The accessibility helper"). A card still moving after
    `CARD_SETTLES_SECONDS` of its own is not clicked at all.
    """
    machine = scene.machine
    _open_the_panel(machine, f"opening the panel: {label}")
    allow = f"consent.{plugin}.allow"
    dump, texts = _wait_for_the_card(machine, lambda found, texts: allow in found, CARD_SECONDS + NOTICED_SECONDS)
    dump, texts = _once_it_stands_still(machine, dump, texts, allow, machine.clock() + CARD_SETTLES_SECONDS)
    machine.screenshot(scene.check_dir, f"{plugin} asks: {label}")
    _keep(scene.check_dir, f"card-{label.replace(' ', '-')}.txt", "\n".join(texts) + "\n\n" + dump)
    found = {row.identifier: row for row in ui.controls(dump) if row.identifier}
    expect(allow in found, f"{plugin}, {label}, does not ask for consent on its card; the panel says {texts}")
    said = ui.says(found.get(f"card.{plugin}.unverified")) or None
    expect(said == header, f"{plugin}'s card, {label}, says {said!r} in its header, not {header!r}")
    return found, texts


def _the_card_says_unverified(scene, plugin, label):
    """`plugin`'s card asks, saying where its code comes from and **Unverified** in its header; allowed, it runs and still says so."""
    found, texts = _the_card_asks(scene, plugin, label)
    source = ui.says(found.get(f"consent.{plugin}.source"))
    expect(NOBODY_VERIFIED.format(number=PULL, repository=config.PLUGINS_REPOSITORY) in source,
           f"{plugin}'s card says {source!r} of where its code comes from")
    scene.machine.click(*found[f"consent.{plugin}.allow"].middle, f"allowing {plugin}: {label}")
    card = _read_the_card(scene, plugin, label, lambda card: RUNS in card and card[RUNS] not in ("", "unknown"))
    dump = ui.identified(scene.machine, "reading the card's header", ui.PANEL, depth=ui.MAX_DEPTH)
    header = ui.says(ui.element(dump, f"card.{plugin}.unverified"))
    scene.machine.screenshot(scene.check_dir, f"{plugin}'s card header: {label}")
    _put_the_panel_away(scene.machine, label)
    expect(header == UNVERIFIED, f"{plugin}'s card, allowed and running, says {header!r} in its header, not {UNVERIFIED!r}")
    return card


def _expect_a_warning_that_changes_nothing(scene, row, what, words, tree, button=None):
    """`button` (the row's Install) pressed: its warning says `words`, and the folder, which hashes to `tree`, and the record are as they were."""
    machine = scene.machine
    before = _read_json(machine, INSTALLED)
    _press(machine, button or f"{row}.install", f"pressing {what}")
    warning = _wait_until(machine, f"{row}.confirmText", lambda said: bool(said), NOTICED_SECONDS)
    _keep_the_pane(machine, scene.check_dir, scene.lab, f"the-warning-{what.split()[0].lower()}.txt")
    expect(warning is not None and words in warning, f"{what} said {warning!r} before replacing anything; it has to say {words!r}")
    expect(_read_json(machine, INSTALLED) == before, f"while the warning of {what} was up, installed.json changed")
    now = scene.github.tree_in_guest(f"{UDECK_HOME}/plugins/{UPTIME}", "hashing the folder under the warning")
    expect(now == tree, f"while the warning of {what} was up, the folder became {now}, not {tree}")


def _expect_a_whole_record(record, commit, tree, version, pinned, previous, against=None):
    """Every field of an `installed.json` record, as docs/plugin-repository.md lists them — verified against `commit`, or the head `against`."""
    wanted = {
        "source": "official",
        "repository": {"provider": "github", "host": "github.com", "path": config.PLUGINS_REPOSITORY},
        "ref": {"kind": "default", "name": "main"},
        "commit": commit,
        "tree": tree,
        "version": version,
        "pinned": pinned,
        "previous": previous,
    }
    wrong = {key: record.get(key, "(missing)") for key, value in wanted.items() if record.get(key, "(missing)") != value}
    expect(not wrong, f"installed.json says {wrong}, where the install has to have written {({k: wanted[k] for k in wrong})}")
    verification = record.get("verification") or {}
    expect(
        verification.get("status") == "verified" and verification.get("by") == "official"
        and verification.get("checkedAgainst") == (against or commit) and bool(verification.get("checkedAt")),
        f"installed.json's verification is {verification!r}",
    )  # fmt: skip
    expect(bool(record.get("installedAt")), f"installed.json has no installedAt: {record!r}")


def _merge(scene, commit, step, main=None, into=None):
    """Pull request #3 squash-merged as `commit`, the way GitHub merges one: closed, merged as that commit, its branch
    gone — and `main` at it, or at `main`, moved on past it; or, merged into the branch `into`, that branch at it and
    `main` at `main`."""
    merged = {**PULLS[PULL], "state": "closed", "merged": True, "merge_commit": commit}
    if into is None:
        scene.github.tell(step, main=main or commit, branches={}, pulls={PULL: merged})
    else:
        if main is None:
            raise ValueError("a merge into another branch says where main is")
        scene.github.tell(step, main=main, branches={into: commit}, pulls={PULL: {**merged, "base": into}})


def _show_the_catalogue_row(scene, identifier, label, window=ui.SETTINGS_WINDOW):
    """The catalogue row holding `identifier`, scrolled into view where the screen is too short for the pane (a
    runner's), and a screenshot of it kept for a person to read what the walk cannot."""
    machine = scene.machine
    if getattr(machine, "scroll", None) is not None:
        ui.in_view(machine, identifier, f"bringing {identifier} into view", window)
    machine.screenshot(scene.check_dir, label)


def _move_the_pull_request(scene, head, step):
    """Pull request #3's head at the fixture commit `head` — a push to its branch; open, as it was."""
    scene.github.tell(step, pulls={PULL: {**PULLS[PULL], "head": head}})


def _leave_the_reserve(scene, step):
    """The fake told that all but `RESERVE - 1` of the hour's requests will be spent once uDeck asks one more: what
    the read at launch is left with once the catalogue's own question is answered, so that it asks nothing more."""
    used = sum(1 for request in scene.github.read_log(step) if request.is_api and request.status != 403)
    scene.github.tell(step, spent=max(0, HOURLY - used - 1 - (RESERVE - 1)))


def _the_launch_read(scene, before):
    """uDeck's requests from `before` on, once the read at launch has asked for the default branch's head and what
    follows it has had `LEFT_ALONE_SECONDS` — a failure when it never asks."""
    machine = scene.machine
    main = f"/api/repos/{config.PLUGINS_REPOSITORY}/commits/main"
    read = _wait_for_disk(machine, lambda: any(r.is_api and r.path == main for r in _since(scene, before)),
                          CATALOGUE_SECONDS)  # fmt: skip
    if not read:
        panel.expect_it_was_still_there(machine, "waiting for the read at launch", "uDeck was gone before it read the catalogue")
        raise CheckFailed(f"{CATALOGUE_SECONDS}s after a launch with the catalogue {AGED_DAYS} days old, uDeck had not "
                          f"read it: {described(_since(scene, before))}")
    return _left_alone(scene, before)


def _expect_the_copy_as_it_was(scene, installed, folder, label):
    """`uptime`'s record the copy `installed` was, unverified, and its folder the very one `folder` read."""
    machine = scene.machine
    record = _record(machine, UPTIME)
    expect(_the_copy(record) == _the_copy(installed) and _status(machine, UPTIME) == "unverified",
           f"{label}, installed.json says {record!r}: the copy was changed without a press")
    expect(_identity(machine, UPTIME, label) == folder, f"{label}, uptime's folder or a file in it was replaced")


def _record(machine, plugin):
    """`installed.json`'s record of `plugin`, or None."""
    return ((_read_json(machine, INSTALLED) or {}).get("plugins") or {}).get(plugin)


def _followed(machine, plugin):
    """What `followed.json` keeps of the pull request `plugin`'s copy came from, or None."""
    return ((_read_json(machine, FOLLOWED) or {}).get("pulls") or {}).get(plugin)


def _the_copy(record):
    """What a record says of the copy — everything but `verification`, which is what was found the last time uDeck
    looked, against the head of the time, and is written again whenever the head moves."""
    return {key: value for key, value in (record or {}).items() if key != "verification"}


def _identity(machine, plugin, label):
    """Every name in `plugin`'s installed folder with its inode and when it was last written: the same text is the
    same folder and the same files, none of them replaced or written."""
    folder = f"{UDECK_HOME}/plugins/{plugin}"
    said = machine.ssh.ask(f"cd {folder} && find . -exec /usr/bin/stat -f '%i %Fm %N' {{}} + | LC_ALL=C sort",
                           f"reading the inodes of {folder} {label}")
    if said.returncode != 0 or not said.stdout.strip():
        raise CheckFailed(f"{folder} could not be read {label} — is it gone? {said.stderr.strip()!r}")
    return said.stdout


def _the_card_header_says_nothing(scene, plugin, label):
    """The panel opened, and `plugin`'s card, drawn, with no **Unverified** in its header."""
    machine = scene.machine
    _open_the_panel(machine, f"opening the panel: {label}")
    mark = f"card.{plugin}.unverified"
    dump, texts = _wait_for_the_card(machine, lambda found, texts: mark not in found and RUNS in texts, CARD_SECONDS)
    machine.screenshot(scene.check_dir, f"{plugin}'s card header: {label}")
    _keep(scene.check_dir, f"card-header-{label.replace(' ', '-')}.txt", "\n".join(texts) + "\n\n" + dump)
    _put_the_panel_away(machine, label)
    said = ui.says(ui.element(dump, mark))
    expect(ui.element(dump, mark) is None, f"{plugin}'s card, {label}, says {said!r} in its header")
    expect(RUNS in texts, f"{plugin}'s card, {label}, was never drawn: the panel says {texts}")


def _place(scene, plugin, setting_value=False):
    """`plugin` on a tab of its own, written into `layout.json` while uDeck is not running, and uDeck started again."""
    machine = scene.machine
    app.quit_app(machine, "ending uDeck before placing a plugin")
    tab = str(uuid.uuid4()).upper()
    layout = {
        "version": 1,
        "columns": 12,
        "selectedTabID": tab,
        "tabs": [
            {
                "id": tab,
                "name": "Lab",
                "windows": [
                    {"id": str(uuid.uuid4()).upper(), "pluginID": plugin, "column": 0, "row": 0, "width": 6, "height": 6}
                ],
            }
        ],
    }
    _write(machine, LAYOUT, layout, f"placing {plugin} on an empty tab")
    if setting_value:
        _write(machine, PLUGIN_SETTINGS, {"version": 1, "values": {plugin: {"lab": "a value"}}, "disabled": []},
               f"leaving a setting value for {plugin}")  # fmt: skip
    app.launch(machine)


def _write(machine, path, value, step):
    text = json.dumps(value, indent=1)
    machine.ssh.run(f"printf %s {shlex.quote(text)} > {path}.new && mv {path}.new {path}", step)


def _open_the_panel(machine, step):
    panel.park_in_the_middle(machine)
    panel.press_the_chord(machine, config.HOTKEY_KEY_CODE, step)


def _allow_and_read_the_card(scene, plugin, label, version=None):
    """The panel opened, the plugin allowed on its card, and the card read once it has run — as `version`, if given.

    Every plugin placed here asks for something — the fixture declares
    `exec: sysctl` — and has not been allowed at this version, so a card that
    does not ask is uDeck's failure: it runs a plugin nobody allowed, or it
    cannot run it at all. What the panel says instead is quoted, which tells the
    two apart. The panel itself not opening is the lab's, and the hotkey that
    opens it has checks of its own (`panel.the-hotkey`).
    """
    machine = scene.machine
    _open_the_panel(machine, f"opening the panel: {label}")
    identifier = f"consent.{plugin}.allow"
    try:
        allow = ui.wait_for(machine, identifier, f"waiting for {plugin} to ask: {label}", ui.PANEL)
    except NotThere as error:
        machine.screenshot(scene.check_dir, f"{plugin} did not ask: {label}")
        texts = _panel_texts(machine, f"reading the panel: {label}")
        raise CheckFailed(
            f"{plugin}, {label}, did not ask for consent on its card; the panel says {texts} ({error.reason})"
        ) from None
    machine.screenshot(scene.check_dir, f"{plugin} asks: {label}")
    machine.click(*allow.middle, f"allowing {plugin}: {label}")
    # A card that has run already says how many runs it has made — and after an
    # update it still shows the last run of the version before until the new
    # one has run (run 38213314297, permissions-change-only-offers: 1.0.0's rows
    # read 0.2 s after Allow on 1.2.0). Read through System Events the read
    # itself took long enough to hide that; read in a tenth of a second it does
    # not, so a caller that asks about a version waits for that version's card.
    card = _read_the_card(
        scene, plugin, label,
        lambda card: RUNS in card and card[RUNS] not in ("", "unknown") and (version is None or card.get(VERSION_ROW) == version),
        "it had run" if version is None else f"it had run as {version}",
    )  # fmt: skip
    _put_the_panel_away(machine, label)
    return card


def _the_card_without_asking(scene, plugin, version, label):
    """The panel opened, and `plugin`'s card read once it shows `version` — a consent asked for instead is uDeck's failure.

    For a copy whose permission decision was carried to it (`GrantCarry`): it
    asks for exactly what the copy before it asked for, and the operator
    already answered that.
    """
    machine = scene.machine
    _open_the_panel(machine, f"opening the panel: {label}")
    consent = f"consent.{plugin}.allow"

    def card_of(texts):
        return {texts[i]: texts[i + 1] for i in range(len(texts) - 1) if texts[i] in (RUNS, VERSION_ROW, "up")}

    def ready(found, texts):
        card = card_of(texts)
        return consent in found or (card.get(VERSION_ROW) == version and card.get(RUNS) not in (None, "", "unknown"))

    dump, texts = _wait_for_the_card(machine, ready, CARD_SECONDS)
    machine.screenshot(scene.check_dir, f"{plugin}'s card: {label}")
    _keep(scene.check_dir, f"card-{label.replace(' ', '-')}.txt", "\n".join(texts))
    asked = ui.element(dump, consent) is not None
    _put_the_panel_away(machine, label)
    expect(not asked, f"{plugin} {version}, {label}, asks for consent on its card although it asks for what it asked before: {texts}")
    card = card_of(texts)
    if card.get(VERSION_ROW) != version or card.get(RUNS) in (None, "", "unknown"):
        raise CheckFailed(f"{plugin}'s card {label} never said it had run as {version}: the panel says {texts}")
    return card


def _expect_the_decision_for(machine, plugin, version, label):
    """`grants.json`'s decision for `plugin` is for `version`: the decision, as it is there."""
    grant = ((_read_json(machine, GRANTS) or {}).get("byPlugin") or {}).get(plugin) or {}
    expect(grant.get("decidedForVersion") == version,
           f"{label}, {GRANTS} holds {plugin}'s decision for {grant.get('decidedForVersion')!r}, not {version}: {grant!r}")  # fmt: skip
    return grant


# The catalogue's state file, and what makes it look `argv[2]` days old: its last
# read, and its last attempt, moved back by that much, in the ISO 8601 uDeck writes
# (`JSONFileStore`), written beside it for a `mv` over it. Run by the guest's own
# Python, which the fake already runs on.
CATALOGUE_STATE = f"{UDECK_HOME}/catalogue/official/state.json"
AGE_THE_CATALOGUE = """\
import json, sys, time
path = sys.argv[1]
with open(path) as file:
    state = json.load(file)
then = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() - float(sys.argv[2]) * 86400))
state["lastSuccess"] = state["lastAttempt"] = then
with open(path + ".new", "w") as file:
    json.dump(state, file, indent=2)
print(then)
"""


def _age_the_catalogue(machine, days):
    """The catalogue's `state.json` made `days` old, as a Mac that was off for them leaves it — uDeck not running."""
    state = CATALOGUE_STATE
    said = machine.ssh.run(f"/usr/bin/python3 -c {shlex.quote(AGE_THE_CATALOGUE)} {state} {days} && mv {state}.new {state}",
                           f"making the catalogue {days} days old")  # fmt: skip
    if not said.stdout.strip():
        raise LabError(f"making the catalogue {days} days old", f"{state} was not rewritten: {said.stderr.strip()!r}")


def _left_alone(scene, before):
    """uDeck's requests from `before` on, listened to for `LEFT_ALONE_SECONDS` — long enough for an update by itself to begin."""
    machine = scene.machine
    until = machine.clock() + LEFT_ALONE_SECONDS
    while machine.clock() < until:
        machine.sleep(min(2, max(0.5, until - machine.clock())))
    return _since(scene, before, "listening for an update by itself")


def _files_fetched(heard, plugin):
    """The requests for `plugin`'s files other than its manifest — what a download of it fetches, and a read of the catalogue never does."""
    prefix = f"plugins/{plugin}/"
    return [r for r in heard if r.raw_file() and r.raw_file()[1].startswith(prefix)
            and r.raw_file()[1] not in (f"{prefix}manifest.json", f"{prefix}manifest.ru.json")]  # fmt: skip


def _switch(machine, identifier, on, step, window=ui.SETTINGS_WINDOW):
    """A switch in Settings set `on` by a click, and read back — one uDeck does not offer is uDeck's failure."""
    wanted = "1" if on else "0"
    switch = ui.element(_read_the_screen(machine, step, window), identifier)
    if switch is None:
        raise CheckFailed(f"{step}: Settings → Plugins has no {identifier}")
    if switch.value == wanted:
        return
    machine.click(*switch.middle, step)
    now = _wait_until(machine, identifier, lambda said: said == wanted, config.UI_CHANGE_SECONDS, window)
    if now != wanted:
        raise LabError(step, f"the lab clicked {switch} and it reads {now!r}")


def _put_the_panel_away(machine, label):
    """The panel closed by the shortcut that opened it, so that it covers nothing the lab clicks next.

    Left open, it lies over the top of the settings window, and a click on the
    sidebar's Plugins row lands on the panel instead — measured on 2026-09-29
    (.build/e2e/20260928-224559Z, plugins.update-keeps-the-window: three clicks,
    General still up, the panel over it in the last screenshot).
    """
    panel.park_in_the_middle(machine)
    panel.press_the_chord(machine, config.HOTKEY_KEY_CODE, f"putting the panel away: {label}")
    machine.sleep(config.SETTLE_SECONDS)


def _panel_texts(machine, step):
    return ui.static_texts(machine, step, ui.PANEL)


def _once_it_stands_still(machine, dump, texts, identifier, deadline):
    """The panel read again, half a second apart, until `identifier` stands where it stood.

    `ui._settled`'s rule, for a reading of the whole card rather than of one
    control: the dump and the texts that come back are one reading, taken with
    the control where the one before had it. Unlike `ui._settled` it does not
    take a card still moving at the deadline where it was last: the checks click
    Allow and Decline where this read them, and a click that misses becomes a
    sentence about uDeck ("Decline … left it switched on"). That is the lab not
    knowing where the card is, so "could not check".
    """

    def place(reading):
        found = ui.element(reading, identifier)
        return None if found is None else (found.x, found.y, found.width, found.height)

    while machine.clock() < deadline:
        machine.sleep(ui.SETTLED_SECONDS)
        again = ui.identified(machine, "reading the panel again", ui.PANEL, depth=ui.MAX_DEPTH)
        again_texts = _panel_texts(machine, "reading the panel's texts again")
        if place(again) is not None and place(again) == place(dump):
            return again, again_texts
        dump, texts = again, again_texts
    raise LabError(
        f"waiting for {identifier} to stand still",
        f"the card was still moving when the time for it ran out — {identifier} last at {place(dump)} — so "
        "where Allow and Decline are, which the check clicks, is not known",
    )


def _read_the_card(scene, plugin, label, ready, waited_for="it had run"):
    """The card's rows as label → value, once `ready` says they are there, read out of the panel.

    `waited_for` is what `ready` waits for, in the words the failure says it never said.
    """
    machine = scene.machine
    deadline = machine.clock() + CARD_SECONDS
    card = {}
    while True:
        try:
            texts = _panel_texts(machine, f"reading {plugin}'s card: {label}")
        except LabError:
            _open_the_panel(machine, f"opening the panel again: {label}")
            texts = _panel_texts(machine, f"reading {plugin}'s card: {label}")
        card = {texts[i]: texts[i + 1] for i in range(len(texts) - 1) if texts[i] in (RUNS, VERSION_ROW, "up")}
        if ready(card) or machine.clock() >= deadline:
            break
        machine.sleep(1)
    machine.screenshot(scene.check_dir, f"{plugin}'s card: {label}")
    try:
        (scene.check_dir / f"card-{label.replace(' ', '-')}.txt").write_text("\n".join(texts))
    except OSError:
        pass
    if not ready(card):
        raise CheckFailed(f"{plugin}'s card {label} never said {waited_for}: the panel says {texts}")
    return card


def _linked_manifest(run, interval=2):
    """The manifest of the lab's linked plugin, running `run` every `interval` seconds. It asks for `exec: sysctl`, as the fixture does, so that its card asks for consent."""
    return _manifest(LINKED_CARD, run, interval)


def _manifest(plugin, run, interval=2):
    """The manifest of a plugin of the lab's own, `plugin`, running `run` every `interval` seconds, asking for `exec: sysctl`."""
    return json.dumps({
        "id": plugin, "name": plugin.replace("-", " ").capitalize(), "version": "1.0.0", "api": 1, "kind": "poll",
        "run": [run], "interval": interval, "timeout": 1, "permissions": {"exec": ["sysctl"]},
    }, indent=1)  # fmt: skip


def _runs_counted(machine, step):
    """How many times the linked plugin has run, as it counts them in uDeck's cache of it (`_card_script`)."""
    said = machine.ssh.ask(f"cat {UDECK_HOME}/cache/{LINKED_CARD}/runs", f"reading the linked plugin's count of its runs {step}")
    try:
        return int(said.stdout.strip())
    except ValueError:
        raise CheckFailed(f"the linked plugin's count of its runs {step} is {said.stdout.strip()!r}: {said.stderr.strip()!r}") from None


def _card_script(version, stderr=None, ttl=None, fail_when=None, says=None):
    """A producer whose card says, like the fixture's, how many times it ran — counted in its cache, uDeck's — and `version`.

    `stderr` is a line it says on standard error every run; `ttl`, how long its
    card lasts; `fail_when`, a file whose presence in its folder makes it fail
    instead — `says` on standard error, and exit 3.
    """
    failing = (
        f'if [ -f "$UDECK_PLUGIN_DIR/{fail_when}" ]; then echo {shlex.quote(says or "failing")} >&2; exit 3; fi\n'
        if fail_when else ""
    )
    saying = f"echo {shlex.quote(stderr)} >&2\n" if stderr else ""
    lasting = f", \"ttl\": {ttl}" if ttl else ""
    return (
        "#!/bin/sh\n"
        + failing
        + 'count=$(( $(cat "$UDECK_CACHE_DIR/runs" 2>/dev/null || echo 0) + 1 ))\n'
        'echo "$count" > "$UDECK_CACHE_DIR/runs"\n'
        + saying
        + f"printf '{{\"rows\": [{{\"kv\": [\"{RUNS}\", \"%s\"]}}, {{\"kv\": [\"{VERSION_ROW}\", \"{version}\"]}}]{lasting}}}' \"$count\"\n"
    )


def _a_working_copy(machine):
    """The lab's plugin in `WORK`, with what a working copy holds beside it: the `.env`'s token."""
    step = "making a working copy outside ~/.udeck"
    token = f"TOKEN={uuid.uuid4().hex}"
    folder = f"{WORK}/{LINKED_CARD}"
    machine.ssh.run(
        f"rm -rf {WORK} && mkdir -p {folder}/.git {folder}/cache/{LINKED_CARD} && "
        f"printf 'ref: refs/heads/main\\n' > {folder}/.git/HEAD && "
        f"printf '%s\\n' {token} > {folder}/.env && "
        f"printf '{{\"version\": 1, \"plugins\": {{}}}}' > {folder}/installed.json && "
        f"printf 'kept' > {folder}/cache/{LINKED_CARD}/state && "
        f"ln -s run.sh {folder}/latest",
        step,
    )
    _write_into_the_working_copy(machine, "manifest.json", _linked_manifest("./run.sh"))
    _write_into_the_working_copy(machine, "run.sh", _card_script("first"), executable=True)
    return token


def _write_into_the_working_copy(machine, name, text, executable=False):
    """A file of the working copy written whole, as an editor saves one: beside it, then moved over it."""
    path = f"{WORK}/{LINKED_CARD}/{name}"
    mode = f" && chmod 755 {path}.new" if executable else ""
    machine.ssh.run(f"printf %s {shlex.quote(text)} > {path}.new{mode} && mv {path}.new {path}", f"writing {name} in the working copy")


def _fingerprint(machine, step, folder=f"{WORK}/{LINKED_CARD}"):
    """Every name in the working copy, what each link says, and every file's hash: the same text is the same folder."""
    said = machine.ssh.ask(
        f"cd {folder} && find . -print | LC_ALL=C sort && find . -type l -exec readlink {{}} \\; && "
        "find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort",
        f"reading the working copy {step}",
    )
    if said.returncode != 0 or not said.stdout.strip():
        raise CheckFailed(f"the working copy {step} could not be read — is it gone? {said.stderr.strip()!r}")
    return said.stdout


def _windows_of(layout, plugin):
    """Every window of `plugin` in a layout, with the tab it is on."""
    found = []
    for tab in (layout or {}).get("tabs") or []:
        for window in tab.get("windows") or []:
            if window.get("pluginID") == plugin:
                found.append({"tab": tab.get("id"), **window})
    return found


def _the_window(machine, plugin, step):
    windows = _windows_of(_read_json(machine, LAYOUT, step), plugin)
    return windows[0] if len(windows) == 1 else windows


def _a_plugin_folder(machine, folder, manifest, scripts):
    """A plugin folder of the lab's own at `folder`, made anew: its manifest, and each script executable."""
    machine.ssh.run(f"rm -rf {folder} && mkdir -p {folder}", f"making {folder}")
    _write_file(machine, f"{folder}/manifest.json", manifest)
    for name, text in scripts.items():
        _write_file(machine, f"{folder}/{name}", text, executable=True)


def _write_file(machine, path, text, executable=False):
    """A file written whole, as an editor saves one: beside it, then moved over it."""
    mode = f" && chmod 755 {path}.new" if executable else ""
    machine.ssh.run(f"printf %s {shlex.quote(text)} > {path}.new{mode} && mv {path}.new {path}", f"writing {path}")


def _link_by_hand(machine, folder, plugin):
    """`folder` linked into the plugins folder as `plugin`, the way `udeck-plugin link` makes the link."""
    machine.ssh.run(f"mkdir -p {UDECK_HOME}/plugins && ln -s \"$(cd {folder} && pwd -P)\" {UDECK_HOME}/plugins/{plugin}",
                    f"linking {folder} into uDeck by hand")


def _guest_path(machine, folder, step):
    """`folder` as an absolute path in the guest, every link on the way resolved — what the panel is given."""
    said = machine.ssh.run(f"cd {folder} && pwd -P", step).stdout.strip()
    if not said.startswith("/"):
        raise LabError(step, f"{folder} is not a folder in the guest: {said!r}")
    return said


def _choose_through(scene, button, folder, label, window=ui.SETTINGS_WINDOW):
    """`button` pressed, and `folder` chosen in the folder panel it opens: the path chosen, as the guest spells it."""
    machine = scene.machine
    path = _guest_path(machine, folder, f"finding {folder}: {label}")
    _press(machine, button, f"pressing {button}: {label}", window)
    machine.sleep(config.SETTLE_SECONDS)
    machine.screenshot(scene.check_dir, f"the folder panel: {label}")
    try:
        (scene.check_dir / f"windows-{label.replace(' ', '-')}.txt").write_text("\n".join(ui.windows(machine, "reading uDeck's windows")))
    except (OSError, LabError):
        pass
    ui.choose_folder(machine, path, f"choosing {path} in the folder panel: {label}")
    machine.sleep(config.SETTLE_SECONDS)
    return path


def _link_through_settings(scene, folder, label, window=ui.SETTINGS_WINDOW):
    """**Link a folder…** on `folder`: the path chosen."""
    return _choose_through(scene, "plugins.linkFolder", folder, label, window)


def _add_a_folder(scene, folder, label):
    """**＋ Add a folder…** under Where to look for commands, on `folder`: the path chosen."""
    return _choose_through(scene, "searchPath.add", folder, label)


def _link_leads(machine, plugin, path=None, resolve=True):
    """Where the link `plugins/<plugin>` — or `path` — leads, as it says it; None when it is not a link."""
    at = path or f"{UDECK_HOME}/plugins/{plugin}"
    said = machine.ssh.ask(f"test -L {at} && readlink {at}", f"reading the link {at}")
    return said.stdout.strip() if said.returncode == 0 and said.stdout.strip() else None


def _installed_tree(machine):
    """The installed `uptime` as its files and their hashes, or None when it is not a folder."""
    folder = f"{UDECK_HOME}/plugins/{UPTIME}"
    if machine.ssh.ask(f"test -d {folder} && ! test -L {folder}", "looking at the installed uptime").returncode != 0:
        return None
    return _fingerprint(machine, "reading the installed uptime", folder=folder)


def _the_cards_ask_in_russian(dump, texts, official):
    """Each of the two copies' cards asks, in Russian: **Не проверен** in its header, where its code comes from, and
    asks-nothing's question — read card by card, as the walks of every run so far hand them over (Tart
    20261016-205217Z, runs 38966347071 and 38970717376), so that one card asking does not stand for both."""
    found = {row.identifier: row for row in ui.controls(dump) if row.identifier}
    wanted = RU_NOBODY_VERIFIED.format(number=PULL, repository=official)
    for plugin in (UPTIME, ASKS_NOTHING):
        expect(f"consent.{plugin}.allow" in found, f"{plugin}'s card in Russian does not ask: it shows {sorted(found)}")
        header = ui.says(found.get(f"card.{plugin}.unverified"))
        expect(header == RU_UNVERIFIED, f"{plugin}'s card says {header!r} in its header in Russian, not {RU_UNVERIFIED!r}")
        source = ui.says(found.get(f"consent.{plugin}.source"))
        expect(wanted in source, f"{plugin}'s card says {source!r} in Russian of where its code comes from, not {wanted!r}")
    asks = RU_ASKS_NOTHING_UNVERIFIED.format(name=ASKS_NOTHING_NAME)
    expect(any(asks in t for t in texts), f"asks-nothing's card in Russian does not say {asks!r}: {texts}")


def _wait_for_the_card(machine, ready, seconds, expect_it=True):
    """The panel's identified walk and its texts once `ready(found, texts)` says so — or as they last were."""
    deadline = machine.clock() + seconds
    while True:
        try:
            dump = ui.identified(machine, "reading the panel", ui.PANEL, depth=ui.MAX_DEPTH)
            texts = _panel_texts(machine, "reading the panel's texts")
        except LabError:
            _open_the_panel(machine, "opening the panel again")
            dump = ui.identified(machine, "reading the panel", ui.PANEL, depth=ui.MAX_DEPTH)
            texts = _panel_texts(machine, "reading the panel's texts")
        found = {row.identifier: row for row in ui.controls(dump) if row.identifier}
        if ready(found, texts) or machine.clock() >= deadline:
            return dump, texts
        machine.sleep(1)


def _identified(dump, identifier):
    return ui.element(dump, identifier) is not None


def _guest_time_after(machine, command, step):
    """The guest's clock, to the millisecond, read right after `command` ran there."""
    said = machine.ssh.run(f"{command} >/dev/null && /usr/bin/python3 -c 'import time; print(\"%.3f\" % time.time())'", step)
    return float(said.stdout.strip())


def _mtime_of(machine, path):
    """When `path` in the guest was last written, by the guest's clock, to the millisecond."""
    return float(machine.ssh.run(f"/usr/bin/stat -f %Fm {path}", f"reading when {path} was written").stdout.strip())


def _keep(check_dir, name, text):
    try:
        (check_dir / name).write_text(text)
    except OSError:
        pass


def _log_entries(machine, log):
    """The entries of a run log: its lines that are not a run's stderr under one."""
    text = machine.ssh.ask(f"cat {log} 2>/dev/null || true", "reading the run log").stdout
    return [line for line in text.splitlines() if line and not line.startswith("  ")]


FEED_PLUGIN = "feedlab"
FEED_TRIGGER = "~/.udeck-feedlab/shorter"
# Touched, the lab's feed plugin sends a feed of no entries, as Agents does for a new chat.
FEED_EMPTY = "~/.udeck-feedlab/empty"
# The age of its card, in seconds, at which the lab's feed plugin exits 0; how many times
# it has started and sent its card; and its word that it is exiting.
FEED_EXIT = "~/.udeck-feedlab/exit"
FEED_RUNS = "~/.udeck-feedlab/runs"
FEED_EXITED = "~/.udeck-feedlab/exited"
# A card's life here, not uDeck's 60 s: a resident that is not running ages its card by
# it — stale past it, not shown at all past three of it (`silentTTLMultiplier`).
FEED_CARD_TTL = 4
# The entry above the newest: the newest, a tool's, reads as its name alone in the
# accessibility tree (run 46671558515: «Bash NEWEST-ENTRY» on the screen, not in the tree).
FEED_NEWEST = "Entry 299:"
FEED_SCRIPT = r'''#!/usr/bin/env python3
"""The lab's stand-in for a resident plugin with a long feed: 300 entries, then — once the
check touches ~/.udeck-feedlab/shorter, or once it is started again — the newest 60 alone, as
Agents started again sends them: the newest entry, a tool's, keeps its id; the user's and the
assistant's get new ones. Once ~/.udeck-feedlab/empty is touched, a feed of none, as Agents sends
for a new chat. Once ~/.udeck-feedlab/exit holds a number of seconds, it exits 0 when
its card is that old, saying so in ~/.udeck-feedlab/exited; ~/.udeck-feedlab/runs counts the
runs that have sent their card."""
import json, os, select, sys, time, uuid

STATE = os.path.expanduser("~/.udeck-feedlab")
TRIGGER, EXIT, RUNS, EXITED, EMPTY = (os.path.join(STATE, name) for name in ("shorter", "exit", "runs", "exited", "empty"))
TOTAL, SHORT = 300, 60


def entry(i, fresh):
    # Tools two in a row (drawn as one group), answers of one to eight lines
    # with a list or a code block, as a conversation of Agents has them.
    role = ("tool", "tool", "user", "assistant", "tool", "assistant")[i % 6]
    if role == "tool":
        text = "Bash  NEWEST-ENTRY" if i == TOTAL else "Bash  echo %d" % i
        return {"id": "tool-%d" % i, "role": "tool", "text": text, "detail": "%d\n" % i}
    words = "Entry %d: a few words that wrap over more than one line in a card of the panel. " % i
    text = words * (1 + i % 4)
    if i % 12 == 3:
        text += "\n\n- one\n- two\n- three\n\n```\nlet entry = %d\n```" % i
    return {"id": ("%s-%d" % (uuid.uuid4().hex[:8], i)) if fresh else "e-%d" % i, "role": role, "text": text}


def say(short, empty=False):
    first = TOTAL - SHORT + 1 if short else 1
    feed = [] if empty else [entry(i, short) for i in range(first, TOTAL + 1)]
    if short and feed:
        feed[0]["before"] = first - 1
    sys.stdout.write(json.dumps({"card": {"title": "Feed lab", "rows": [{"feed": feed}]}}) + "\n")
    sys.stdout.flush()
    return time.monotonic()


def runs():
    try:
        return int(open(RUNS).read())
    except (OSError, ValueError):
        return 0


started = runs() + 1
short = started > 1 or os.path.exists(TRIGGER)
empty = os.path.exists(EMPTY)
said = say(short, empty)
open(RUNS, "w").write(str(started))
while True:
    ready, _, _ = select.select([sys.stdin], [], [], 0.2)
    if ready:
        line = sys.stdin.readline()
        if not line:
            break
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event.get("event") == "hello":
            said = say(short, empty)
    elif not empty and os.path.exists(EMPTY):
        empty = True
        said = say(short, empty)
    elif not short and os.path.exists(TRIGGER):
        short = True
        said = say(short)
    elif os.path.exists(EXIT):
        try:
            age = float(open(EXIT).read())
        except (OSError, ValueError):
            continue
        if time.monotonic() - said >= age:
            os.remove(EXIT)
            open(EXITED, "w").write("%.1f" % (time.monotonic() - said))
            sys.exit(0)
'''


def check_a_feed_shrunk_behind_the_closed_panel_shows_its_newest(machine, check_dir, lab):
    """A feed that comes back shorter while the panel is closed shows its newest entry when the panel opens.

    12-01: the panel was out at 14:53 and next at 15:03; Agents was started
    again at 14:56:33, in between, and sent the 60 newest entries of a chat
    the card had shown 498 of. With the panel open the scroll view keeps
    inside what it holds (lab run 46677608532, its check left on a branch);
    here the feed shrinks — 300 entries of many heights, tools in groups, to
    the newest 60, the user's and the assistant's under new ids, the newest
    the same — in a panel put away, and the entry above the newest is to be
    shown once it is out again. It was, on 0.9.39 too (run 46696935587): the
    black feed's cause is not known, and a feed past its end with the person
    at its newest is now put back there and said in the log («feed scrolled
    past its end»).
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        _the_long_feed(machine, check_dir, lab)
        _put_the_panel_away(machine, "before the feed comes back shorter")
        machine.ssh.run(f"touch {FEED_TRIGGER}", "the plugin sending its newest 60 entries alone, the panel away")
        machine.sleep(4)
        _open_the_panel(machine, "opening the panel on the shorter feed")
        machine.sleep(3)
        machine.screenshot(check_dir, "2 the shorter feed, the panel out again")
        short = _the_newest_entry(machine, lab, "the shorter feed, the panel out again", seconds=2)
        _what_the_feed_said(machine, lab)
        expect(short is not None and short.shown,
               f"the feed, 60 entries now with the same newest behind the closed panel, does not show its newest entry: {short}")
    finally:
        scene.close()


def check_a_feed_shows_its_newest_when_its_plugin_starts_again_behind_the_closed_panel(machine, check_dir, lab):
    """A resident plugin started again while the panel is closed shows its feed at the newest entry when the panel opens — its card kept, and gone.

    As `plugins.a-feed-shrunk-behind-the-closed-panel-shows-its-newest`, but
    the feed comes back shorter as it did on 12-01: from a run started again.
    The lab's plugin, its feed of many heights, exits 0 with the panel put
    away once its card is 1 s old — the card stays as it was — and, the
    second time, 16 s old with a card's life of 4 s, so that the card is not
    shown and the feed drawn on the next one is a new one, made behind the
    closed panel. Each time the entry above the newest is to be shown once
    the panel is out again.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        step = "giving a card a life of 4 s while its plugin is not running"
        machine.ssh.run(f"mkdir -p {UDECK_HOME}", step)
        settings = _read_json(machine, SETTINGS) or {}
        _write(machine, SETTINGS, {**settings, "defaultCardTTL": FEED_CARD_TTL, "silentTTLMultiplier": 3}, step)
        _the_long_feed(machine, check_dir, lab)
        missing = []
        for shot, (age, its_card) in enumerate(((1, "as it was"), (FEED_CARD_TTL * 3 + 4, "not shown")), start=2):
            label = f"started again behind the closed panel, its card {its_card} after {age} s"
            step = f"the plugin exiting once its card is {age} s old, the panel away"
            _put_the_panel_away(machine, step)
            runs = _feed_runs(machine)
            machine.ssh.run(f"rm -f {FEED_EXITED} && printf %s {age} > {FEED_EXIT}", step)
            deadline = time.monotonic() + age + 20
            while _feed_runs(machine) <= runs:
                if time.monotonic() > deadline:
                    raise LabError(step, f"uDeck did not start the lab's feed plugin again within {age + 20} s")
                machine.sleep(0.5)
            machine.sleep(4)
            _open_the_panel(machine, f"opening the panel: {label}")
            machine.sleep(3)
            machine.screenshot(check_dir, f"{shot} {label}")
            entry = _the_newest_entry(machine, lab, label, seconds=2)
            if entry is None or not entry.shown:
                missing.append(f"{label}: {entry}")
        _what_the_feed_said(machine, lab)
        expect(not missing, "the feed does not show its newest entry once its plugin is " + "; ".join(missing))
    finally:
        scene.close()


# What a feed says that uDeck keeps in its own `feed.log` as well (#2): the
# system's log keeps a day or less on a busy Mac.
FEED_KEPT = ("feed grew shorter", "feed scrolled past its end", "feed still past its end", "feed drawn empty")


def _what_the_feed_said(machine, lab):
    """uDeck's feed log of the last two minutes, in the report: not in the lab's window on the log (`panel.SUBSYSTEM`'s categories), and what tells a feed that grew much shorter or stood past its end. Each such line is in `~/.udeck/feed.log` too, which outlives the system's log."""
    said = machine.ssh.ask(
        "/usr/bin/log show --last 2m --style compact "
        f"--predicate {shlex.quote(f'subsystem == "{panel.SUBSYSTEM}" AND category == "feed"')} 2>/dev/null | tail -n 12",
        "reading what the feed said in uDeck's log").stdout
    lines = _feed_said(said)
    lab.note(f"   the feed's log: {lines or 'nothing'}")
    kept = machine.ssh.ask(f"tail -n 40 {UDECK_HOME}/feed.log 2>/dev/null || true", "reading the feed log uDeck keeps itself").stdout
    lab.note(f"   ~/.udeck/feed.log: {kept.splitlines()[-6:] or 'nothing'}")
    missing = [line for line in lines if line.startswith(FEED_KEPT) and line not in kept]
    expect(not missing, f"what the feed said is not kept in ~/.udeck/feed.log: {missing}")
    return lines, kept


def _feed_said(log):
    """What the feed said, in its own words, from `log show --style compact` lines: what follows the category — `… uDeck[pid:tid] [place.unicorns.udeck:feed] feed grew shorter …`."""
    return [line.split(":feed] ", 1)[1] for line in log.splitlines() if ":feed] " in line]


# A line of `~/.udeck/feed.log`: the moment to the millisecond with its zone, uDeck's version, the words.
FEED_LOG_LINE = re.compile(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}(Z|[+-]\d\d:\d\d) \d+\.\d+\.\d+ (?P<said>.+)$")


def check_a_feed_grown_much_shorter_is_kept_in_the_feed_log(machine, check_dir, lab):
    """What a feed says of growing much shorter is kept in `~/.udeck/feed.log`, as well as in the system's log.

    12-05: the system's log on the operator's Mac went back less than a day,
    and the black feed of 12-01 was looked into the day after — the numbers it
    left were gone (#2). The lab's plugin, its 300 entries shown at the newest
    with the panel out, sends a feed of none, as Agents does for a new chat:
    uDeck's log says the feed grew much shorter — on the operator's Mac six
    times that day, «… 0 entries, 17 pt tall …» — and the same words are to be
    the last line of that kind in the file, after the moment and the version.
    """
    scene = _prepare(machine, check_dir, lab, main="c1", launch=False)
    try:
        _the_long_feed(machine, check_dir, lab)
        machine.ssh.run(f"touch {FEED_EMPTY}", "the plugin sending a feed of no entries, the panel out")
        machine.sleep(3)
        machine.screenshot(check_dir, "2 the feed of none")
        lines, kept = _what_the_feed_said(machine, lab)
        shorter = [line for line in lines if line.startswith("feed grew shorter")]
        expect(bool(shorter), f"uDeck's log does not say the feed grew much shorter once it had none: {lines or 'nothing'}")
        stamped = [FEED_LOG_LINE.match(line) for line in kept.splitlines()]
        said = [match["said"] for match in stamped if match and match["said"].startswith("feed grew shorter")]
        expect(bool(said) and said[-1] == shorter[-1],
               f"~/.udeck/feed.log does not end its lines of a feed grown shorter with the log's «{shorter[-1]}», "
               f"after the moment and the version: {kept.splitlines()[-6:] or 'nothing'}")
    finally:
        scene.close()


def _feed_runs(machine):
    text = machine.ssh.ask(f"cat {FEED_RUNS} 2>/dev/null || true", "reading how many times the feed plugin has run").stdout
    return int(text) if text.strip().isdigit() else 0


def _the_long_feed(machine, check_dir, lab):
    """The lab's feed plugin placed alone on a tab, uDeck launched, the panel open and its feed of 300 entries shown at its newest."""
    step = "placing the lab's feed plugin"
    folder = f"{UDECK_HOME}/plugins/{FEED_PLUGIN}"
    machine.ssh.run(f"rm -rf ~/.udeck-feedlab && mkdir -p {folder} ~/.udeck-feedlab", step)
    _write(machine, f"{folder}/manifest.json", {
        "id": FEED_PLUGIN, "name": "Feed lab", "version": "1.0.0", "api": 1, "kind": "resident",
        "description": "The lab's stand-in for a resident plugin with a long feed.", "author": "uDeck lab",
        "run": ["./feed.py"],
        "window": {"defaultWidth": 6, "defaultHeight": 10, "minWidth": 3, "minHeight": 4}}, step)
    script = base64.b64encode(FEED_SCRIPT.encode()).decode()
    machine.ssh.run(f"printf %s {script} | base64 -D > {folder}/feed.py && chmod +x {folder}/feed.py", step)
    tab = str(uuid.uuid4()).upper()
    _write(machine, LAYOUT, {"version": 1, "columns": 12, "selectedTabID": tab, "tabs": [{"id": tab, "name": "Feed", "windows": [
        {"id": str(uuid.uuid4()).upper(), "pluginID": FEED_PLUGIN, "column": 0, "row": 0, "width": 6, "height": 10}]}]}, step)
    app.launch(machine)
    machine.sleep(4)
    _open_the_panel(machine, "opening the panel")
    machine.sleep(2)
    try:
        allow = ui.wait_for(machine, f"consent.{FEED_PLUGIN}.allow", "waiting for the feed plugin to ask", ui.PANEL, seconds=20)
        machine.click(*allow.middle, "allowing the feed plugin")
    except NotThere:
        lab.note("   the feed plugin asked for nothing")
    long = _the_newest_entry(machine, lab, "the long feed", seconds=40)
    machine.screenshot(check_dir, "1 the long feed, at its newest")
    expect(long is not None and long.shown, f"the long feed does not show its newest entry: {long}")


def _the_newest_entry(machine, lab, label, seconds):
    """The feed's newest entry as the panel's accessibility tree has it — None while there is none — and what is shown."""
    deadline = time.monotonic() + seconds
    while True:
        found = ui.walk(machine, f"reading {label}", ui.PANEL)
        newest = [w for w in found if FEED_NEWEST in (w.title + w.value + w.description)]
        entries = [w for w in found if "Entry " in (w.title + w.value + w.description) and w.shown]
        tools = [f"{w.role} {w.title!r} {w.value!r} {w.description!r}" for w in found if "Bash" in (w.title + w.value + w.description)]
        if newest or time.monotonic() > deadline:
            lab.note(f"   {label}: tool rows in the tree: {tools[-2:]}")
            lab.note(f"   {label}: {len(entries)} entries shown; the newest {'shown' if any(w.shown for w in newest) else 'not shown' if newest else 'not in the tree'}"
                     + (f" at {newest[-1].frame}" if newest else ""))
            if not newest:
                return None
            entry = next((w for w in newest if w.shown), newest[-1])
            return entry
        machine.sleep(1)




_KEY = """
tell application "System Events" to tell process %(process)s
  set frontmost to true
  key code KEYCODE USING
end tell
return "pressed"
"""


def _key(machine, code, step, using=""):
    script = ui._applescript(_KEY, process=ui.PROCESS).replace("KEYCODE", str(code)).replace(
        "USING", (" using {" + using + "}") if using else "")
    ui.ask(machine, script, step)


from pathlib import Path as _Path  # noqa: E402
AGENTS_ROOT = _Path(__file__).resolve().parent.parent.parent / "Plugins" / "Agents"
# The models the real claude 2.1.33x answers initialize with (Tests/AgentsCoreTests/Fixtures/claude-session.jsonl).
CLAUDE_MODELS = json.loads('[{"value": "default", "resolvedModel": "claude-opus-5-5", "displayName": "Default (recommended)", "description": "Opus 5.5 \\u00b7 Best for everyday, complex tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsFastMode": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "opus", "resolvedModel": "claude-opus-5-5", "displayName": "Opus 5.5", "description": "For complex work and everyday tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsFastMode": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "fable", "resolvedModel": "claude-fable-5-2", "displayName": "Fable 5.2", "description": "For your toughest challenges", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsFastMode": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "sonnet", "resolvedModel": "claude-sonnet-5-5", "displayName": "Sonnet 5.5", "description": "Most efficient for simpler tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "haiku", "resolvedModel": "claude-haiku-5-5", "displayName": "Haiku 5.5", "description": "Fastest for quick answers", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "claude-fable-5-1", "resolvedModel": "claude-fable-5-1", "displayName": "Fable 5.1", "description": "Most capable for your hardest and longest-running tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "claude-haiku-4-5-20251001", "resolvedModel": "claude-haiku-4-5-20251001", "displayName": "Haiku 4.5", "description": "Fastest for quick answers", "supportsThinkingOff": true}, {"value": "claude-sonnet-5", "resolvedModel": "claude-sonnet-5", "displayName": "Sonnet 5", "description": "Efficient for routine tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": true}, {"value": "claude-opus-5", "resolvedModel": "claude-opus-5", "displayName": "Opus 5", "description": "Best for everyday, complex tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsFastMode": true, "supportsAutoMode": true, "supportsThinkingOff": true}, {"value": "claude-fable-5", "resolvedModel": "claude-fable-5", "displayName": "Fable 5", "description": "Most capable for your hardest and longest-running tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": false}, {"value": "claude-opus-4-8", "resolvedModel": "claude-opus-4-8", "displayName": "Opus 4.8", "description": "Best for everyday, complex tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsFastMode": true, "supportsAutoMode": true, "supportsThinkingOff": true}, {"value": "claude-opus-4-7", "resolvedModel": "claude-opus-4-7", "displayName": "Opus 4.7", "description": "Best for everyday, complex tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": true}, {"value": "claude-opus-4-6", "resolvedModel": "claude-opus-4-6", "displayName": "Opus 4.6", "description": "Best for everyday, complex tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": true}, {"value": "claude-sonnet-4-6", "resolvedModel": "claude-sonnet-4-6", "displayName": "Sonnet 4.6", "description": "Efficient for routine tasks", "supportsEffort": true, "supportedEffortLevels": ["low", "medium", "high", "max"], "supportsAdaptiveThinking": true, "supportsAutoMode": true, "supportsThinkingOff": true}]')




def _look(machine, check_dir, lab, name, dark, values, width=8, extra=None, height=11):
    """Agents with the stand-in CLI, uDeck dark or light, Agents' look settings `values`; one rich answer drawn."""
    _prepare(machine, check_dir, lab, main="c1", launch=False)
    root = shlex.quote(str(AGENTS_ROOT))
    machine.ssh.run(f"cd {root} && swift build -c release 2>&1 | tail -3", "building the Agents plugin", seconds=900)
    home = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip()
    fake, project = f"{home}/lab-chat/fake-claude.py", f"{home}/Workspace/udeck"
    machine.ssh.run(
        f"mkdir -p {UDECK_HOME}/plugins/agents {shlex.quote(project)} ~/lab-chat"
        f" && cp {root}/agents/manifest.json {root}/agents/manifest.ru.json {UDECK_HOME}/plugins/agents/ && cp {root}/.build/release/agents {UDECK_HOME}/plugins/agents/agents"
        f" && sed -i '' '/minUDeck/d' {UDECK_HOME}/plugins/agents/manifest.json"
        f" && cp {root}/Tests/fake-claude.py {shlex.quote(fake)} && printf '# Notes\\n' > {shlex.quote(project)}/notes.md",
        "installing the Agents plugin, the stand-in CLI and a project")
    _write(machine, SETTINGS, {"language": "ru", "theme": {"source": "manual", "manualIsDark": dark}, **(extra or {})}, "uDeck in Russian")
    _write(machine, PLUGIN_SETTINGS, {"version": 1, "disabled": [], "values": {"agents": {"claude": fake, "name_chats": False, **values}}},
           "Agents' look")
    tab = str(uuid.uuid4()).upper()
    _write(machine, LAYOUT, {"version": 1, "columns": 12, "selectedTabID": tab, "tabs": [{"id": tab, "name": "Работа", "windows": [
        {"id": str(uuid.uuid4()).upper(), "pluginID": "agents", "column": 0, "row": 0, "width": width, "height": height}]}]}, "placing Agents")
    app.launch(machine)
    machine.sleep(4)
    _open_the_panel(machine, "opening the panel")
    machine.sleep(2)
    allow = ui.wait_for(machine, "consent.agents.allow", "waiting for Agents to ask", ui.PANEL, seconds=20)
    machine.click(*allow.middle, "allowing Agents")
    new = ui.wait_for(machine, "row.button.new", "waiting for the card", ui.PANEL, seconds=40)
    machine.click(*new.middle, "＋")
    machine.sleep(1)
    option = ui.wait_for(machine, "row.button.new.new:claude", "a new Claude session", ui.PANEL, seconds=8)
    machine.click(*option.middle, "a new Claude session")
    machine.sleep(2)
    ui.choose_folder(machine, project, "the folder")
    machine.sleep(4)
    field = ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=30)
    machine.click(*field.middle, "the field")
    ui.type_text(machine, "[rich] what came out today?", "asking for a rich answer")
    ui.press_return(machine, "sending it")
    machine.sleep(6)
    machine.screenshot(check_dir, f"look {name}")





def _lines(machine, words, step):
    for index, word in enumerate(words):
        if index:
            _key(machine, 36, step + ": a new line", using="shift down")
        ui.type_text(machine, word, step)


def _field_top(machine, step):
    """The text's top and its scroll area's: one when the text fits the field."""
    found = ui.walk(machine, step, ui.PANEL)
    text = next((w for w in found if w.role == "AXTextArea" and w.identifier == "row.input.message" and w.frame), None)
    if text is None:
        raise LabError(step, "no field")
    areas = [w for w in found if w.role == "AXScrollArea" and w.frame and abs(w.frame[0] - text.frame[0]) < 1
             and w.frame[1] <= text.frame[1] + text.frame[3] and w.frame[1] + w.frame[3] >= text.frame[1]]
    area = min(areas, key=lambda w: w.frame[2] * w.frame[3]) if areas else None
    print(f"field top {step}: text {text.frame} area {area.frame if area else None}")
    return text.frame, area.frame if area else None


def _say(machine, text, wait):
    """A message sent in Agents' card, and uDeck still answering `wait` seconds later."""
    field = ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=20)
    machine.click(*field.middle, "the field")
    ui.type_text(machine, text, f"typing «{text}»")
    ui.press_return(machine, "sending it")
    machine.sleep(wait)
    try:
        return ui.walk(machine, f"the card after «{text}»", ui.PANEL)
    except LabError as error:
        raise CheckFailed(f"uDeck answers no more after «{text}» was sent: {str(error)[:200]}") from None


def check_agents_feed_with_an_ask(machine, check_dir, lab):
    """Three chats, each a rich answer, a short step and a turn that asks for a permission: uDeck answers after every message and shows the question (12-03: it hung in 22 of 26 such chats, its lazy feed measured again and again)."""
    _look(machine, check_dir, lab, "ask 0 a rich answer", True, {})
    project = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip() + "/Workspace/udeck"
    for chat in range(1, 4):
        if chat > 1:
            new = ui.wait_for(machine, "row.button.new", "＋", ui.PANEL, seconds=20)
            machine.click(*new.middle, "＋")
            machine.sleep(1)
            option = ui.wait_for(machine, "row.button.new.new:claude", "a new Claude session", ui.PANEL, seconds=8)
            machine.click(*option.middle, "a new Claude session")
            machine.sleep(2)
            ui.choose_folder(machine, project, "the folder")
            machine.sleep(3)
            _say(machine, "[rich] what came out today?", 5)
        _say(machine, "[busy 2] build it", 5)
        found = _say(machine, "Look at the folder", 6)
        machine.screenshot(check_dir, f"ask {chat} the question")
        expect(any(w.identifier.startswith("row.ask.allow:") for w in found), f"chat {chat}: no permission asked under the feed")


def check_agents_feed_follows(machine, check_dir, lab):
    """The feed keeps to its newest entry as an answer comes; scrolled up, what is read stays where it is while more comes; scrolled on, the first answer is reached; the person's own message takes it down again."""
    _look(machine, check_dir, lab, "follow 0 first answer", True, {})

    def shown(found, words):
        return next((w for w in found if words in (w.title + w.value + w.description) and w.shown and w.frame), None)

    found = _say(machine, "[long 14] one", 16)
    machine.screenshot(check_dir, "follow 1 a long answer")
    newest = shown(found, "Paragraph 14 of 14")
    expect(newest is not None, "the long answer's end is not shown: the feed did not follow it")
    _say(machine, "[busy 8] build it", 1)
    x, y = _middle(newest.frame)
    for _ in range(2):
        machine.scroll(x, y, 220, "the feed, up")
        machine.sleep(0.4)
    machine.sleep(1)
    found = ui.walk(machine, "the feed, scrolled up", ui.PANEL)
    read = next((w for w in found if "Paragraph " in w.value + w.title and w.shown and w.frame), None)
    machine.screenshot(check_dir, "follow 2 reading above")
    expect(read is not None and shown(found, "Paragraph 14 of 14") is None, "the feed was not scrolled up")
    machine.sleep(8)
    words = (read.value or read.title)[:22]
    later = shown(ui.walk(machine, "the feed, after more came", ui.PANEL), words)
    machine.screenshot(check_dir, "follow 3 after more came")
    expect(later is not None and abs(later.frame[1] - read.frame[1]) <= 2,
           f"what was read moved as more came: «{words}» at {read.frame}, then {later and later.frame}")
    # Earlier entries are drawn as they are scrolled to, up to the first.
    first = None
    for _ in range(14):
        machine.scroll(x, y, 400, "the feed, to its beginning")
        machine.sleep(0.5)
        first = shown(ui.walk(machine, "the feed, further up", ui.PANEL), "Live line")
        if first is not None:
            break
    machine.screenshot(check_dir, "follow 4 the beginning")
    expect(first is not None, "the feed's first answer is not reached by scrolling up")
    found = _say(machine, "[long 3] two", 5)
    machine.screenshot(check_dir, "follow 5 the person's own message")
    expect(shown(found, "Paragraph 3 of 3") is not None, "the person's own message did not take the feed down to the answer")


# A chat of 700 turns, each a command with 6 KB of output: more than is read as it is opened.
LONG_CHAT = """
import json, pathlib, uuid
home = pathlib.Path.home()
session = "0f0f0f0f-1111-4222-8333-444444444444"
folder = home / ".claude" / "projects" / "-lab-long"
folder.mkdir(parents=True, exist_ok=True)
def line(kind, content):
    return json.dumps({"type": kind, "sessionId": session, "cwd": str(home / "Workspace" / "udeck"), "entrypoint": "cli",
                       "message": {"role": kind, "content": content}, "timestamp": "2026-11-20T10:00:00Z"}) + "\\n"
with open(folder / (session + ".jsonl"), "w") as f:
    for n in range(700):
        f.write(line("user", "question %d of the long chat" % n))
        f.write(line("assistant", [{"type": "tool_use", "id": "t%d" % n, "name": "Bash", "input": {"command": "ls %d" % n}}]))
        f.write(line("user", [{"type": "tool_result", "tool_use_id": "t%d" % n, "content": "a line of output\\n" * 360}]))
        f.write(line("assistant", [{"type": "text", "text": "answer %d of the long chat, a sentence long enough to be read" % n}]))
"""


def check_agents_feed_whole_chat(machine, check_dir, lab):
    """A saved chat of 700 turns opened: scrolled up it comes page by page to its first message, what is read staying where it was; the button down brings the newest back."""
    _look(machine, check_dir, lab, "whole 0 first answer", True, {})
    script = base64.b64encode(LONG_CHAT.encode()).decode()
    app.quit_app(machine, "ending uDeck before the long chat is there")
    machine.ssh.run(f"printf %s {script} | base64 -D | python3 - && ls -la ~/.claude/projects/-lab-long | tail -1", "a long chat")
    app.launch(machine)
    machine.sleep(5)
    _open_the_panel(machine, "opening the panel")
    machine.sleep(2)
    menu = ui.wait_for(machine, "row.menu.session", "the chats' menu", ui.PANEL, seconds=20)
    machine.click(*menu.middle, "the chats' menu")
    machine.sleep(1)
    option = ui.wait_for(machine, "row.menu.session.h:0f0f0f0f-1111-4222-8333-444444444444", "the long chat", ui.PANEL, seconds=15)
    machine.click(*option.middle, "the long chat")
    machine.sleep(6)

    def questions(step):
        found = ui.walk(machine, step, ui.PANEL)
        numbers = sorted({int(m.group(1)) for w in found if w.shown for m in [re.search(r"(?:question|answer) (\d+) of the long chat", w.value + w.title)] if m})
        return numbers, found

    shown, found = questions("the long chat, opened")
    machine.screenshot(check_dir, "whole 1 opened")
    expect(bool(shown) and shown[-1] == 699, f"the long chat does not open at its newest: {shown[-5:]}")
    field = next(w for w in found if w.identifier == "row.input.message" and w.frame)
    x, y = int(field.frame[0] + 200), int(field.frame[1] - 150)
    began = machine.clock()
    reached = []
    for step in range(60):
        for _ in range(12):
            machine.scroll(x, y, 600, "the feed, up")
        machine.sleep(0.5)
        shown, _ = questions("the feed, further up")
        reached.append(shown[0] if shown else None)
        if shown and shown[0] == 0:
            break
    machine.screenshot(check_dir, "whole 2 the beginning")
    lab.note(f"   up to {reached[-1]} in {machine.clock() - began:.0f} s: {reached}")
    expect(reached[-1] == 0, f"the chat's first message is not reached: {reached}")
    # What is read stays put as more is drawn around it: the numbers shown go on without a gap.
    expect(shown == list(range(shown[0], shown[-1] + 1)), f"entries are missing or doubled at the beginning: {shown}")
    for _ in range(40):
        machine.scroll(x, y, -600, "the feed, down")
    machine.sleep(1)
    down, _ = questions("the feed, down again")
    machine.screenshot(check_dir, "whole 3 down again")
    expect(bool(down) and 0 < down[0] < 690, f"scrolled down from the beginning it shows {down}")
    button = ui.wait_for(machine, "feed.toNewest", "the button to the newest", ui.PANEL, seconds=5)
    machine.click(*button.middle, "to the newest")
    machine.sleep(2)
    last, _ = questions("the newest again")
    machine.screenshot(check_dir, "whole 4 the newest")
    expect(bool(last) and last[-1] == 699, f"the button does not bring the newest back: {last}")


def check_agents_field_after_send(machine, check_dir, lab):
    """The field at the operator's text size 13.5, dark, the chats' rail on: its first line whole — typed, sent and emptied, past its height, sent, typed again (0.9.40 scrolled it to the clip's zero, 14 points under the text's top: the first line hidden but for 2 points, 12-03)."""
    _look(machine, check_dir, lab, "field 0 first answer", True, {}, extra={"textSize": 13.5})
    field = ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=30)
    machine.click(*field.middle, "the field")
    machine.screenshot(check_dir, "field 1 empty")
    tops = []
    _lines(machine, ["[hang] one", "two", "three", "four", "five"], "five lines")
    machine.sleep(1)
    machine.screenshot(check_dir, "field 2 five lines")
    tops.append(("five lines", _field_top(machine, "five lines")))
    ui.press_return(machine, "sending them")
    machine.sleep(2)
    machine.screenshot(check_dir, "field 3 after sending five")
    tops.append(("after sending five", _field_top(machine, "after sending five")))
    _lines(machine, ["a%d" % i for i in range(1, 11)], "ten lines")
    machine.sleep(1)
    machine.screenshot(check_dir, "field 4 ten lines")
    ui.press_return(machine, "sending them")
    machine.sleep(2)
    machine.screenshot(check_dir, "field 5 after sending ten")
    tops.append(("after sending ten", _field_top(machine, "after sending ten")))
    _lines(machine, ["b1", "b2", "b3"], "three lines again")
    machine.sleep(1)
    machine.screenshot(check_dir, "field 6 three lines again")
    tops.append(("three lines again", _field_top(machine, "three lines again")))
    for _ in range(3):
        _key(machine, 51, "deleting a line's end")
    machine.sleep(1)
    machine.screenshot(check_dir, "field 7 two lines after deleting")
    tops.append(("two lines after deleting", _field_top(machine, "two lines after deleting")))
    wrong = [(step, text, area) for step, (text, area) in tops if area is None or abs(text[1] - area[1]) > 1]
    if wrong:
        raise CheckFailed(f"the field's first line: the text's top is not its field's: {wrong}")
    grown = dict(tops)["three lines again"]
    if grown[1] is None or grown[1][3] < 3 * 14:
        raise CheckFailed(f"the field's height: three lines in a field {grown[1]} tall")



# Says each connection made to it, and answers none of what it is asked for.
PAGE_LISTENER = """
import http.server, pathlib
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        with open(pathlib.Path.home() / "page-asked.txt", "a") as f: f.write(self.path + "\\n")
        self.send_error(404)
class S(http.server.ThreadingHTTPServer):
    request_queue_size = 64
    def get_request(self):
        with open(pathlib.Path.home() / "page-asked.txt", "a") as f: f.write("connected\\n")
        return super().get_request()
S(("127.0.0.1", 8799), H).serve_forever()
"""

PAGE = """<!doctype html><html><head><meta charset="utf-8"><title>%(title)s</title>
<link rel="preconnect" href="http://127.0.0.1:8799"><link rel="stylesheet" href="http://127.0.0.1:8799/far.css">
<style>body{font:20px system-ui;margin:0;color:#1c2a44;background:#f4f6f9}header{background:#1c2a44;height:60px}main{padding:30px}
.r{display:flex;gap:20px}.r div{flex:1;padding:24px;border-radius:10px;background:#d8e4ff;font-size:28px}</style></head>
<body><header></header><main><h1>%(title)s</h1><p>2 декабря · 7 изменений</p><div class="r"><div>4 нового</div>
<div style="background:#ffe0c2">2 исправлено</div><div style="background:#d6f0dc">995 тестов</div></div>
<img src="http://127.0.0.1:8799/far.png"></main></body></html>"""


# A page that tries to read what it must not and says what it got in its own title, which uDeck shows on its window: each
# way says it tried, so that silence is not taken for safety. Not to the lab's server: of nine requests at once that lost
# some in 8 windows of 30 on macOS 27, the page itself none (lab 47111048261).
PAGE_READS = """<!doctype html><html><head><meta charset="utf-8"><title>Reads</title><link rel="stylesheet" href="../none.css"></head>
<body><h1>Reads</h1><script>
const got = {}
const tell = (way, text) => { got[way] = String(text).slice(0, 20).replace(/\\s/g, '_'); document.title = 'R ' + Object.entries(got).map(e => e.join('=')).join(' ') }
const near = '../lab-secret'
fetch(near + '.txt').then(r => r.text()).then(t => tell('fetch', t), e => tell('fetch', e.name))
try { const x = new XMLHttpRequest(); x.open('GET', near + '.txt'); x.onload = () => tell('xhr', x.responseText); x.onerror = () => tell('xhr', 'error'); x.send() } catch (e) { tell('xhr', e.name) }
const f = document.createElement('iframe'); f.src = near + '.txt'
setTimeout(() => { try { tell('iframe', (f.contentDocument && f.contentDocument.body.innerText) || 'none') } catch (e) { tell('iframe', e.name) } }, 1500)
document.body.appendChild(f)
try { const w = new Worker(near + '.js'); w.onmessage = m => tell('worker', m.data); w.onerror = () => tell('worker', 'error') } catch (e) { tell('worker', e.name) }
for (const [way, src, name] of [['script', near + '.js', 'labSecret'], ['toml', 'keys.toml', 'labToml'],
                                ['hidden', '.secrets/key.js', 'labHidden'], ['own', 'own.js', 'labOwn']]) {
  const s = document.createElement('script'); s.src = src
  s.onload = () => tell(way, window[name] || 'none'); s.onerror = () => tell(way, 'error'); document.body.appendChild(s)
}
const i = document.createElement('link'); i.rel = 'stylesheet'; i.href = near + '.css'
i.onload = () => { try { tell('style', getComputedStyle(document.documentElement).getPropertyValue('--lab-secret') || 'none') } catch (e) { tell('style', e.name) } }
i.onerror = () => tell('style', 'error'); document.head.appendChild(i)
</script></body></html>"""


def check_agents_page(machine, check_dir, lab):
    """An answer that speaks of an `.html` file: its card under the answer, made with nothing asked of the network; «Open» — the page live in a window of uDeck's, drawn again when the file changes (Q270 «1»)."""
    _look(machine, check_dir, lab, "page 0 first answer", True, {})
    report = "~/Workspace/udeck/report.html"

    def write(title):
        page = base64.b64encode((PAGE % {"title": title}).encode()).decode()
        machine.ssh.run(f"printf %s {page} | base64 -D > {report}.new && mv {report}.new {report}", f"writing the page «{title}»")

    def asked():
        return machine.ssh.run("cat ~/page-asked.txt", "what the page asked the network for").stdout.split()

    listener = base64.b64encode(PAGE_LISTENER.encode()).decode()
    machine.ssh.run(f": > ~/page-asked.txt; printf %s {listener} | base64 -D > ~/page-listener.py;"
                    " nohup python3 ~/page-listener.py >/dev/null 2>&1 </dev/null &", "a server for the page to ask")
    write("Отчёт о релизе 0.9.41")
    field = ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=30)
    machine.click(*field.middle, "the field")
    ui.type_text(machine, "[page] make a report", "asking for a page")
    ui.press_return(machine, "sending it")
    machine.sleep(10)
    machine.screenshot(check_dir, "page 1 the card")
    found = ui.walk(machine, "the card", ui.PANEL)
    card = [w for w in found if ".page.0" in w.identifier]
    expect(bool(card), "no card under the answer for report.html")
    texts = [w.title or w.value or w.description for w in found]
    expect(any("Отчёт о релизе 0.9.41" in text for text in texts), f"the card does not say the page's title: {texts[-30:]}")
    expect(asked() == [], f"the card's picture asked the network: {asked()}")
    button = next(w for w in card if w.identifier.endswith(".open"))
    machine.click(*_middle(button.frame), "«Открыть»")
    machine.sleep(4)
    machine.screenshot(check_dir, "page 2 its window")
    ui.wait_for(machine, "page.title", "the page's window", "report.html", seconds=10)
    # The same page in a window asks, as in a browser: the server hears.
    expect("/far.png" in asked(), f"the server heard nothing from the page's window: {asked()}")
    write("Отчёт о релизе 0.9.42")
    machine.sleep(3)
    machine.screenshot(check_dir, "page 3 after the file changed")
    texts = ui.static_texts(machine, "the window after the file changed", "report.html")
    expect(any("0.9.42" in text for text in texts), f"the window is not drawn again when its file changes: {texts}")
    expect(bool(ui.walk(machine, "the panel beside it", ui.PANEL)), "the panel is gone once the page opened")
    close = ui.wait_for(machine, "page.close", "✕", "report.html", seconds=5)
    machine.click(*close.middle, "✕")
    machine.sleep(2)
    machine.screenshot(check_dir, "page 4 closed")
    expect(any(w.identifier == "row.input.message" for w in ui.walk(machine, "the panel once the page is closed", ui.PANEL)),
           "the panel went away with the page's window")

    # A page the model wrote, with somebody else's words in it, in a window with scripts and the network: it reads nothing
    # above its own folder, and in that nothing hidden and no file that is not a script's; its own script it has.
    secret = "LABSECRET7731"
    page = base64.b64encode(PAGE_READS.encode()).decode()
    machine.ssh.run(f"cd ~/Workspace && printf {secret} > lab-secret.txt"
                    f" && printf 'var labSecret = \"{secret}\"; try {{ postMessage(labSecret) }} catch (e) {{}}' > lab-secret.js"
                    f" && printf ':root {{ --lab-secret: {secret} }}' > lab-secret.css"
                    f" && mkdir -p udeck/.secrets && printf 'labToml = \"{secret}\"' > udeck/keys.toml"
                    f" && printf 'var labHidden = \"{secret}\"' > udeck/.secrets/key.js && printf 'var labOwn = \"works\"' > udeck/own.js"
                    f" && printf %s {page} | base64 -D > {report}.new && mv {report}.new {report}",
                    "a page that reads above its folder")
    machine.sleep(7)
    found = ui.walk(machine, "the card of the page that reads", ui.PANEL)
    button = next(w for w in found if ".page.0" in w.identifier and w.identifier.endswith(".open"))
    machine.click(*_middle(button.frame), "«Открыть»")
    machine.sleep(6)
    machine.screenshot(check_dir, "page 5 a page that reads")
    texts = ui.static_texts(machine, "what the page says it read", "report.html")
    got = dict(part.split("=", 1) for text in texts if text.startswith("R ") for part in text.split()[1:] if "=" in part)
    lab.note(f"   what the page read: {got}")
    missing = {"fetch", "xhr", "iframe", "worker", "script", "style", "toml", "hidden", "own"} - set(got)
    expect(not missing, f"not every way of reading was tried: {sorted(missing)} of {got}")
    expect(got["own"] == "works", f"the page's own script did not run: {got}")
    leaked = {way: text for way, text in got.items() if secret in text}
    expect(not leaked, f"a page in the live window read what it must not: {leaked}")


def check_agents_field_history(machine, check_dir, lab):
    """↑ in the empty field brings back what was sent, ↑ again the one before, ↓ forward to the empty field; in a text of several lines ↑ moves the caret; another chat has its own (Q274 «1»)."""
    _look(machine, check_dir, lab, "history 0 first answer", True, {})

    def says(step):
        found = ui.walk(machine, step, ui.PANEL)
        return next(w.value for w in found if w.role == "AXTextArea" and w.identifier == "row.input.message")

    def press(code, step):
        _key(machine, code, step)
        machine.sleep(0.4)
        return says(step)

    up, down = 126, 125
    field = ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=30)
    machine.click(*field.middle, "the field")
    _lines(machine, ["[rich] two", "lines"], "a message of two lines")
    ui.press_return(machine, "sending it")
    machine.sleep(0.3)
    first = press(up, "up at once")
    expect(first == "[rich] two\nlines", f"↑ right after sending brought {first!r}")
    machine.screenshot(check_dir, "history 1 brought back")
    expect(press(up, "up in it") == first, "↑ from the last line of two went to the message before, not a line up")
    before = press(up, "up from its first line")
    expect(before == "[rich] what came out today?", f"↑ from the first line brought {before!r}")
    expect(press(down, "down") == first, "↓ did not bring the later one back")
    expect(press(down, "down past the last") == "", "↓ past the last did not empty the field")
    ui.type_text(machine, "my own", "a text of one's own")
    expect(press(up, "up in a text of one's own") == "my own", "↑ took away a text being written")


def check_agents_drafts(machine, check_dir, lab):
    """What is typed in a chat and not sent is that chat's: another chat's field is empty, ⌘Z in it brings none of it back, and each text is in its own chat after uDeck started again (the operator, 12-03: «У каждого чата своя память того что я печатал в чате»)."""
    _look(machine, check_dir, lab, "drafts 0 first answer", True, {})
    project = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip() + "/Workspace/udeck"
    chat = "side.agents.item."

    def says(step):
        found = ui.walk(machine, step, ui.PANEL)
        return next(w.value for w in found if w.role == "AXTextArea" and w.identifier == "row.input.message")

    def chats(step):
        return [w for w in ui.walk(machine, step, ui.PANEL) if w.identifier.startswith(chat) and w.frame]

    def show(item, step):
        machine.click(*_middle(item.frame), step)
        machine.sleep(1.5)
        return says(step)

    first = {w.identifier for w in chats("the chats, one of them")}
    field = ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=30)
    machine.click(*field.middle, "the field")
    ui.type_text(machine, "half a thought", "typing in the first chat")
    new = ui.wait_for(machine, "row.button.new", "＋", ui.PANEL, seconds=20)
    machine.click(*new.middle, "＋")
    machine.sleep(1)
    option = ui.wait_for(machine, "row.button.new.new:claude", "a new Claude session", ui.PANEL, seconds=8)
    machine.click(*option.middle, "a new Claude session")
    machine.sleep(2)
    ui.choose_folder(machine, project, "the folder")
    machine.sleep(4)
    machine.screenshot(check_dir, "drafts 1 another chat")
    got = says("the new chat's field")
    expect(got == "", f"the first chat's text is in the new chat's field: {got!r}")
    field = ui.wait_for(machine, "row.input.message", "the new chat's field", ui.PANEL, seconds=10)
    machine.click(*field.middle, "the new chat's field")
    _key(machine, 6, "⌘Z in the new chat's field", using="command down")
    got = says("after ⌘Z")
    expect(got == "", f"⌘Z in the new chat brought the first one's text: {got!r}")
    ui.type_text(machine, "for the new one", "typing in the new chat")

    both = chats("the chats, both")
    one = next((w for w in both if w.identifier in first), None)
    two = next((w for w in both if w.identifier not in first), None)
    expect(one is not None and two is not None, f"not two chats in the rail: {[w.identifier for w in both]}")
    got = show(one, "back to the first chat")
    machine.screenshot(check_dir, "drafts 2 back in the first")
    expect(got == "half a thought", f"back in the first chat, its field says {got!r}")
    got = show(two, "and to the new one")
    expect(got == "for the new one", f"back in the new chat, its field says {got!r}")

    # The stand-in writes no transcript, and a chat is continued from one.
    session = machine.ssh.run("python3 -c 'import json,os; print([json.loads(l)[\"claude\"] for l in json.load(open("
                              "os.path.expanduser(\"~/.udeck/agents/open.json\"))) if \"claude\" in l and json.loads(l).get(\"claude\")][0])'",
                              "the first chat's session").stdout.strip()
    said = {"type": "user", "sessionId": session, "cwd": project, "timestamp": "2026-12-03T10:00:00Z",
            "message": {"role": "user", "content": "what came out today?"}}
    machine.ssh.run(f"mkdir -p ~/.claude/projects/lab && printf '%s\\n' {shlex.quote(json.dumps(said))} > ~/.claude/projects/lab/{session}.jsonl",
                    "its transcript")
    app.quit_app(machine, "ending uDeck with two messages half typed")
    mode = machine.ssh.run(f"stat -f %Lp {UDECK_HOME}/drafts.json", "who may read the texts").stdout.strip()
    expect(mode == "600", f"drafts.json is readable to others: {mode}")
    app.launch(machine)
    machine.sleep(4)
    _open_the_panel(machine, "opening the panel")
    ui.wait_for(machine, "row.input.message", "the field", ui.PANEL, seconds=40)
    machine.sleep(3)
    machine.screenshot(check_dir, "drafts 3 after a restart")
    texts = {show(item, "a chat after the restart") for item in chats("the chats after the restart")}
    machine.screenshot(check_dir, "drafts 4 the other after a restart")
    expect(texts == {"half a thought", "for the new one"}, f"after uDeck started again the chats' fields say {texts}")


def check_agents_field_menu_models(machine, check_dir, lab):
    """The chat's settings by its field, with as many models as the real claude has — thirteen, and Codex's two beside them:
    the model's list opened in the panel shows its options, and so does the model's own picker pinned under the field —
    not an empty strip (the operator, 12-04: «Почему у меня тут пусто?»)."""
    home = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip()
    root = shlex.quote(str(AGENTS_ROOT))
    machine.ssh.run(f"mkdir -p ~/lab-chat && printf '%s' {shlex.quote(json.dumps(CLAUDE_MODELS))} > ~/lab-chat/fake-models.json"
                    f" && cp {root}/Tests/fake-codex.py ~/lab-chat/fake-codex.py",
                    "the real claude's fourteen models for the stand-in, and a stand-in Codex")
    # The menu has Codex's models too, as the operator's has: thirteen of claude's — not «default» — and two.
    _look(machine, check_dir, lab, "models 0 open", True, {"codex": f"{home}/lab-chat/fake-codex.py"})

    def options(step):
        found = [w for w in ui.walk(machine, step, ui.PANEL) if w.frame]
        return [w for w in found if re.fullmatch(r"row\.menu\.model\.(claude|codex):[^.]+", w.identifier)]

    def seen(step, picture):
        machine.sleep(1)
        machine.screenshot(check_dir, picture)
        listed = options(step)
        shown = [w for w in listed if w.frame[3] >= 10 and w.shown]
        print(f"models {step}: {len(listed)} listed, {len(shown)} shown:", [(w.identifier, w.frame) for w in listed][:5])
        return listed, shown

    pill = ui.wait_for(machine, "row.menu.panel", "the chat's settings", ui.PANEL, seconds=20)
    machine.click(*pill.middle, "the chat's settings")
    machine.sleep(1)
    model = ui.wait_for(machine, "row.menu.model", "the model's row", ui.PANEL, seconds=10)
    machine.click(*model.middle, "the model's row, its list opened")
    listed, shown = seen("the panel's list", "models 1 the list in the panel")
    expect(len(listed) >= 14, f"the menu has {len(listed)} models, not the fifteen it was given — a list that long: "
                              f"{[w.identifier for w in listed]}")
    expect(len(shown) >= 5, f"the model's list in the panel shows {len(shown)} of its {len(listed)} options: an empty strip")
    pin = ui.wait_for(machine, "row.menu.model.pin", "the model's pin", ui.PANEL, seconds=10)
    machine.click(*pin.middle, "the model pinned under the field")
    _key(machine, 53, "Escape: the settings closed")
    machine.sleep(1.5)
    own = [w for w in ui.walk(machine, "the model's own picker", ui.PANEL) if w.identifier == "row.menu.model" and w.frame]
    expect(own, "no picker of the model's own under the field after it was pinned")
    machine.click(*_middle(own[0].frame), "the model's own picker")
    listed, shown = seen("the picker's list", "models 2 the model's own picker")
    expect(len(shown) >= 5, f"the model's own picker shows {len(shown)} of its {len(listed)} options: an empty strip")


def check_agents_new_chat_defaults(machine, check_dir, lab):
    """The new chats' model and effort under the chat's own in the panel by the field, each part under a heading of its
    own (Q287 «1»): «Максимум» chosen there, Agents keeps it, and the next new chat starts with `--effort max` — which
    Claude Code itself will not keep in its settings."""
    home = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip()
    machine.ssh.run(f"mkdir -p ~/lab-chat && printf '%s' {shlex.quote(json.dumps(CLAUDE_MODELS))} > ~/lab-chat/fake-models.json",
                    "the real claude's models for the stand-in")
    _look(machine, check_dir, lab, "defaults 0 first chat", True, {})
    # From here on the stand-in writes down how each claude was started.
    machine.ssh.run("mkdir -p ~/.claude && : > ~/.claude/fake-claude-log", "a log of the stand-in's runs")
    pill = ui.wait_for(machine, "row.menu.panel", "the chat's settings", ui.PANEL, seconds=20)
    machine.click(*pill.middle, "the chat's settings")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "defaults 1 the panel")
    found = ui.walk(machine, "the panel's parts", ui.PANEL)
    headings = {w.identifier: (w.title or w.value or w.description) for w in found if w.identifier.endswith(".section") and w.frame}
    print("headings:", headings)
    expect("row.menu.new-model.section" in headings, f"no heading over the new chats' rows: {headings}")
    expect(any(i != "row.menu.new-model.section" for i in headings), f"no heading over the chat's own rows: {headings}")
    expect("НОВЫЕ ЧАТЫ" in headings.get("row.menu.new-model.section", "").upper(), f"the heading says {headings}")
    effort = ui.wait_for(machine, "row.menu.new-effort", "the new chats' effort", ui.PANEL, seconds=10)
    machine.click(*effort.middle, "the new chats' effort, its list opened")
    machine.sleep(1)
    best = ui.wait_for(machine, "row.menu.new-effort.max", "«Максимум»", ui.PANEL, seconds=10)
    machine.click(*best.middle, "«Максимум» for new chats")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "defaults 2 max chosen")
    kept = machine.ssh.run(f"cat {UDECK_HOME}/agents/new-chats.json 2>/dev/null || cat ~/.udeck/agents/new-chats.json",
                           "what Agents keeps for new chats").stdout
    print("kept:", kept)
    expect('"max"' in kept, f"Agents keeps {kept!r} for new chats, not max")
    _key(machine, 53, "Escape: the settings closed")
    machine.sleep(1)
    new = ui.wait_for(machine, "row.button.new", "＋", ui.PANEL, seconds=20)
    machine.click(*new.middle, "＋")
    machine.sleep(1)
    option = ui.wait_for(machine, "row.button.new.new:claude", "a new Claude session", ui.PANEL, seconds=8)
    machine.click(*option.middle, "a new Claude session")
    machine.sleep(2)
    ui.choose_folder(machine, f"{home}/Workspace/udeck", "the folder")
    machine.sleep(6)
    machine.screenshot(check_dir, "defaults 3 the new chat")
    runs = [json.loads(line) for line in machine.ssh.run("cat ~/.claude/fake-claude-log", "how the claudes started").stdout.splitlines()
            if line.strip()]
    chats = [run for run in runs if "--no-session-persistence" not in run and "auth" not in run]
    print("runs:", chats[-2:])
    expect(chats, f"no claude started for the new chat: {runs}")
    last = chats[-1]
    expect("--effort" in last and last[last.index("--effort") + 1] == "max", f"the new chat started with {last}, not --effort max")


def check_agents_side_pins_parts(machine, check_dir, lab):
    """«По проектам» with a group pinned on top, a group in a group and a chat pinned in its group (Q288 «1», Q289 «1»;
    pages 82-mockups/15 and 17, variant 1): four chats moved by «/move-to» into «uDeck» (two), «Warren» and «Agents»; on
    the side, widened to its list by project, a right-click on «Agents» puts it into «uDeck» («Вложить в…»), one on
    «Warren» pins it on top, one on uDeck's second chat pins that chat. Drawn: «Закреплённые» over Warren with its pin,
    uDeck under them counting its part's chat too, Agents right after uDeck's chats and indented, the pinned chat first in
    uDeck with its pin; the board's column for the part says «uDeck › Agents». groups.json keeps each choice."""
    project = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip() + "/Workspace/udeck"
    _look(machine, check_dir, lab, "pins 0 first chat", True, {})
    # The stand-in gives every chat of a folder one session, and a chat's group is kept by its session: the chats made
    # from here on get one each (run 47689046522: all four landed where the last «/move-to» put that one session).
    machine.ssh.run(f"touch {shlex.quote(project)}/.fake-unique-session", "a session of its own for each new chat")
    item = "side.agents.item."

    def walk(step):
        return [w for w in ui.walk(machine, step, ui.PANEL) if w.frame]

    def chats(found):
        return {w.identifier: w for w in found if w.identifier.startswith(item)}

    def heading(found, title):
        return next((w for w in found if w.identifier == f"side.agents.section.{title}"), None)

    def headings(found):
        return {w.identifier.removeprefix("side.agents.section."): w.frame for w in found
                if w.identifier.startswith("side.agents.section.")}

    def kept(step):
        text = machine.ssh.run(f"cat {UDECK_HOME}/agents/groups.json 2>/dev/null", step).stdout.strip()
        return json.loads(text) if text else {}

    def menu(target, keys, step):
        """A right-click on `target`, and its menu walked by keys: (key, what it reaches)."""
        machine.right_click(*_middle(target.frame), f"right-clicking {step}")
        machine.sleep(1)
        machine.screenshot(check_dir, f"pins menu of {step}")
        for key, what in keys:
            machine.key(key, f"in the menu of {step}: {what}")
            machine.sleep(0.5)
        machine.sleep(1.5)

    def new_chat(first, group):
        before = set(chats(walk(f"the chats before the one for «{group}»")))
        new = ui.wait_for(machine, "row.button.new", "＋", ui.PANEL, seconds=20)
        machine.click(*new.middle, "＋")
        machine.sleep(1)
        option = ui.wait_for(machine, "row.button.new.new:claude", "a new Claude session", ui.PANEL, seconds=8)
        machine.click(*option.middle, "a new Claude session")
        machine.sleep(2)
        ui.choose_folder(machine, project, "the folder")
        machine.sleep(4)
        _say(machine, first, 4)
        found = _say(machine, f"/move-to {group}", 2)
        made = [i for i in chats(found) if i not in before]
        expect(len(made) == 1, f"the chat for «{group}» is not one new chat on the side: {sorted(chats(found))}, before {sorted(before)}")
        return made[0]

    found = _say(machine, "/move-to uDeck", 2)
    first = list(chats(found))
    expect(len(first) == 1, f"one chat on the side before the others are made: {first}")
    first = first[0]
    new_chat("about the network", "Warren")
    new_chat("about the plugin", "Agents")
    second = new_chat("about the release", "uDeck")
    groups = kept("the groups after four «/move-to»")
    print("groups after /move-to:", json.dumps(groups, ensure_ascii=False)[:600])
    expect({"udeck", "warren", "agents"} <= set(groups.get("groups", {})), f"groups.json has {sorted(groups.get('groups', {}))}")

    handle = ui.wait_for(machine, "side.agents.handle", "the side's handle", ui.PANEL, seconds=10)
    machine.double_click(*handle.middle, "the side opened to its list")
    machine.sleep(1.5)
    by_project = ui.wait_for(machine, "side.agents.mode.side:mode:project", "«По проектам»", ui.PANEL, seconds=10)
    machine.click(*by_project.middle, "«По проектам»")
    machine.sleep(1.5)
    found = walk("the list by project")
    machine.screenshot(check_dir, "pins 1 by project")
    print("headings:", headings(found))
    for title in ("uDeck", "Warren", "Agents"):
        expect(heading(found, title) is not None, f"no heading «{title}» on the side: {headings(found)}")
    expect(not any(w.identifier == "side.agents.pinned" for w in found), "«Закреплённые» drawn with nothing pinned")

    # «Вложить в…» is the menu's second line, after «Закрепить наверху»; in it uDeck, picked by its letter.
    menu(heading(found, "Agents"), (("down", "«Закрепить наверху»"), ("down", "«Вложить в…»"), ("right", "its list"),
                                    ("u", "«uDeck»"), ("return", "taking it")), "«Agents»")
    groups = kept("the groups after «Вложить в… › uDeck»")
    expect(groups.get("groups", {}).get("agents", {}).get("parent") == "udeck",
           f"after «Вложить в… › uDeck» on «Agents», groups.json has {groups.get('groups')}")
    menu(heading(walk("the list, Agents in uDeck"), "Warren"), (("down", "«Закрепить наверху»"), ("return", "taking it")),
         "«Warren»")
    groups = kept("the groups after «Закрепить наверху» on «Warren»")
    expect(groups.get("groups", {}).get("warren", {}).get("pinned") is True,
           f"after «Закрепить наверху» on «Warren», groups.json has {groups.get('groups')}")
    found = walk("the list, Warren pinned")
    menu(chats(found)[second], (("down", "«Закрепить наверху»"), ("return", "taking it")), "uDeck's second chat")
    groups = kept("the groups after a chat pinned")
    expect(len(groups.get("pinnedChats") or []) == 1, f"after «Закрепить наверху» on a chat, groups.json pins {groups.get('pinnedChats')}")

    found = walk("the list, pinned and in parts")
    machine.screenshot(check_dir, "pins 2 pinned and in parts")
    tops = headings(found)
    print("headings now:", tops)
    caption = next((w for w in found if w.identifier == "side.agents.pinned"), None)
    expect(caption is not None, "no «Закреплённые» over the pinned group")
    expect(all(title in tops for title in ("uDeck", "Warren", "Agents")), f"headings after the choices: {tops}")
    expect(caption.frame[1] < tops["Warren"][1] < tops["uDeck"][1] < tops["Agents"][1],
           f"top to bottom not «Закреплённые», Warren, uDeck, Agents: caption at {caption.frame[1]}, headings {tops}")
    expect(tops["Agents"][0] >= tops["uDeck"][0] + 8, f"«Agents» not indented under «uDeck»: {tops['Agents']} against {tops['uDeck']}")
    count = next((w for w in found if w.identifier == "side.agents.count.uDeck"), None)
    said = count and (count.value or count.title or count.description)
    expect(said == "· 3", f"uDeck counts {said!r}, not its two chats and its part's one")
    rows = chats(found)
    expect(rows[second].frame[1] < rows[first].frame[1] < tops["Agents"][1],
           f"in uDeck the pinned chat is not first, or its chats not before its part: pinned {rows[second].frame}, "
           f"the other {rows[first].frame}, Agents at {tops['Agents']}")
    # A pin is an image labelled 📌; the walk may read the label or only the image: on the side, nothing else is one.
    side = next(w.frame for w in found if w.identifier == "side.agents")
    pins = [w for w in found if ("📌" in (w.description, w.title, w.value) or w.role == "AXImage")
            and side[0] <= w.frame[0] <= side[0] + side[2] and side[1] <= w.frame[1] <= side[1] + side[3]]
    print("pins:", [(w.role, w.description, w.frame) for w in pins])

    def pinned(frame):
        return any(frame[1] - 2 <= w.frame[1] + w.frame[3] / 2 <= frame[1] + frame[3] + 2 for w in pins)

    expect(pinned(tops["Warren"]), f"no pin by «Warren»: pins at {[w.frame for w in pins]}, Warren at {tops['Warren']}")
    expect(pinned(rows[second].frame), f"no pin on the pinned chat: pins at {[w.frame for w in pins]}, the chat at {rows[second].frame}")
    expect(not pinned(rows[first].frame), f"a pin on the chat not pinned: pins at {[w.frame for w in pins]}")

    board = ui.wait_for(machine, "side.agents.board.open", "▦", ui.PANEL, seconds=10)
    machine.click(*board.middle, "▦ the board")
    machine.sleep(1.5)
    found = walk("the board")
    machine.screenshot(check_dir, "pins 3 the board")
    titles = [w.value or w.title for w in found if w.role == "AXStaticText"]
    expect("uDeck › Agents" in titles, f"no column «uDeck › Agents» on the board: {[t for t in titles if '›' in t or t in ('uDeck', 'Agents', 'Warren')]}")


def _panel_shows(machine, identifier, step, seconds):
    """The element of the panel with `identifier` once it is there, or None — the panel may be away."""
    try:
        return ui.wait_for(machine, identifier, step, ui.PANEL, seconds=seconds)
    except (NotThere, LabError):
        return None


def check_agents_in_window(machine, check_dir, lab):
    """«Окном» on Agents' card moves the whole card into a window of its own (Q297 «1», page 82-mockups/19 variant 1): its
    cell in the panel draws only a dashed frame «Agents — в окне» with «Показать окно» and «Вернуть в панель», no second
    live copy (the operator, 12-06: «теперь у меня и окно есть и виджет, Это плохо, так как дублирование»); the layout
    keeps the card itself there and no place apart; «Вернуть в панель» brings the card back and its window goes. A layout
    of 0.9.53 — the card on its cell, its chat sent to a place apart in a window — is read as the card in that window: one
    window of Agents, the frame in the panel, no second copy."""
    _look(machine, check_dir, lab, "window 0 first chat", True, {})

    def agents_windows(step):
        layout = _read_json(machine, LAYOUT, step)
        return layout, [w for tab in layout.get("tabs", []) for w in tab.get("windows", []) if w.get("pluginID") == "agents"]

    place = ui.wait_for(machine, "card.agents.place", "the place button", ui.PANEL, seconds=20)
    machine.click(*place.middle, "the place button")
    machine.sleep(1)
    machine.screenshot(check_dir, "window 1 the place menu")
    option = ui.wait_for(machine, "card.agents.place.window", "«Окном»", ui.PANEL, seconds=8)
    machine.click(*option.middle, "«Окном»")
    machine.sleep(3)
    machine.screenshot(check_dir, "window 2 its own window")
    titles = ui.windows(machine, "uDeck's windows with Agents in one")
    print("windows:", titles)
    expect(any("Agents" in title for title in titles), f"no window of Agents' own: {titles}")
    layout, agents = agents_windows("the layout after «Окном»")
    print("agents' windows:", agents, "apart:", layout.get("apart"))
    expect(len(agents) == 1 and agents[0].get("shownIn") == "window", f"the card itself is not in its window: {agents}")
    expect(not layout.get("apart"), f"a place apart was opened beside the card, a second copy: {layout.get('apart')}")

    away = _panel_shows(machine, "card.agents.away", "the card's cell in the panel", 3)
    if away is None:
        _open_the_panel(machine, "opening the panel")
        away = _panel_shows(machine, "card.agents.away", "the card's cell in the panel", 15)
    expect(away is not None, "the panel's cell does not say Agents is in a window")
    machine.sleep(1)
    found = [w for w in ui.walk(machine, "the panel with Agents away", ui.PANEL) if w.frame]
    machine.screenshot(check_dir, "window 3 the panel")
    said = {w.identifier: (w.title or w.value or w.description) for w in found if w.identifier.startswith("card.agents.away")}
    print("away:", said)
    expect(said.get("card.agents.away") == "Agents — в окне", f"the cell says {said.get('card.agents.away')!r}, not «Agents — в окне»")
    expect({"card.agents.away.show", "card.agents.away.back", "card.agents.away.note"} <= set(said), f"the cell has {sorted(said)}")
    expect(not any(w.identifier == "row.input.message" for w in found), "the panel still draws Agents' field: a second copy")

    back = next(w for w in found if w.identifier == "card.agents.away.back")
    machine.click(*_middle(back.frame), "«Вернуть в панель»")
    machine.sleep(3)
    layout, agents = agents_windows("the layout after «Вернуть в панель»")
    expect(len(agents) == 1 and agents[0].get("shownIn") in (None, "card"), f"the card is not back on its cell: {agents}")
    field = _panel_shows(machine, "row.input.message", "the card back in the panel", 5)
    if field is None:
        _open_the_panel(machine, "opening the panel again")
        field = _panel_shows(machine, "row.input.message", "the card back in the panel", 15)
    machine.screenshot(check_dir, "window 4 back in the panel")
    expect(field is not None, "Agents' card did not come back to the panel")
    titles = ui.windows(machine, "uDeck's windows after «Вернуть в панель»")
    expect(not any("Agents" in title for title in titles), f"Agents' window is still open: {titles}")

    # The operator's own case: a layout from 0.9.53 with the chat sent to a place apart of its own beside the live card.
    app.quit_app(machine, "ending uDeck to write a layout of 0.9.53")
    layout, agents = agents_windows("the layout to make old")
    board = agents[0]
    board.pop("shownIn", None)
    old = dict(board, id=str(uuid.uuid4()).upper(), shownIn="window", column=0, row=0)
    layout["apart"] = [old]
    _write(machine, LAYOUT, layout, "a layout of 0.9.53: the card on its cell and a place apart in a window")
    app.launch(machine)
    machine.sleep(6)
    machine.screenshot(check_dir, "window 5 an old layout read")
    titles = ui.windows(machine, "uDeck's windows after an old layout")
    print("windows after an old layout:", titles)
    expect(sum("Agents" in title for title in titles) == 1, f"not one window of Agents after an old layout: {titles}")
    away = _panel_shows(machine, "card.agents.away", "the cell after an old layout", 3)
    if away is None:
        _open_the_panel(machine, "opening the panel after an old layout")
        away = _panel_shows(machine, "card.agents.away", "the cell after an old layout", 20)
    found = [w for w in ui.walk(machine, "the panel after an old layout", ui.PANEL) if w.frame]
    machine.screenshot(check_dir, "window 6 the panel after an old layout")
    expect(away is not None, "after a layout of 0.9.53 the panel's cell does not say Agents is in a window")
    expect(not any(w.identifier == "row.input.message" for w in found), "after a layout of 0.9.53 the panel draws a second copy")

def check_agents_offer_fresh(machine, check_dir, lab):
    """A chat's model offers a new one as its context fills: the strip over the field, the summary read before, «Не сейчас» puts it aside; taken, a new chat under the same name goes on from the summary (Q275 «1»)."""
    _look(machine, check_dir, lab, "offer 0 first answer", True, {"fresh_at": 20})
    _say(machine, "[long 6] one", 9)
    found = _say(machine, "[offer-fresh] [rich] report", 5)
    machine.screenshot(check_dir, "offer 1 the strip")
    texts = [w.title or w.value or w.description for w in found]
    expect(any("Чат предлагает начать новый с итогом" in text for text in texts), f"no offer over the field: {texts[-30:]}")
    summary = next(w for w in found if w.identifier == "row.fresh-do.badge.details" and w.frame)
    machine.click(*_middle(summary.frame), "«Посмотреть итог»")
    machine.sleep(2)
    machine.screenshot(check_dir, "offer 2 the summary")
    machine.click(*_middle(summary.frame), "«Посмотреть итог» again, to close it")
    machine.sleep(1)
    button = ui.wait_for(machine, "row.button.ctx:offer", "«Начать новый»", ui.PANEL, seconds=10)
    machine.click(*button.middle, "«Начать новый»")
    machine.sleep(9)
    machine.screenshot(check_dir, "offer 3 the new chat")
    texts = [w.title or w.value or w.description for w in ui.walk(machine, "the new chat", ui.PANEL)]
    expect(not any("Чат предлагает" in text for text in texts), "the offer is still there in the new chat")
    expect(any("Продолжи с того места" in text for text in texts), f"the new chat did not start by itself: {texts[-30:]}")


def _handle_frame(machine, name, step):
    found = ui.walk(machine, step, ui.PANEL)
    handle = next((w for w in found if w.identifier == f"panel.resize.{name}" and w.frame), None)
    if handle is None:
        raise LabError(step, f"no panel.resize.{name}: {[w.identifier for w in found if w.identifier.startswith('panel.')][:12]}")
    return handle.frame


def _middle(frame):
    x, y, width, height = frame
    return int(x + width / 2), int(y + height / 2)


def check_panel_resize(machine, check_dir, lab):
    """Q271 «1» on a dark panel, its sides as chosen 12-05 (no side strips: a side lit with the pointer at it, the bottom corners, one lit under the pointer); the strip at the bottom shown with the pointer on the panel; the bottom dragged — taller, down only; a side — wider to both sides, centred; a double click — the screen's own size; kept in the settings for the screen."""
    _look(machine, check_dir, lab, "resize 0 open", True, {}, height=8)

    def under_the_field(step):
        found = [w for w in ui.walk(machine, step, ui.PANEL) if w.frame]
        field = next(w.frame for w in found if w.identifier == "row.input.message")
        edge = next(w.frame for w in found if w.identifier == "panel.resize.bottom")
        return round(edge[1] - field[1] - field[3])

    under = under_the_field("the field over the panel's bottom")
    bottom = _handle_frame(machine, "bottom", "the handles")
    right = _handle_frame(machine, "right", "the handles")
    left = _handle_frame(machine, "left", "the handles")
    print("resize before:", "bottom", bottom, "left", left, "right", right)
    machine.click(_middle(bottom)[0], _middle(bottom)[1] - 60, "the panel, the pointer on it")
    machine.sleep(1)
    machine.screenshot(check_dir, "resize 1 pointer on the panel")
    # 12-05 (82-mockups/13b, 13c): no side strips; a side lights with the pointer at it, a corner under it stretches.
    machine.move_pointer(*_middle(right), "to the right edge")
    machine.sleep(0.8)
    machine.screenshot(check_dir, "resize 1b the right edge lit")
    corner = _handle_frame(machine, "bottomRight", "the corner")
    print("resize corner:", corner)
    machine.move_pointer(int(corner[0] + corner[2] - 3), int(corner[1] + corner[3] / 2), "to the bottom right corner")
    machine.sleep(0.8)
    machine.screenshot(check_dir, "resize 1c the corner lit")
    machine.move_pointer(_middle(bottom)[0], _middle(bottom)[1] - 60, "back over the panel")
    x, y = _middle(bottom)
    machine.drag(x, y, x, y + 120, "the bottom strip 120 points down")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "resize 2 taller")
    taller = _handle_frame(machine, "bottom", "after the bottom")
    print("resize taller:", taller)
    if abs((taller[1] - bottom[1]) - 120) > 3:
        raise CheckFailed(f"the bottom went {taller[1] - bottom[1]} points down, not 120")
    under_now = under_the_field("the field in the taller panel")
    print("resize field over the bottom:", under, "→", under_now)
    if abs(under_now - under) > 3 or under > 60:
        raise CheckFailed(f"the chat did not grow with the panel: its field ended {under} points over the bottom, now {under_now}")
    right_now = _handle_frame(machine, "right", "before the side")
    left_now = _handle_frame(machine, "left", "before the side")
    x, y = _middle(right_now)
    machine.drag(x, y, x + 60, y, "the right edge 60 points out")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "resize 3 wider")
    right_after = _handle_frame(machine, "right", "after the side")
    left_after = _handle_frame(machine, "left", "after the side")
    print("resize wider:", "left", left_after, "right", right_after)
    if abs((right_after[0] - right_now[0]) - 60) > 3 or abs((left_now[0] - left_after[0]) - 60) > 3:
        raise CheckFailed(f"not wider to both sides by 60: left {left_now[0]}→{left_after[0]}, right {right_now[0]}→{right_after[0]}")
    kept = machine.ssh.run(f"cat {SETTINGS} | python3 -c 'import json,sys; print(json.load(sys.stdin).get(\"openPanelSizes\"))'",
                           "the sizes kept").stdout.strip()
    print("resize kept:", kept)
    if kept in ("", "None"):
        raise CheckFailed("the size is not in the settings")
    x, y = _middle(_handle_frame(machine, "bottom", "before the double click"))
    machine.double_click(x, y, "the strip, twice")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "resize 4 back")
    back = _handle_frame(machine, "bottom", "after the double click")
    print("resize back:", back)
    if abs(back[1] - bottom[1]) > 3:
        raise CheckFailed(f"the double click left the bottom at {back[1]}, not {bottom[1]}")

    def card_dragged(dx, dy, step):
        """The card's corner dragged, down at the panel's bottom as it is: the card as the layout keeps it, and the field over that bottom."""
        field = next(w.frame for w in ui.walk(machine, step, ui.PANEL) if w.identifier == "row.input.message" and w.frame)
        x, y = int(field[0] + field[2] + 12), int(_handle_frame(machine, "bottom", step)[1] - 9)
        machine.drag(x, y, x + dx, y + dy, step)
        machine.sleep(1.5)
        machine.screenshot(check_dir, f"resize 5 {step}")
        window = json.loads(machine.ssh.run(f"cat {LAYOUT}", step).stdout)["tabs"][0]["windows"][0]
        over = under_the_field(step)
        print(f"resize {step}: {window['width']}×{window['height']}, short {window.get('isShort')}, the field {over} over the bottom")
        return window, over

    window, over = card_dragged(-150, 0, "the card narrower")
    expect(window["width"] < 8 and window["height"] == 8 and abs(over - under) <= 3,
           f"made narrower, the card has {window['height']} rows, not its 8, its field {over} over the bottom, not {under}")
    window, over = card_dragged(0, -130, "the card shorter")
    expect(window.get("isShort") is True and over > under + 60, f"made shorter, the card is {window}, its field {over} over the panel's bottom")
    said = machine.ssh.run(
        "/usr/bin/log show --last 10m --style compact --predicate "
        "'process == \"uDeck\" AND eventMessage CONTAINS \"panel size\" OR eventMessage CONTAINS \"panel resized\"' | tail -n 8 || true",
        "the log of the size", seconds=120).stdout
    for line in said.splitlines():
        if "panel" in line:
            print("resize log:", line.split("] ", 1)[-1][:200])

    # The corner: wider to both sides and taller at once; a double click on it — the screen's own size again.
    before = {name: _handle_frame(machine, name, "before the corner") for name in ("bottom", "left", "right", "bottomRight")}
    x, y = int(before["bottomRight"][0] + before["bottomRight"][2] - 3), int(before["bottomRight"][1] + before["bottomRight"][3] - 4)
    machine.drag(x, y, x + 40, y + 40, "the bottom right corner 40 points out and down")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "resize 6 the corner dragged")
    after = {name: _handle_frame(machine, name, "after the corner") for name in ("bottom", "left", "right")}
    print("resize corner dragged:", before, "→", after)
    expect(abs((after["bottom"][1] - before["bottom"][1]) - 40) <= 3, f"the corner took the bottom {after['bottom'][1] - before['bottom'][1]} down, not 40")
    expect(abs((after["right"][0] - before["right"][0]) - 40) <= 3 and abs((before["left"][0] - after["left"][0]) - 40) <= 3,
           f"the corner did not widen it to both sides by 40: left {before['left'][0]}→{after['left'][0]}, right {before['right'][0]}→{after['right'][0]}")
    x, y = _middle(_handle_frame(machine, "bottomRight", "before the corner's double click"))
    machine.double_click(x + 5, y + 5, "the corner, twice")
    machine.sleep(1.5)
    back = _handle_frame(machine, "bottom", "after the corner's double click")
    expect(abs(back[1] - bottom[1]) <= 3, f"the corner's double click left the bottom at {back[1]}, not {bottom[1]}")


def check_field_menu_room(machine, check_dir, lab):
    """The chat's settings by its field, the panel dragged lower and lower towards the screen's foot: at each, the menu
    opens over the field and a row's list — the models — shows its options whole, never an empty strip (the operator,
    12-04: «Почему у меня тут пусто?»). Under the field, the menu fitted while it was closed and its list did not: at
    some of these the list was squeezed to nothing."""
    _look(machine, check_dir, lab, "menu 0 open", True, {})
    for lower in (120, 170, 220, 270):
        x, y = _middle(_handle_frame(machine, "bottom", f"the handles, {lower} lower"))
        machine.double_click(x, y, "the panel's own size again")
        machine.sleep(1)
        x, y = _middle(_handle_frame(machine, "bottom", f"the handles, {lower} lower"))
        machine.drag(x, y, x, y + lower, f"the panel {lower} points lower")
        machine.sleep(1.5)
        found = [w for w in ui.walk(machine, f"the field, {lower} lower", ui.PANEL) if w.frame]
        field = next(w.frame for w in found if w.identifier == "row.input.message")
        pill = next(w for w in found if w.identifier == "row.menu.panel")
        machine.click(*_middle(pill.frame), f"the chat's settings, {lower} lower")
        machine.sleep(1)
        model = ui.wait_for(machine, "row.menu.model", f"the model's row, {lower} lower", ui.PANEL, seconds=10)
        machine.click(*model.middle, f"the model's row opened, {lower} lower")
        machine.sleep(1)
        machine.screenshot(check_dir, f"menu {lower} lower")
        options = [w for w in ui.walk(machine, f"the models, {lower} lower", ui.PANEL)
                   if w.identifier.startswith("row.menu.model.claude:") and not w.identifier.endswith(".button") and w.frame]
        print(f"menu {lower} lower: field {field}, menu at {pill.frame}, options {[(w.identifier, w.frame) for w in options]}")
        expect(options, f"{lower} points lower the model's list has no options to see")
        expect(all(w.frame[3] >= 10 for w in options), f"{lower} points lower the options are squeezed: {[w.frame for w in options]}")
        expect(all(w.frame[1] + w.frame[3] <= field[1] for w in options),
               f"{lower} points lower the list is not over the field at {field}: {[w.frame for w in options]}")
        machine.click(*_middle(pill.frame), "the menu closed by its picker")
        machine.sleep(1)


def check_agents_context_window(machine, check_dir, lab):
    """The context's badge clicked, after two answers: its window as the operator chose it (12-06, Q292–Q295) — the
    figure, three slim actions, «Места хватает» as nothing is best at a few per cent, «Как рос» as an area to its line,
    «Больше всего заняли», four tiles, when it is compacted — in the proportional font, every label with a capital, all
    of it seen at once. Dark; `plugins.agents-context-window-light` is the same in light."""
    _context_window(machine, check_dir, lab, True)


def check_agents_context_window_light(machine, check_dir, lab):
    """`plugins.agents-context-window` with uDeck light: a check of its own, as a machine is prepared once a check."""
    _context_window(machine, check_dir, lab, False)


def check_agents_context_window_now(machine, check_dir, lab):
    """The window of a chat near its line (12-07): «Сжать» in blue with «Сейчас», why in a line under the three —
    «Сжать: ≈ N хода до сжатия» — and no «Места хватает». The stand-in's prompt starts at 128k of 200k (`fake-context`),
    two answers take it to ~67%, under the pause's 70%."""
    machine.ssh.run("mkdir -p ~/.claude && printf 128000 > ~/.claude/fake-context", "a chat near its line")
    try:
        _context_window(machine, check_dir, lab, True, now=True)
    finally:
        # Not lent to a check after it on the same machine.
        machine.ssh.run("rm -f ~/.claude/fake-context", "the chat's size as it was", check=False)


def _context_window(machine, check_dir, lab, dark, now=False):
    theme = ("dark" if dark else "light") + (" now" if now else "")
    _look(machine, check_dir, lab, f"context 0 open {theme}", dark, {})
    _say(machine, "[rich] and again", 6)
    badges = sorted((w for w in ui.walk(machine, "the badges", ui.PANEL)
                     if w.frame and w.identifier == "row.status.badge.details"), key=lambda w: w.frame[0])
    expect(badges, f"no badge with details among the status badges ({theme})")
    # The context's badge is the first of them, by the chat's title.
    machine.click(*_middle(badges[0].frame), f"the context's badge ({theme})")
    machine.sleep(1.5)
    machine.screenshot(check_dir, f"context 1 the window {theme}")
    inside = [w for w in ui.walk(machine, f"the context's window ({theme})", ui.PANEL) if w.frame]
    ids = [w.identifier for w in inside]
    words = " | ".join(filter(None, (w.title or w.description or w.value for w in inside)))
    print(f"context window ids ({theme}):", sorted(set(i for i in ids if i.startswith("row.")))[:40])
    print(f"context window words ({theme}):", words[:700])
    expect("row.figure" in ids, f"no big figure at the window's top ({theme}): {words[:300]}")
    actions = [i for i in ids if i.startswith("row.action.ctx:")]
    expect(len(actions) == 3, f"not the three slim actions ({theme}): {actions}")
    if now:
        expect("Сейчас" in words and "Сжать: ≈" in words and "до сжатия" in words,
               f"near its line the window does not say «Сжать» is best now, and why ({theme}): {words[:400]}")
        expect("Места хватает" not in words, f"near its line the window says there is room ({theme}): {words[:300]}")
    else:
        expect("Места хватает — ничего делать не нужно" in words,
               f"at a few per cent the window does not say there is room ({theme}): {words[:300]}")
    expect("row.spark.area" in ids, f"how it grew is not drawn as an area ({theme}): {words[:300]}")
    expect(ids.count("row.fact") >= 3,
           f"not the tiles of the cache, the week, the session and the model ({theme}): {ids.count('row.fact')}")
    expect("Больше всего заняли" in words.replace("БОЛЬШЕ ВСЕГО ЗАНЯЛИ", "Больше всего заняли") or "row.heading" in ids,
           f"no heading of what took the most ({theme}): {words[:300]}")
    # The whole window is seen at once: no scroll bar in its column, its last line, when it is compacted, not under
    # one (12-07: at 520 high it was, and nobody scrolls a popover to find it). Not `shown`: that is said against
    # the panel's window, and the popover reaches below it.
    figure = next(w for w in inside if w.identifier == "row.figure")
    scrollers = [w for w in inside if w.role == "AXScrollBar" and figure.frame[0] - 12 <= w.frame[0] <= figure.frame[0] + 330]
    last = [w for w in inside if "Сожму в паузе" in (w.title or w.description or w.value or "")]
    print(f"context window scroll bars, last line ({theme}):", [(w.frame, w.value) for w in scrollers], [w.frame for w in last])
    expect(last, f"the window does not say when it is compacted ({theme}): {words[:300]}")
    expect(not scrollers, f"the window scrolls, its last line under a scroll ({theme}): {[(w.frame, w.value) for w in scrollers]}")


def check_agents_limit_rings(machine, check_dir, lab):
    """Every account's limits in the chat's head as rings (12-07, page 31 «1», task 40): the main account's, pers2's —
    its week used up — and Codex's, in the order of the settings, the chat's own (the main one) selected; «Лимит N%»
    said aloud; a click, the tiles of every account. Dark; `plugins.agents-limit-rings-light` the same in light."""
    _limit_rings(machine, check_dir, lab, True)


def check_agents_limit_rings_light(machine, check_dir, lab):
    """`plugins.agents-limit-rings` with uDeck light."""
    _limit_rings(machine, check_dir, lab, False)


def check_agents_limit_rings_english(machine, check_dir, lab):
    """`plugins.agents-limit-rings` with uDeck in English: «Main» and its «M», «Limit N%» (12-07: «я хотел бы и англ»)."""
    _limit_rings(machine, check_dir, lab, True, english=True)


def _two_more_accounts(machine):
    """pers2, its week used up, and Codex signed in: three accounts for the rings and the letters."""
    machine.ssh.run(
        "mkdir -p ~/.claude-pers2 && printf '%s' '{\"oauthAccount\": {\"emailAddress\": \"lab@example.com\"}}' > ~/.claude-pers2/.claude.json"
        " && printf '%s' '{\"five_hour\": {\"utilization\": 40}, \"seven_day\": {\"utilization\": 100}}' > ~/.claude-pers2/fake-usage.json",
        "a second account, pers2")
    home = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip()
    machine.ssh.run(f"mkdir -p ~/lab-chat ~/.codex && cp {shlex.quote(str(AGENTS_ROOT))}/Tests/fake-codex.py ~/lab-chat/fake-codex.py"
                    " && printf '{}' > ~/.codex/auth.json",
                    "a stand-in Codex, signed in")
    return {"codex": f"{home}/lab-chat/fake-codex.py"}


def _limit_rings(machine, check_dir, lab, dark, english=False):
    theme = ("dark" if dark else "light") + (" english" if english else "")
    values = _two_more_accounts(machine)
    _look(machine, check_dir, lab, f"rings 0 open {theme}", dark, values, extra={"language": "en"} if english else None)
    machine.sleep(3)
    badges = [w for w in ui.walk(machine, f"the badges ({theme})", ui.PANEL) if w.frame and w.identifier == "row.status.badge.details"]
    print(f"badges ({theme}):", [(w.title or w.description, w.value, w.frame) for w in badges])
    rings = [w for w in badges if "✓" in (w.value or "")]
    expect(rings, f"no badge drawn as rings ({theme}): {[(w.title or w.description, w.value) for w in badges]}")
    ring = rings[0]
    said = ring.value or ""
    main, limit = ("Main", "Limit") if english else ("Основная", "Лимит")
    expect(said.split(", ")[0] == main + " ✓", f"the main account, the chat's, not first and selected ({theme}): {said}")
    expect("pers2" in said and said.rstrip().endswith("Codex"), f"not every account, Codex last ({theme}): {said}")
    expect((ring.title or ring.description or "").startswith(limit), f"not said aloud as «{limit} …» ({theme}): {ring.title or ring.description}")
    machine.screenshot(check_dir, f"rings 1 the head {theme}")
    machine.click(*_middle(ring.frame), f"the rings ({theme})")
    machine.sleep(1.5)
    machine.screenshot(check_dir, f"rings 2 the tiles {theme}")
    words = " | ".join(filter(None, (w.title or w.description or w.value for w in ui.walk(machine, f"the tiles ({theme})", ui.PANEL) if w.frame)))
    print(f"rings tiles ({theme}):", words[:500])
    expect(("this chat" if english else "этот чат") in words and "pers2" in words,
           f"a click does not show the tiles of every account ({theme}): {words[:300]}")


def check_agents_letters(machine, check_dir, lab):
    """Agents' Settings, «Аккаунты» (12-07, page 32, approved): a line an account Agents found — «Основная», pers2, Codex
    — with a field «Буква», the name's first letter in grey while empty; a letter written is kept as the setting
    `letters.pers2`. Dark; `-light` and `-english` the same in light and in English."""
    _letters(machine, check_dir, lab, True)


def check_agents_letters_light(machine, check_dir, lab):
    """`plugins.agents-letters` with uDeck light."""
    _letters(machine, check_dir, lab, False)


def check_agents_letters_english(machine, check_dir, lab):
    """`plugins.agents-letters` with uDeck in English: «Accounts», «Letter», «Main»."""
    _letters(machine, check_dir, lab, True, english=True)


def _letters(machine, check_dir, lab, dark, english=False):
    theme = ("dark" if dark else "light") + (" english" if english else "")
    values = _two_more_accounts(machine)
    _look(machine, check_dir, lab, f"letters 0 open {theme}", dark, values, extra={"language": "en"} if english else None)
    machine.sleep(3)
    ui.open_settings_and_wait(machine, f"opening uDeck's settings ({theme})", item="Settings…" if english else "Настройки…")
    ui.click(machine, "section.plugins", f"choosing Plugins ({theme})", ui.SETTINGS_WINDOW)
    ui.click(machine, "plugins.row.agents", f"choosing Agents ({theme})", ui.SETTINGS_WINDOW)
    ui.wait_for(machine, "plugin.agents.list.letters.main", f"waiting for «Аккаунты» ({theme})", ui.SETTINGS_WINDOW, seconds=20)
    ui.in_view(machine, "plugin.agents.list.letters.codex", f"the accounts in sight ({theme})", ui.SETTINGS_WINDOW)
    machine.sleep(1)
    machine.screenshot(check_dir, f"letters 1 the settings {theme}")
    inside = [w for w in ui.walk(machine, f"Agents' settings ({theme})", ui.SETTINGS_WINDOW) if w.frame]
    ids = [w.identifier for w in inside]
    words = " | ".join(filter(None, (w.title or w.description or w.value for w in inside)))
    print(f"letters ({theme}):", [i for i in ids if ".list." in i], words[-600:])
    expect(all(f"plugin.agents.list.letters.{a}" in ids for a in ("main", "pers2", "codex")),
           f"not a line for each account ({theme}): {[i for i in ids if '.list.' in i]}")
    section, label, main = ("ACCOUNTS", "Letter", "Main") if english else ("АККАУНТЫ", "Буква", "Основная")
    expect(section in words and label in words and main in words, f"not «{section}», «{label}», «{main}» ({theme}): {words[-400:]}")
    ui.click(machine, "plugin.agents.list.letters.pers2", f"pers2's letter ({theme})", ui.SETTINGS_WINDOW)
    ui.type_text(machine, "Q", f"writing pers2's letter ({theme})")
    machine.sleep(1.5)
    kept = machine.ssh.ask(f"cat {PLUGIN_SETTINGS} 2>/dev/null || true", "reading the plugins' settings").stdout
    print(f"kept ({theme}):", kept[:400])
    expect('"letters.pers2"' in kept and '"Q"' in kept, f"pers2's letter is not kept as letters.pers2 ({theme}): {kept[:300]}")
    machine.screenshot(check_dir, f"letters 2 written {theme}")


def check_limits_list(machine, check_dir, lab):
    """«Лимит N%» beside the context, and its list on a click, as tiles (12-05, the operator's «1» of the page of tiles:
    «1»): an account a tile, the chat's tinted with «· этот чат» by its name, its 5 hours and week with capitals, as
    everything standing alone (Q240 «1»; 12-06: «я же просил с большой»), pers2's week used up — 100% and «Исчерпана» —
    and Codex's tile last."""
    # A second account, its limits what the stand-in CLI says for it: its week used up.
    machine.ssh.run(
        "mkdir -p ~/.claude-pers2 && printf '%s' '{\"oauthAccount\": {\"emailAddress\": \"lab@example.com\"}}' > ~/.claude-pers2/.claude.json"
        " && printf '%s' '{\"five_hour\": {\"utilization\": 40}, \"seven_day\": {\"utilization\": 100}}' > ~/.claude-pers2/fake-usage.json",
        "a second account, pers2")
    home = machine.ssh.run('printf %s "$HOME"', "reading home").stdout.strip()
    # Signed in to Codex, as Agents reads its limits only then.
    machine.ssh.run(f"mkdir -p ~/lab-chat ~/.codex && cp {shlex.quote(str(AGENTS_ROOT))}/Tests/fake-codex.py ~/lab-chat/fake-codex.py"
                    " && printf '{}' > ~/.codex/auth.json",
                    "a stand-in Codex, signed in, whose limits are read too")
    _look(machine, check_dir, lab, "limits 0 open", True, {"codex": f"{home}/lab-chat/fake-codex.py"})
    badges = sorted((w for w in ui.walk(machine, "the badges", ui.PANEL)
                     if w.frame and w.identifier == "row.status.badge.details"), key=lambda w: w.frame[0])
    if len(badges) < 2:
        raise CheckFailed(f"{len(badges)} badges with a list among the status badges, not the context's and «Лимит»")
    # Which is «Лимит»: the one whose list says «этот чат» (their labels may read alike).
    words, inside = "", []
    for index, badge in enumerate(badges):
        machine.click(*_middle(badge.frame), f"the status badge {index + 1} of {len(badges)}")
        machine.sleep(1.5)
        inside = [w for w in ui.walk(machine, f"the list of badge {index + 1}", ui.PANEL) if w.frame]
        words = " | ".join(filter(None, (w.title or w.description or w.value for w in inside)))
        if "этот чат" in words:
            machine.screenshot(check_dir, "limits 1 the list")
            break
        machine.click(*_middle(badge.frame), f"the status badge {index + 1} closed")
        machine.sleep(1)
    else:
        machine.click(*_middle(badges[-1].frame), "the last status badge again, for the picture")
        machine.sleep(1.5)
        machine.screenshot(check_dir, "limits 1 no list found")
    tiles = [w for w in inside if w.identifier in ("row.group", "row.group.accent")]
    print("limits list:", words[:600])
    print("limits tiles:", [(w.identifier, w.frame) for w in tiles])
    expect("этот чат" in words, f"no badge's list says «этот чат»: {words[:300]}")
    expect(len(tiles) >= 3, f"the list is {len(tiles)} tiles, not one an account — the chat's, pers2's and Codex's: {words[:300]}")
    expect([w.identifier for w in tiles].count("row.group.accent") == 1, f"not one tile tinted as the chat's: {[w.identifier for w in tiles]}")
    expect("Неделя" in words and "неделя" not in words, f"the list's lines do not begin with a capital: {words[:300]}")
    expect("pers2" in words and "100%" in words and "Исчерпана" in words,
           f"pers2, its week used up, is not said so in the list: {words[:300]}")
    expect("Codex" in words, f"Codex's tile is not in the list: {words[:300]}")

def check_panel_tabs(machine, check_dir, lab):
    """Q280 «3»: the tabs stand in the band over the cards, beside the notch; each has a panel size of its own — one dragged, another's is as it was; another tab pressed, the panel takes its size and the tab stays under the pointer; kept when uDeck is started again."""
    _look(machine, check_dir, lab, "tabs 0 open", True, {})

    def seen(step):
        found = [w for w in ui.walk(machine, step, ui.PANEL) if w.frame]
        tabs = sorted((w for w in found if w.identifier.startswith("panel.tab.") and w.identifier != "panel.tab.add"), key=lambda w: w.frame[0])
        edge = {name: next(w.frame for w in found if w.identifier == f"panel.resize.{name}") for name in ("bottom", "left", "right")}
        size = round(edge["right"][0] + edge["right"][2] - edge["left"][0]), round(edge["bottom"][1] + edge["bottom"][3])
        print(f"tabs {step}: size {size}, tabs {[(w.title or w.description, [round(n) for n in w.frame]) for w in tabs]}")
        return tabs, edge, size

    tabs, edge, first = seen("one tab")
    expect(len(tabs) == 1, f"{len(tabs)} tabs, not one")
    expect(tabs[0].frame[1] + tabs[0].frame[3] <= 36, f"the tab is not in the band over the cards: {tabs[0].frame}")
    add = next(w for w in ui.walk(machine, "+", ui.PANEL) if w.identifier == "panel.tab.add")
    machine.click(*_middle(add.frame), "+, a new tab")
    ui.wait_for(machine, "panel.tab.name", "the new tab's name", ui.PANEL, seconds=5)
    machine.sleep(0.5)
    ui.type_text(machine, "Notes", "naming the tab")
    ui.press_return(machine, "keeping the name")
    machine.sleep(1)
    tabs, edge, size = seen("the new tab")
    expect(len(tabs) == 2 and size == first, f"a new tab: {len(tabs)} tabs, the panel {size}, not {first}")
    names = [tab["name"] for tab in json.loads(machine.ssh.run(f"cat {LAYOUT}", "the tabs' names").stdout)["tabs"]]
    expect("Notes" in names, f"the name typed into the new tab was not kept: {names}")
    machine.screenshot(check_dir, "tabs 1 the new one")
    x, y = _middle(edge["right"])
    machine.drag(x, y, x - 120, y, "the right edge 120 points in")
    machine.sleep(1)
    x, y = _middle(_handle_frame(machine, "bottom", "before the bottom"))
    machine.drag(x, y, x, y - 160, "the bottom 160 points up")
    machine.sleep(1.5)
    tabs, edge, second = seen("the new tab made small")
    machine.screenshot(check_dir, "tabs 2 made small")
    expect(abs(first[0] - second[0] - 240) <= 4 and abs(first[1] - second[1] - 160) <= 4, f"{first} dragged to {second}")

    for at, name, want in ((0, "the first tab", first), (1, "the second", second), (0, "the first again", first)):
        where = _middle(tabs[at].frame)
        machine.click(*where, name)
        machine.sleep(1.5)
        tabs, edge, size = seen(name)
        machine.screenshot(check_dir, f"tabs 3 {name}")
        expect(abs(size[0] - want[0]) <= 2 and abs(size[1] - want[1]) <= 2, f"{name}: the panel is {size}, not its own {want}")
        x, y, width, height = tabs[at].frame
        expect(x <= where[0] <= x + width and y <= where[1] <= y + height, f"{name} went from under the pointer: {where}, {tabs[at].frame}")

    app.quit_app(machine, "ending uDeck")
    app.launch(machine)
    machine.sleep(5)
    _open_the_panel(machine, "opening the panel again")
    machine.sleep(3)
    tabs, edge, size = seen("after a start")
    expect(abs(size[0] - first[0]) <= 2, f"after a start: {size}, not {first}")
    machine.click(*_middle(tabs[1].frame), "the second tab after a start")
    machine.sleep(1.5)
    tabs, edge, size = seen("the second after a start")
    expect(abs(size[0] - second[0]) <= 2 and abs(size[1] - second[1]) <= 2, f"its size was not kept: {size}, not {second}")


def check_panel_empty_space(machine, check_dir, lab):
    """A click on the open panel's empty space, right of its only card: the panel closes, as on a click past it, and a click on the card leaves it; with «Ничего не делает» chosen the same click leaves it open (Q274)."""
    _look(machine, check_dir, lab, "empty 0 open", True, {})

    def is_open(step):
        return any(w.identifier == "row.input.message" for w in ui.walk(machine, step, ui.PANEL))

    def beside_the_card():
        found = ui.walk(machine, "where the card ends", ui.PANEL)
        field = next(w for w in found if w.identifier == "row.input.message" and w.frame)
        edge = next(w for w in found if w.identifier == "panel.resize.right" and w.frame)
        return int((field.frame[0] + field.frame[2] + edge.frame[0]) / 2) + 30, int(field.frame[1] - 200)

    x, y = beside_the_card()
    machine.click(x - 450, y, "the card's own feed")
    machine.sleep(1)
    expect(is_open("after a click on the card"), "a click on the card closed the panel")
    machine.click(x, y, "the empty space beside the card")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "empty 1 closed")
    expect(not is_open("after a click on the empty space"), f"a click on the panel's empty space at {x}, {y} left it open")

    app.quit_app(machine, "ending uDeck to choose nothing for the click")
    _write(machine, SETTINGS, {"language": "ru", "theme": {"source": "manual", "manualIsDark": True}, "emptySpaceClick": "nothing"},
           "the click doing nothing")
    app.launch(machine)
    machine.sleep(4)
    _open_the_panel(machine, "opening the panel again")
    machine.sleep(3)
    x, y = beside_the_card()
    machine.click(x, y, "the empty space, nothing chosen for it")
    machine.sleep(1.5)
    machine.screenshot(check_dir, "empty 2 left open")
    expect(is_open("after a click that does nothing"), "with nothing chosen for it the click on empty space closed the panel")
