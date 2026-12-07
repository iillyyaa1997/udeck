# uDeck

> **uDeck is frozen at version 0.9.56** and no longer changes here. The code is open under the [Apache License 2.0](LICENSE): you may read it, take it and change it, naming the author. New versions of uDeck are developed separately.
>
> **uDeck заморожен на версии 0.9.56** и здесь больше не меняется. Код открыт по [лицензии Apache 2.0](LICENSE): его можно смотреть, брать себе и менять, указав автора. Новые версии uDeck развиваются отдельно.

A panel that lives at the top edge of your Mac's screen. Push the cursor up to
the middle of whichever screen you are on and it drops down; on a MacBook's
built-in display it grows out of the notch, on an external display it drops from
the same place. Inside are tabs, and in each tab a grid of windows you drag and
resize. One button fills the screen, the same button gives it back. Switch to
another application and it retracts on its own.

**Everything you see in it is a plugin.** uDeck itself is only the shell — the
window, the tabs, the grid, the settings and the plugin runtime. A fresh install
shows an empty panel and a way to add something to it. That is the design, not
a missing feature.

![The panel, open, with three example plugins in it](docs/panel.png)

A plugin is a folder with a manifest and an executable that prints JSON:

```sh
#!/bin/sh
echo '{ "rows": [ { "text": "Hello from a shell script." } ], "ttl": 30 }'
```

Any language, no SDK, no compiler. uDeck runs it on an interval and draws what
it prints.

* **[Writing a plugin](docs/writing-a-plugin.md)** — the walkthrough: an empty
  folder to something on the panel, in ten minutes.
* **[The plugin contract](docs/plugin-api.md)** — the reference: every field,
  every rule, every limit, and why each is there.

---

## Why

Most panels of this kind ship a fixed set of features — a media player, a
clipboard, a timer. None of them can show *your* processes, because they were
never built to. uDeck ships the platform instead: if you can write a shell
script that prints a number, you can put that number at the top of your screen.

## Status

Early. The shell works, the plugin runtime works, and the parts most likely to
be wrong are the ones that touch AppKit's window and pointer behaviour.
See the [changelog](CHANGELOG.md) for what exists.

## Requirements

**To run it:** macOS 14 or later, on Apple Silicon. No Xcode needed. The
release's uDeck.app is built for arm64 alone (`lipo -archs` says `arm64`);
`udeck-plugin`'s own archive, below, is universal.

**To build it:** the macOS 26 SDK, which means Xcode 26 or its command-line
tools. The panel's surface is `NSGlassEffectView`, the system's own glass, and
a type the SDK has never heard of cannot be compiled against however carefully
its use is guarded — `@available` decides what runs, not what exists. On
macOS 14 and 15 the same build falls back to a blur at runtime; it is only the
compiler that needs the newer SDK.

## Installing

1. Download `uDeck-<version>.zip` from the
   [latest release](https://github.com/iillyyaa1997/udeck/releases/latest)
   and unzip it.
2. Move `uDeck.app` to `/Applications`.
3. Open it. The first time, macOS refuses, because uDeck is not notarised
   ([a warning about signing](#a-warning-about-signing)):
   * on macOS 15 and later, press **Done**, open **System Settings → Privacy &
     Security**, scroll to the line about uDeck, press **Open Anyway** and
     confirm with your password or Touch ID;
   * on macOS 14, Control-click `uDeck.app` in Finder, choose **Open**, then
     **Open** again in the dialog.

   This is asked once; later launches open straight away.

uDeck has no Dock icon — only while its Settings window is open, so that ⌘-Tab
reaches it: push the pointer up to the middle of the top edge and the panel
drops down. From then on it looks for updates by itself once an hour,
and puts a new version in place by itself, restarting while the panel is away —
or, as you choose in Settings → General, downloads it ahead or only tells you, and
waits for you to press Update; a notification says a new version
([Updates](#updates)). What else it fetches is in
[What uDeck connects to](#what-udeck-connects-to-and-when).

## Building and running

```sh
git clone https://github.com/iillyyaa1997/udeck.git
cd udeck
swift build
.build/debug/uDeck
```

`Info.plist` is linked into the binary, so the bare executable already behaves
as a menu-bar-only application — there is no bundling step for development.
uDeck appears as a small item in the menu bar; that item is the way to quit it.

Then push the cursor to the top centre of your screen.

To run the tests:

```sh
swift test
```

To build a real application bundle:

```sh
Scripts/make-app.sh          # dist/uDeck.app, ad-hoc signed
Scripts/make-app.sh --dmg    # …and a disk image next to it
Scripts/make-app.sh --debug  # dist/uDeck-debug.app — its own bundle id, never updates itself
```

The debug bundle is a separate application on purpose. Two copies that share a
bundle identifier share one login item — whichever ran last owns it, and either
can switch it off for both — so a debug build that pretended to be uDeck would
quietly take the login item away from the copy you actually use.

## Installing plugins

Put a plugin folder in `~/.udeck/plugins/`, then open the panel and add it to a
tab. The folder is watched, so a plugin copied in appears by itself — there is
nothing to press. The four plugins in [`examples/`](examples) are a good place
to start:

```sh
mkdir -p ~/.udeck/plugins
cp -R examples/hello-card ~/.udeck/plugins/
```

To write one of your own, start from a plugin that already works, and run it
the way uDeck will:

```sh
udeck-plugin new my-first-plugin --author "Your Name"
udeck-plugin check --strict my-first-plugin
udeck-plugin run my-first-plugin
```

`udeck-plugin` comes inside uDeck.app: **Install command** under Settings →
Plugins links it into `~/.local/bin` — no administrator password — and it
updates with uDeck. **[Writing a plugin](docs/writing-a-plugin.md)** goes on
from there: a plugin you work on is linked in — `udeck-plugin link`, or **Link
a folder…** in Settings — and runs from where it is.

Without uDeck — on Linux, or on a Mac that does not run it — take the command
from a [release](https://github.com/iillyyaa1997/udeck/releases): from 0.6.1
on, each carries it for macOS (arm64 and x86_64 in one binary) and
for Linux (x86_64 and aarch64, static: nothing else to install), and
`SHA256SUMS` over them. Check the archive before you run what is in it:

```sh
version=X.Y.Z            # the release, without its v
platform=linux-x86_64    # or linux-aarch64, macos-universal
base=https://github.com/iillyyaa1997/udeck/releases/download/v$version
curl -fsSLO "$base/udeck-plugin-$version-$platform.tar.gz"
curl -fsSLO "$base/SHA256SUMS"
grep " udeck-plugin-$version-$platform.tar.gz\$" SHA256SUMS | sha256sum -c -   # on a Mac: shasum -a 256 -c -
tar -xzf "udeck-plugin-$version-$platform.tar.gz"
"udeck-plugin-$version-$platform/udeck-plugin" --version
```

Downloaded with `curl` it runs as it is. A copy a browser downloaded on a Mac
carries the quarantine mark, and macOS will not run an ad-hoc signed command
that has it until the mark is taken off (`xattr -d com.apple.quarantine
udeck-plugin`) — the same signing story as the application's, below.

In a plugin repository's CI, use the container image
`ghcr.io/iillyyaa1997/udeck-plugin` (linux/amd64, linux/arm64), **by the digest
the release names** — in its notes and in `udeck-plugin-image.txt` — not by its
tag:

```sh
docker run --rm --network none -v "$PWD:/repo:ro" \
  ghcr.io/iillyyaa1997/udeck-plugin@sha256:<digest> \
  udeck-plugin check-repo --repo /repo --strict
```

Run it on a checkout with its whole history: `--strict` requires it. Rule 18 —
a changed plugin's version goes up — compares HEAD with the commit before it.
`actions/checkout` fetches only HEAD unless told otherwise: there the rule
cannot be checked, and `check-repo --strict` exits 1 saying so (without
`--strict`, a warning, and 0). GitLab CI fetches a new project's last 20
commits, enough while the commit to compare with is among them. Give
`actions/checkout` `fetch-depth: 0`, and set `GIT_DEPTH: "0"` in GitLab CI.
`--base` and `--head` name the commits to compare when the clone holds them —
the target branch's tip, for a pull request — and do not stand in for the
history: a `--base` a shallow clone lacks fails a strict check (exit 1), and
makes the check without `--strict` exit 2.

A plugin repository pins the one release its CI runs in
`.github/udeck-plugin.lock` — its version, the sha256 of its archives and the
image's digest, read from the base of each change — and `udeck-plugin pin`
writes it, from the latest release or `--version X.Y.Z`; `pin --check` says
whether it is what its release has. What is in each asset, the lock file, and
how a CI reads it with nothing but `sed`, are in
[docs/plugin-repository.md](docs/plugin-repository.md#where-the-command-comes-from).
It also builds from this repository:
`swift build -c release --package-path Packages/UDeckPluginFormat --product udeck-plugin`.

`~/.udeck` can be moved with the `UDECK_HOME` environment variable.

## A warning about signing

Builds of uDeck are **ad-hoc signed**, not signed with an Apple Developer ID and
not notarised. macOS will refuse to open a downloaded build on the first
attempt. On macOS 15 and later the way through is **System Settings → Privacy &
Security → Open Anyway**, after that first refusal — Control-click → Open no
longer gets past it there; on macOS 14 Control-click → Open still does
([Installing](#installing)). A binary you built yourself has no such problem.

Notarisation is intended but not paid for yet. Nothing about the architecture
changes when it arrives — only the build step.

uDeck is **not sandboxed**, and cannot be: plugins run commands. A plugin runs
as you, with everything you can do; the permissions in its manifest are a
declaration uDeck shows you before it runs, not a wall around it, and uDeck
hands plugins no secrets. What that means for plugin trust is spelled out in
[the permissions section of the plugin API](docs/plugin-api.md#permissions) and
in [SECURITY.md](SECURITY.md) — please read it before installing a plugin
somebody else wrote. A plugin also runs as you outside uDeck's gates: this
ad-hoc signed build runs with library validation off, so nothing stops a
plugin from changing uDeck itself; the Keychain keeps uDeck's tokens from a
plugin's direct reads, not from that. A plugin marked **Verified** in the catalogue is one a
maintainer of the official repository read before merging it; that is not the
same as safe.

## What uDeck connects to, and when

uDeck goes on the network by itself for two things, both **on from the first
launch**, both with a switch that turns them off — and for each source of
plugins you add yourself, a third. Nothing else. The first two send no
account, identifier, cookie or list of what you have installed; a source sends
only the token you gave for it, to its own host.

**Its own updates**, through [Sparkle](https://sparkle-project.org). uDeck asks
`https://udeck.unicorns.place/appcast.xml`
whether there is a newer version: straight after launch when it has not asked
in the last hour — so on the very first launch too — and then about once an hour
while it runs, except while an update it downloaded waits for Update or for its
restart. The answer appears in Settings → General. What that question
finds depends on **When a new version is out** there:

- **Download and install it by itself** (as uDeck ships): downloaded, its
  signature checked, and put in place by itself — uDeck restarts into it as soon
  as nothing of its own is under way: the panel away, Settings not in use, no
  Sign in, plugin install or card action running; your plugins, windows and
  settings kept. Settings left open counts as in use for three minutes after it
  was last touched — thirty with a form open in it — and while it is in front of
  you; a window forgotten open does not hold the update, and opens again where
  it was after the restart.
- **Download it ahead and wait for Update**: downloaded and checked at once, and
  **Update** only restarts. A newer version than the one downloaded is found
  after Update, or after uDeck quits, when the download is put in place.
- **Only tell me**: nothing is downloaded until you press **Update**, and the
  hourly question goes on — a newer version is found at the next one.

**Send a notification about a new version** (on as uDeck ships) says it in
macOS's own notification, once for each version: found, with **Update** and
**Later**; downloaded, the same; or, after a restart into it by itself, that
uDeck updated. macOS asks whether uDeck may send notifications the first time it
has one to send; clicking one opens Settings → General, where **What's new**
opens the release's page. Until uDeck is signed with a Developer ID, macOS lets
it use only its older notification API, through which it does not tell uDeck
whether you said no: System Settings → Notifications → uDeck is where that is. **Check for updates automatically** turns the hourly
question off, and **Check now** still asks when you press it — and, when the
choice above downloads, downloads what it finds at once and waits for Update.
Sparkle's system profile is not sent.

**The official plugin catalogue**, from
[`github.com/iillyyaa1997/udeck-plugins`](https://github.com/iillyyaa1997/udeck-plugins).
uDeck reads it from `api.github.com` and `raw.githubusercontent.com`, anonymously:

* about five seconds after launch, unless it was read successfully in the last
  24 hours — the very first launch included;
* once every 24 hours while uDeck runs, and an hour after a read that failed;
* when Settings → Plugins is opened and the list is more than an hour old, and
  whenever **Check now** is pressed there;
* and when you press **Install**, **Update**, **Reinstall**, **Back to**,
  **Switch to verified** or **Earlier versions**, the files that needs — a
  fork's copy from the fork — so GitHub learns which plugin;
* and, after a read, the files of a **Verified** plugin that updates itself;
* and when you press **Look up** in **Install from a link…**, the pull request
  or the branch of that repository the link names, or the branch of a fork of
  it — whether it is one, asked of the fork first — its head, its listing and
  the manifests of the plugins there that are not the catalogue's — and, when
  you press **Install** there, that plugin's files, a fork's from the fork;
* and, in each read, for a plugin installed from a pull request or a branch
  that the catalogue does not have as it is, that pull request — where its head
  is, whether it was merged or closed — or that branch's head, a fork's asked
  of the fork; once the head
  moved, its listing and the plugin's manifest there, and, when the plugin
  changed there, one comparison with what is installed; and, once merged into
  `main`, the listing of the commit it was merged as. A read nobody asked for —
  at launch, the daily one, or the one an hour after a read that failed — asks
  none of these once fewer than ten of the hour's requests are left, and the
  plugin's row says since when it was not checked; **Check now** asks them.

*What changed* and *Open on GitHub* — *Open on* a GitLab's host, for a GitLab
project — open that host's pages in your browser; uDeck itself asks nothing for
them. A read is usually one or two requests, and one
more for each plugin installed from a pull request or a branch, each carrying
`User-Agent: uDeck/<version>` and the network address any request carries. **Verified
plugins update themselves**: after a read that finds a new version of one —
asking for exactly the permissions the installed one asks for — uDeck downloads
that plugin's files and puts it in place, its window and your permission
decision kept, and its row says *Updated by itself*. A new version asking for
different permissions, a plugin you changed or put a file of your own into, and
one you kept at an earlier version are only offered, for you to press
**Update**; nothing else is downloaded or installed by itself. A plugin
installed from a pull request or a branch — a fork's branch included, named
with its fork — is **Unverified** — on its row in
Settings, in the list it came from and on its card — asks before it runs, even
when it asks for nothing, and again whenever its code changes, and is never
updated by itself: its row offers what its pull request or branch has now,
with *What changed*, and says when a push rewrote that history or the branch
is gone. Once exactly that folder is merged into the repository, it
is **Verified** — nothing downloaded, nothing asked again — and updates as a
verified plugin does; merged with changes, its row offers the verified version,
and closed without being merged, its row says so and it keeps running. **Settings →
Plugins → Catalogue → Update verified and trusted plugins by themselves** turns that off,
and every update waits for a press. **Settings → Plugins → Catalogue → Official catalogue** turns all
of it off for the official repository: uDeck then makes no request to it, the
plugins you have from it keep running, and uDeck stops knowing about their
updates.

**Your sources.** A GitHub repository or a GitLab project you add yourself under
**Settings → Plugins → Sources** is read on the same schedule, until you
remove it, from its own host: the github.com API and raw host, or a GitLab's
`https://<host>/api/v4`, every file of it included, and its `/api/graphql` for
the manifests of a plugin's history. **Official catalogue** off does not stop
it. It is read anonymously, unless you give it a token under **Token…** — a
private one needs one — and then with that token, for that source only. A token
is pasted, or got by **Sign in with GitHub** or **with GitLab**: uDeck shows a
code, you enter it on `github.com/login/device` or your GitLab's
`/oauth/device`, and uDeck asks `github.com/login`, `gitlab.com/oauth` or your
GitLab's `/oauth` — when Sign in is pressed, and when a GitLab token is renewed
a minute before it ends; GitHub's do not expire — and nothing else there. Tokens
are kept in the Keychain, and each is bound to what it was checked against: it
is sent only to that host, never across a redirect, never to a raw host and
never once the source points at another repository or host, and it is never
written to a file or a log. A source's
plugins are **Unverified** — never Verified — and ask before they run whenever
their code changes, until you press **Trust…** on the source: then the plugins
of its default branch are marked **Trusted source: <name>**, keep your
permission decision for each version, and update themselves like verified
ones. That is the guarantee of whoever can merge into it, not uDeck's. **Sign
in** with github.com, gitlab.com or your own GitLab comes later.
What exactly is read, cached and counted against GitHub's limits is in
[docs/plugin-repository.md](docs/plugin-repository.md#what-udeck-fetches-and-when).

Plugins are another matter: a plugin is a program you installed, and it can
reach the network whenever it likes — see [Security](SECURITY.md).

## Updates

A release is a tag. `v0.2.0` on `main` builds, tests, signs and publishes the
archive and the update feed; the version in the tag has to match the one in
`Info.plist` or the release fails rather than shipping two different numbers.
The same release carries `udeck-plugin` — its archives, `SHA256SUMS`, and the
container image's digest, the image pushed to ghcr.io just before — all in one
`gh release create`, since a published release here can take no asset
afterwards. CI makes every one of them on each push, runs the image on both
of its platforms, and publishes nothing.

## What it costs to leave running

Measured on an M5 Pro, release build, with two plugins installed:

| | CPU | Memory |
|---|---|---|
| Panel away, cursor anywhere | 0.1 % of one core | ~55 MB |
| Panel away, cursor parked in the menu bar | 0.3 % of one core | ~55 MB |

Plugins do not run while the panel is away — opening it refreshes everything —
so an idle uDeck is a pointer check ten times a second and nothing else. That
is a setting if you want it the other way: **Keep running plugins while the panel
is away**, under Settings → Opening → Behaviour.

## Permissions

uDeck asks macOS for **nothing**. No Accessibility, no Screen Recording, no
Automation. Install it and it works.

What it actually uses, and why none of it prompts:

| What | Why it is free |
|---|---|
| A global monitor for pointer movement and clicks | AppKit gates *keyboard* monitoring behind Accessibility, not mouse events |
| `NSScreen.safeAreaInsets` and `auxiliaryTop*Area` for the notch | public API since macOS 12 |
| `NSWorkspace` activation notifications | public, no permission |
| `CGWindowListCopyWindowInfo` bounds, to tell whether the frontmost app is fullscreen | window *titles* need Screen Recording; bounds and owners do not, and uDeck never reads a title |
| Carbon's `RegisterEventHotKey` for the keyboard shortcut | it asks the window server to deliver *one* combination to this process — unlike `NSEvent.addGlobalMonitorForEvents(matching: .keyDown)`, which sees every keystroke on the machine and needs Accessibility |

If that last one ever did become restricted, the effect would be that the
fullscreen check stops working — not a permission prompt. The panel opens over
fullscreen applications anyway by default, so the visible difference would be
none; the check exists so that the behaviour can be turned off.

The one feature that would need Accessibility — listing and switching between
running applications — is described in the plugin contract and deliberately not
implemented.

## Contributing

Yes, please — see [CONTRIBUTING.md](CONTRIBUTING.md). Contributions are accepted
under a [contributor licence agreement](docs/cla.md).

## Licence

[Apache-2.0](LICENSE). Copyright 2026 Ilya Volkov.
