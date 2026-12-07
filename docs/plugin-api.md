# The uDeck plugin contract

This is the reference. If you are writing your first plugin, start with
**[the walkthrough](writing-a-plugin.md)** and come back here for the detail.

uDeck ships no content of its own. The panel, the tabs and the grid are the
whole application; everything inside a window comes from a plugin. This document
is the contract between the two.

It is a stable, versioned contract. If you write a plugin against `api: 1` it
will keep working in later versions of uDeck, or uDeck has a bug. See
[Versioning](#versioning) for exactly what that promises.

---

## The shortest possible plugin

Make a folder, put two files in it, and drop the folder into `~/.udeck/plugins/`.

```
~/.udeck/plugins/hello/
├── manifest.json
└── hello.sh          (chmod +x)
```

`manifest.json`:

```json
{
  "id": "hello",
  "name": "Hello",
  "version": "0.1.0",
  "api": 1,
  "kind": "poll",
  "run": ["./hello.sh"],
  "interval": 5,
  "timeout": 2
}
```

`hello.sh`:

```sh
#!/bin/sh
echo '{ "rows": [ { "text": "Hello from a shell script." } ], "ttl": 30 }'
```

That is the whole thing. uDeck runs `hello.sh` every five seconds, reads the
JSON object it printed, and draws it. The script can be written in any language:
uDeck executes a file and reads its standard output, and has no opinion beyond
that.

A working example of every row type lives in
[`examples/hello-card`](../examples/hello-card).

---

## How a plugin is found

uDeck looks in `~/.udeck/plugins/` for folders containing a `manifest.json`, and
for links to such folders elsewhere ([linked folders](#linked-folders)).

**The folder name must equal the manifest's `id`.** The folder name is what the
operator sees, and the key under which their settings and permission decisions
are stored; letting the two differ would make an id collision silent.

**The folder is watched, so you do not have to tell uDeck you changed it.**
Copying a plugin in, taking one out, editing a manifest in place, adding a
translation beside it, `chmod +x` on a producer — each is noticed within about a
second and the list is re-read. Events are coalesced, so expanding an archive is
one re-read rather than one per file. The **Look again** button in the settings
screen stays, because a watcher is a thing that can fail quietly.

A folder that fails to load is not skipped — it appears in the panel with the
reason next to it. A plugin that simply never shows up is a support question; a
plugin that shows up saying `run.sh is not executable — try chmod +x` is a
five-second fix.

`~/.udeck` can be moved by setting `UDECK_HOME`. That is how uDeck's own test
suite runs against a throwaway directory. It is not the way to keep a plugin you
are writing in a repository: it moves all of uDeck's state with it — layout,
settings, grants, what was installed — and uDeck started from Finder or at login
is not started from your shell, so it is not handed a variable set there. The
way is a link — a [linked folder](#linked-folders).

### Linked folders

A link in the plugins folder, `~/.udeck/plugins/<id>` → a folder somewhere
else, is a plugin too: a folder you work on where it is — in a working copy,
under git — and uDeck runs from there. `udeck-plugin link <folder>` makes one
for an id nothing else has taken, and so does **Link a folder…** in Settings →
Plugins, the folder chosen in the system's folder panel. Only uDeck itself puts
a link where something already is — a plugin it installed, a folder of your
own, another link — with **Link a folder…**, and only after it has said what
becomes of what is there: deleted when it is exactly what uDeck installed,
moved to the Trash when it holds anything of yours, a link pointed at your
folder instead. A folder that is no plugin's — no manifest, one uDeck cannot
read, inside `~/.udeck` or around it — is refused, and the refusal says which.

* **The plugin is named after the link**, and its manifest's `id` has to be
  that name, as a folder's has to be the folder's.
* **Settings says it is linked.** Its row under Settings → Plugins is marked
  **Linked** and says where the link leads — or that uDeck does not follow it,
  with the reason above it — instead of **Verified** or **A folder of your
  own**, and **Remove** on it says first that only the link goes.
* **The link is followed one step**, to a folder outside uDeck's own. A link
  that leads nowhere, to a file, to another link, round in a circle, into
  `~/.udeck` (the plugins folder, the caches, the logs) or to a folder that
  holds `~/.udeck` is listed with that as its reason, and not run. Another
  link written with a `/` or a `/.` at its end is still another link.
* **What the folder holds is read as any plugin folder is.** A link *inside*
  it is what it always was: a command that resolves out of the folder is
  refused, for a linked folder as for any.
* **It is watched where it leads.** Editing the manifest or the producer there
  is noticed as it is in `~/.udeck/plugins`; pointing the link at another
  folder, or taking it away, is noticed too, and the next read follows it to
  where it leads now. A link that leads nowhere is read again with the plugins
  folder — when anything in it changes, or on **Look again**. A working copy
  is written into all the time — an editor saving, a build, `git` — and every
  change in it is a read of the plugins folder, which runs nothing by itself:
  only a plugin whose manifest, command or folder the read found changed
  starts its interval again, with what it found; every other plugin, this one
  too when nothing of it changed, runs when it was due.
* **What runs is the folder that was read.** uDeck reads where the link leads
  when it reads the plugins folder, and runs that folder until it reads again;
  your permission decision is held to the manifest's `version` there, as for
  any folder, so a link pointed at another folder with another version is
  asked about again.
* **Removing it removes the link**, and uDeck's own records of the plugin —
  its permission decision, settings, windows, cache and run log — and nothing
  else: the folder the link leads to is never deleted, never moved to the
  Trash and never written into. **Install** or **Replace…** from a catalogue
  over a linked plugin takes the link's place the same way: the link goes, the
  folder stays.
* **It is never in `installed.json`.** A linked folder is no install: there is
  no source, no commit, nothing to verify. A link uDeck puts in the place of a
  plugin it installed takes that plugin out of `installed.json` and goes in the
  way **Replace…** puts a download there — the copy that was there deleted
  when it is exactly what uDeck installed, moved to the Trash when it holds
  anything of yours; its windows, settings and permission decision stay.
* **It can keep a run log** — every run, on disk — while the run log is on:
  see [The run log](#the-run-log).

---

## The manifest

```json
{
  "id": "disk-space",
  "name": "Disk space",
  "version": "0.1.0",
  "api": 1,
  "kind": "poll",
  "description": "How much room is left on this machine's disks.",
  "author": "Your Name",
  "homepage": "https://example.com/plugin",
  "run": ["./disk.py"],
  "interval": 30,
  "timeout": 3,
  "permissions": {
    "exec": ["df", "open"]
  },
  "settings": [
    { "key": "warn_percent", "type": "int", "default": 85, "min": 50, "max": 99,
      "label": "Warn above" }
  ],
  "window": { "defaultWidth": 4, "defaultHeight": 3, "minWidth": 3, "minHeight": 2 }
}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Lowercase letters, digits and `- _ .`, 1–64 characters, matching the folder name. |
| `name` | yes | What the operator sees. One line: no line break, tab or other control character — see [One line](#one-line). |
| `version` | yes | Your plugin's version, as `MAJOR.MINOR.PATCH` — see [Versions](#versions). Changing it re-asks the permission question, unless a verified update asks for exactly the same — see [Permissions](#permissions). |
| `api` | yes | The contract version this plugin is written against. Currently `1`. |
| `minUDeck` | no | The oldest uDeck release that has everything your plugin uses, as `MAJOR.MINOR.PATCH` — see [Versions](#versions). Absent means any uDeck that speaks your `api`. |
| `kind` | yes | `poll` or `resident` (uDeck 0.9.1 and later); see [Runtime kinds](#runtime-kinds). |
| `run` | yes | The command, as an argument vector. Never a shell string. |
| `interval` | for `poll` | Seconds between runs. At least **1** — a producer is a whole process, and asking for one more often than that is a busy loop rather than a poll. |
| `timeout` | for `poll` | Seconds a single run may take. At least **0.05**, and shorter than `interval`. |
| `description` | no | Shown to the operator. One line, as `name` is. |
| `author`, `homepage` | no | Shown to the operator. |
| `permissions` | no | What the plugin needs. See [Permissions](#permissions). |
| `settings` | no | Values the operator can change, which uDeck renders a settings screen for. |
| `window` | no | Size hints in grid cells: `defaultWidth`/`minWidth` in columns (1–12), `defaultHeight`/`minHeight` in row units (1–24). A height past 24 is refused rather than quietly drawn as 24. |

### One line

`name` and `description` — in `manifest.json` and in every translation — are
one line of text each: no control character (U+0000–U+001F, which holds the
tab and the line feed; DEL, U+007F; U+0080–U+009F, which holds the line break
U+0085), and neither U+2028 LINE SEPARATOR nor U+2029 PARAGRAPH SEPARATOR.
They are what the operator reads in a catalogue row, in the plugin list and in
the sheet that asks whether to allow you; a line break splits the line they
sit on, and an escape sequence acts on the terminal that prints them — a CI
log, `udeck-plugin` itself. Every other character is yours: any script,
punctuation, emoji, spaces of every width.

The repository check holds a plugin to this under `--strict` — rule 20 in
[What a folder may contain](plugin-repository.md#what-a-folder-may-contain) —
and `udeck-plugin new` refuses a `--name` or a `--description` that breaks it.
uDeck loads such a manifest as it always has: refusing one now would break the
[`api: 1` promise](#versioning).

### How `run` is resolved

* `"./tool"` or `"sub/dir/tool"` — relative to the plugin's own folder, so a
  plugin can ship its own executable without knowing where it was installed.
  A relative path that climbs out of the folder is refused.
* `"/usr/bin/python3"` — an absolute path, used as given.
* `"python3"` — a bare name, looked up on uDeck's configured search path:
  `/usr/local/bin`, `/opt/homebrew/bin`, `/usr/bin`, `/bin`, `/usr/sbin`,
  `/sbin` by default. It is **Where to look for commands** under Settings →
  Plugins: add a folder (it goes first), remove one, move one up or down, or
  restore the defaults — from the next run, with no restart. It is kept as
  `pluginExecutableSearchPath` in `settings.json` in uDeck's folder, and
  `udeck-plugin run --home <uDeck folder>` reads it from there too. Only a
  folder written from `/` is looked in, and handed to your producer in `PATH`:
  `bin` or `~/bin` written into the file by hand is not — uDeck and your
  producer's shell would read it from two different folders, and nothing
  expands a `~` there — and Settings says so beside it. A list with no folder
  written from `/`, an empty one too, is the default.

The bare-name case deliberately does **not** use the `PATH` uDeck inherited.
uDeck can be started from Finder, from a shell or by `launchd`, each with a
different environment, and a plugin that works when started one way and fails
another is close to impossible to debug.

### Runtime kinds

`poll` — uDeck runs the command on an interval, reads one card from its standard
output, and the process exits. This is what is implemented today, and it is the
right shape for anything that reports state.

`resident` (uDeck 0.9.1 and later; say `"minUDeck": "0.9.1"`) — a long-lived
process whose card changes on its own and takes input: a conversation, an
event stream. uDeck starts it once its card is on the panel, it is switched on
and its permissions are allowed — whether or not the panel is out — and stops
it when any of that stops being true. If it exits, uDeck starts it again after
a pause that doubles each time it fails, up to a minute; a card resets the
count. It has no `interval` or `timeout`.

It outlives uDeck (uDeck 0.9.9 and later): the process runs in uDeck's helper,
`udeck-agentd`, and goes on while uDeck quits, crashes or updates; the next
uDeck takes it back and says `hello` again. What you print while uDeck is away
is not read — a card, a `notify`, a `pick` — so print the card again on
`hello`. Your standard input closes only when uDeck is done with you: your
card was taken off the panel, you were switched off, your permissions or your
settings changed. A uDeck that cannot have its helper runs you as before, as
its own child, and you go with it.

#### Talking to uDeck

One JSON object per line, both ways: uDeck writes events to the plugin's
standard input, the plugin prints messages on its standard output. Standard
input closing means uDeck is done with it: exit.

What the plugin prints:

```json
{"card": { "title": "Agents", "rows": [ … ] }}
{"notify": {"id": "s-41", "title": "Waiting for you", "body": "Wants to run make"}}
{"pick": {"id": "new", "prompt": "Choose the folder to work in"}}
{"notify": {"id": "s-41", "title": "Waiting for you", "body": "Wants to run make",
            "actions": [{"id": "allow:r7", "text": "Allow"}, {"id": "deny:r7", "text": "Deny"}],
            "reply": {"button": "Reply", "placeholder": "Message"}}}
{"notify": {"id": "s-41", "title": "Done", "body": "The tests pass",
            "sound": {"mode": "major", "root": "D4", "motif": [1, 5], "timbre": "felt", "tempo": 96, "state": "done"},
            "views": ["4F2A…"]}}
{"unnotify": {"id": "s-41"}}
{"card": { … }, "view": "4F2A…", "keep": "s-41", "name": "Fix the badge"}
{"show": {"view": "4F2A…"}}
```

* `card` — the whole card as it is now, every time, never a change to the last
  one. Print it when something changed, not on a timer. uDeck draws at most ten
  cards a second and the newest wins, so printing faster only costs you.
* `notify` — a macOS notification. Clicking it shows the panel and sends a
  `notification` event with the same `id`. It may carry up to three buttons,
  `actions`, and a field to write a reply in, `reply` — the button that opens
  it and what it says while empty (uDeck 0.9.9 and later). macOS draws them:
  on a banner they show when the pointer is over it. A button pressed or a
  reply sent comes as a `notification` event with `action` or `text`, and
  nothing opens: an answer, given where it was asked. It may carry a sound of
  its own, `sound` (uDeck 0.9.40 and later): a short motif uDeck
  synthesizes and plays instead of macOS's sound — the same motif for the same
  thing, so that a person learns whose it is. `mode` is one of `major_pent`,
  `minor_pent`, `major`, `lydian`, `dorian`, `mixolydian` and `minor`; `root`
  the tonic, `F4`, `Bb4` or `C#5`, of octaves 2 to 6; `motif` two to four steps
  of the mode, 1 being the tonic, one past the mode the octave above, 0 and
  below under the tonic; `rhythm`, optional, each step's length in beats;
  `timbre` one of `marimba`, `kalimba`, `felt`, `musicbox`, `softsynth` and
  `pluck`; `tempo` beats a minute, 60 to 240; and `state` how it ends — `done`
  settles on the tonic below, `waiting` leaps up and knocks twice, a little
  louder. A value uDeck cannot use is brought into range or replaced; a
  `sound` it cannot read at all is no sound of its own, never the notice
  lost. `sound` may instead name one of uDeck's own, in its own timbre:
  `"done"`, `"waiting"`, `"pause"` (paused at a limit) or `"error"`. A notice
  with neither sounds uDeck's done when it has no `actions`, its waiting when
  it has. uDeck plays none when the person turned the sounds of its
  notifications off in System Settings, or chose «Тихо» in its menu; a uDeck
  before it ignores the field, and macOS plays its own. `views` (the same release) names the places that show what the notice
  is about, each a `view` from `hello`: while one of them is in front of the
  person — a card on its cell with the panel open at its tab, a whole tab
  the panel shows, a window of its own that is seen — and the person has
  touched the keyboard or the pointer within a minute, the notice comes
  silent, its own sound and macOS's alike. Name none, and it sounds as ever.
* `unnotify` — the notification `id` is not wanted any more, answered on the
  card: it leaves Notification Centre, its buttons with it.
* `pick` — ask for a folder; the answer comes as a `folder` event.
* `view`, `keep` and `name` beside a `card`, and `show` — the card's places,
  below (uDeck 0.9.9 and later).

A line uDeck does not understand is logged and ignored, never fatal.

What uDeck writes:

```json
{"event":"hello","language":"ru","size":{"columns":6,"rows":4}}
{"event":"size","size":{"columns":8,"rows":6}}
{"event":"select","id":"s-41"}
{"event":"press","id":"allow:req-7"}
{"event":"submit","row":"message","text":"Look at the folder"}
{"event":"folder","id":"new","path":"/Users/me/Workspace/app"}
{"event":"notification","id":"s-41"}
{"event":"notification","id":"s-41","action":"allow:r7"}
{"event":"notification","id":"s-41","text":"Run the tests first"}
{"event":"choose","row":"head","menu":"session","option":"s-42"}
```

* `hello` — first, and again after each restart — yours, or uDeck's: the
  card's size in grid cells and uDeck's language. Draw for that size: a small
  card wants less on it, and print the card on every `hello`, even one the
  same as the last you printed. From uDeck 0.9.52 it also
  says `rows`, the row types that uDeck draws: an older uDeck draws a row it
  does not know as a line saying so, so send a newer type — `group`, `note` —
  only to a uDeck whose `rows` names it. From uDeck 0.9.53 it says
  `fields` too: the fields of rows that came after 0.9.52, as `row.field` —
  `menu.section` — each to be sent only to a uDeck that names it.
* `size` — the card was resized, or shown somewhere else. The person can show
  any card as a whole tab of the panel, in a window of its own or in a mini
  window above every other (uDeck 0.9.8 and later): the size is then that
  place's, in the same grid cells, so a card drawn for its size looks right
  wherever it is. A mini window is about three rows high.
* `select` — a chip was chosen; `press` — a button was pressed (an `ask` answer,
  an `input`'s Stop); `submit` — text was sent from an `input` row, with
  `files` — absolute paths — when the row takes files and some went with it
  (uDeck 0.9.17 and later; the text may then be empty).
* `folder` — the answer to a `pick`; `path` is absent when the person cancelled.
* `choose` — an option of a menu was chosen (a `bar`'s menu or button, an
  `input`'s picker): the row's `id`, the menu's or button's `id`, the option's
  `id` (uDeck 0.9.4 and later).
* `link` — a link in a feed that is not a web page's was clicked: the link
  as `text`, and the modifier keys held as `keys` — `command`, `option`,
  `shift`, `control` (uDeck 0.9.27 and later). Agents opens a `file:` link in
  the editor, ⌘ in Finder, ⌥ in Quick Look.
* `suggest` — a searched tab of an `input`'s suggestions wants items for
  what is typed: the row's `id`, the tab as `id`, the query as `text` (uDeck
  0.9.25 and later). Answer with the card, the items in `suggest.found`.
* `closed` — a place of the card's own was closed (below).
* `settings` — the person changed one of your settings while you run: every
  setting as it is now, in `settings`, each value as JSON (uDeck 0.9.32 and
  later). The environment you started with says them too; this is what
  changes after.
* `preview` — Settings shows a group of your settings that asks for a
  preview: the group as `id`. Answer with `{"preview":{"group":…,"card":{…}}}`
  — see [Settings in groups](#settings-in-groups-with-a-preview).
* `drop` — an option of a menu was dragged onto a group whose heading says
  `drop` (uDeck 0.9.37 and later): the row's `id`, the menu's `id`, the
  option's `id` and the group's name as `id`.
* `move` — a menu's group heading was dragged onto another group whose heading
  says `drop` (uDeck 0.9.39 and later): the row's `id`, the menu's `id`, the
  moved group's name as `id` and the group it goes before as `to` — the
  person's own order of the groups, for the plugin to keep and send back.
* `feed` — the person scrolled your `feed` (uDeck 0.9.37 and later), `at`:
  `top` — to its top, and `id`, the first entry drawn, says `before` that
  some come before it: send a page of them; `middle` — away from the newest
  entry: keep the entries you send starting where they start, adding new ones
  after them without dropping any above, or what is read moves under the
  eyes; `bottom` — back at the newest: send the newest alone again. Told once
  for each place they reach, and only of the person's scrolling. uDeck 0.9.43
  adds `last`, the last entry drawn, and with it draws a feed whose newer
  entries are held back too (an entry's `after`): `bottom` with a `last` that is
  not your newest asks for what comes after it, and `bottom` without `last`
  for the newest. An older uDeck never says `last`: send it none held back.

#### Each thing in a place of its own

A card that shows one of several things — one conversation among many — can
show a different one in each place its card is in: a window of it on one tab,
another on another tab (uDeck 0.9.9 and later).

```json
{"event":"hello","view":"4F2A…","place":"card","keep":"s-41","language":"en","size":{"columns":8,"rows":6}}
{"card": { … }, "view": "4F2A…", "keep": "s-41", "name": "Fix the badge"}
{"event":"hello","view":"9C07…","place":"mini","keep":"s-41","language":"en","size":{"columns":4,"rows":3}}
{"event":"closed","view":"9C07…","keep":"s-41","to":"4F2A…"}
```

* Every event names the place it is about, `view`; `hello` and `size` say
  where it is, `place` — `card` (a cell on the board), `tab`, `window` or
  `mini` — and `hello` what you kept there, `keep`. A plugin that ignores
  them is told of its first window only, as before.
* Name a place — print `view` or `keep` beside a card — and every other place
  your card is shown in gets a `hello` of its own. Print a card for each, with
  its `view`; a card without one is the card of your windows on the board.
* `keep` is a short string of your own, up to 1024 characters, saying what
  the place shows. uDeck keeps it with the place, across restarts, and hands
  it back in that place's `hello`. `name`, up to 200 characters, is what the
  place shows by name: its window's title, its tab's.
* The place menu moves the whole card — to a whole tab, a window of its own, a
  mini window — and its cell on the board says where it went and draws nothing
  else of it (0.9.54). uDeck 0.9.9 to 0.9.53 sent *the
  thing* a window showed to a place of its own and kept the card live on the
  board, two copies of it; a layout with such a place apart is read with the
  card moved there instead, its `keep` and frame with it.
* `closed` — a place of its own, left from such a layout, was closed. With
  `to`, the person asked for what it showed back on the board: show it in the
  place `to`. Without, it stays yours, shown nowhere.
* `show` — bring a place forward: its window, its mini window, its tab, or
  the panel at the tab of a window on the board. Show one thing in one place:
  when the person picks a thing another place shows, bring that place.

Settings reach a resident plugin as they reach any plugin, in its environment
(see [How settings reach your plugin](#how-settings-reach-your-plugin)); a
change of settings or permissions starts it again.

---

## The card

A `poll` plugin prints exactly one JSON object to standard output and exits.

```json
{
  "state": "warn",
  "title": "Disk space",
  "chip": "Backup 92 % full",
  "rows": [
    { "meter": { "value": 0.92, "label": "Backup",
                 "caption": "40 GB free of 500 GB", "state": "warn" } },
    { "kv": ["unreadable lines", "1", "warn"] }
  ],
  "actions": [ { "label": "Open Backup", "run": ["open", "/Volumes/Backup"] } ],
  "ttl": 120
}
```

| Field | Default | Meaning |
|---|---|---|
| `state` | `"ok"` | `ok`, `warn`, `crit` or `unknown`. Colours the card, and the island while the panel is away. |
| `title` | the manifest's `name` | Overrides the window title. |
| `chip` | none | A short badge next to the title. Keep it to a couple of words. |
| `rows` | `[]` | The body. See [Row types](#row-types). |
| `actions` | `[]` | Buttons. See [Actions](#actions). |
| `ttl` | the host's default (60 s) | **How long this card can be trusted.** See below. |
| `attention` | none | Something waits for the person (uDeck 0.9.10 and later): `{"count": 2, "ask": { an ask row }}`. The island says so — ears or a glow beside a notch, a glowing island without one, as the person chose in Settings → Look — and `ask`, if given, is shown first when the panel is peeked at, its buttons sent back as `press` as from the card. Leave it out when nothing waits. |
| `look` | none | How the card's conversation looks — its `feed` and its `input` field (uDeck 0.9.39 and later): `{"style": "reader", "background": "#1d2027 #f5f6f8", "field": …, "mine": …, "accent": …, "size": 14, "spacing": 1.6, "width": 70}`. `style` is `reader` (the answer as plain text with air between lines, the person's messages as soft plates on the right), `messenger` (bubbles on both sides) or `terminal` (marks on the left: `›` for the person, `✻` for the answer). A colour is `"#rrggbb"` for both the dark panel and the light one, or `"#rrggbb #rrggbb"` — dark, then light: `background` under the feed, `field` under the field, `mine` the person's messages, `accent` links, marks and the send button. `size` is the text's size in points (9–28), `spacing` the line height as a multiple of it (1–2.5), `width` an answer's longest line in characters (20–240). Every field may be left out; one uDeck cannot read is dropped and a number out of range brought into it. With no `look` the card follows uDeck's Look. |
| `side` | none | A rail of the things the card holds — a plugin's chats — on its left, from the title line down (uDeck 0.9.40 and later): `{"sections": [{"title": "Ждут тебя", "short": "ЖДУТ", "tone": "wait", "items": [{"id": "show:1", "text": "Сертификаты", "code": "Се", "color": "red", "mark": "wait", "note": "3 мин", "line": "…", "ask": { an ask row }, "selected": true}]}], "modes": [{"id": …, "label": "По состоянию"}], "mode": …, "buttons": [{"id": "new", "label": "Новый чат", "short": "＋"}], "search": "Найти чат", "next": "next", "board": "Все чаты"}`. uDeck draws it 42 points wide: each item a square saying its `code` (two letters; none — the first two of its `text`) on its `color` (a [group colour](#rows-that-take-input-resident-plugins)), a small `corner` letter on `cornerColor`, its `mark` — `run` ✻, `wait` an orange dot, `idle` a grey one — and an outline when `selected`; a section's `short` over its squares (a word, or a group's letter on its `color`), a `folded` one under «＋N». Hovering a square says its `text` and `note` and draws its `ask`, answered there. The person drags the rail's edge to widen it, continuously, into a list — names and marks; wider, each one's `note` on the right, its `line` under the name, the buttons of its `ask` under that, the `modes` as a switch and the `search` field over it, which uDeck filters by `text` itself — up to half the card; narrower than 120 points it goes back to 42, a double-click on the edge goes between 42 and the last width, and uDeck keeps the width per window. A click on an item is `press` with its `id`; a button, a mode, a section's `button` and an ask's buttons are `press` with theirs; an item's `actions` are its right-click menu, each `press` with its `id`, as a menu option's; ⌥↓, the card in front, is `press` with `next` — the next one waiting. With a `board` — its title, «Все чаты» — ▦ at the rail's bottom opens a board over the card: a column a section, each item a card with its `line` or `note` and its ask's buttons, a folded section under «Ещё N»; a click on one is `press` with its `id`, and the board closes. From 0.9.54 (each named in `hello`'s `fields`, sent only to a uDeck that names it): a section's `pinned` puts a pin before its title, and uDeck heads the pinned sections — sent first — «Закреплённые», with a line after them; a section's `parent`, the `title` of another, makes it a part of that one: drawn right after its items, indented, under a smaller heading, its items counted in that one's — one level, a part of a part being a section of its own, and on the board its column says «parent › title»; a section's `actions` are its heading's right-click menu, each `press` with its `id`; an item's `pinned` puts a pin before its name. Lenient like `look`: a field uDeck cannot read is dropped, an item with no `id` or `text` left out. |

Anything printed to standard **error** is the producer explaining itself, and
uDeck keeps it: the last 64 KiB of every run's — the end, which is where an
error is — with the plugin's last run, whatever it came to, a card as much as a
failure. Settings shows the end of the last run's on the plugin's card
(Settings → Plugins → Installed), whatever the run came to — its last eight lines, and at most 800
characters of them, with how many bytes came before what uDeck kept; for a
[linked folder](#linked-folders) whose run log is on, every run's goes into the
[run log](#the-run-log). It never counts toward the output limit and never
stops a run: write as much as you need, knowing that only the end of a long one
is kept.

### `ttl` is the most important field

Past `ttl`, uDeck dims the card, marks it, and says when it last spoke. Past
three times `ttl`, it hides the values entirely and shows `unknown`.

This exists because **"the source is quiet" must look like neither "everything
is fine" nor "everything is broken".** Plenty of real sources go quiet on
purpose — a daemon that exits when the last session closes, a backup that runs
only overnight. A panel that cried wolf every night would be ignored within a
week, and an ignored panel is a dead one. Equally, a stale number shown as if it
were current is how a real outage hides inside a green signal.

| Past `ttl` | Past three times `ttl` |
|---|---|
| ![A card past its ttl, dimmed and dated](card-stale.png) | ![A card long past its ttl, values hidden](card-silent.png) |
| The values are still there, dimmed, with the time they were produced. | The values are gone. Only when they last existed is shown. |

So: set `ttl` to roughly how long your data stays true, not to your `interval`.

**A resident plugin's card does not age while its process runs** (uDeck 0.9.3
and later). It prints its card when something changes, and an idle
conversation is quiet for hours; that quiet is not a source gone away. With no
`ttl` of its own its card stays as it is while the plugin runs, and ages from
its last card like any other once the process exits. A `ttl` the plugin sets
still holds.

**A run that fails while the card is still within its `ttl` is said on the card
at once.** The values stay — they are still current enough to show — and an
amber dot goes beside the card's name, with one line under the values: *Last
run failed at 21:04: the producer exited with status 3* and *showing values
from 21:03*. A card printed before a run went past its `timeout` says it too,
its values from that run. It goes with the next run that prints a card; the
whole standard error of the run is in Settings. Past `ttl`, the card says it as
the table above does.

And the corollary for your own producer: **idle is not broken.** If there is
genuinely nothing happening, say so calmly — `"state": "ok"` with a row that
says as much. Reserve `unknown` for "I could not find out", and put the reason
in the card.

### Row types

Every row is an object with **exactly one** key naming its type. A row with two
type keys is an error, not a guess, and uDeck will say so rather than pick one.

```json
{ "text": "a plain line" }

{ "kv": ["label", "value"] }
{ "kv": ["label", "value", "warn"] }          // the third element tints the value

{ "meter": { "value": 0.32, "label": "week", "caption": "32%", "state": "ok" } }
                                               // value is 0…1 and is clamped
{ "meter": { "value": 0.27, "label": "Context", "caption": "249k of 1M", "parts": [
    { "value": 0.232, "label": "Conversation", "note": "232k", "tone": "warn" },
    { "value": 0.009, "label": "Skills", "note": "9k", "tone": "info" } ] } }
                                               // uDeck 0.9.32: a bar made of parts, each
                                               // its share of the whole, said under it
{ "meter": { "value": 0.7, "label": "5 hours", "caption": "70%", "inline": true } }
                                               // uDeck 0.9.47 and later: the label, the bar and
                                               // the caption on one line, in the card's own
                                               // text, the captions lined up on the right —
                                               // a list of like measures; an older uDeck
                                               // draws it as any meter. From the release
                                               // after 0.9.50 its bar is thin and soft —
                                               // green, yellow for `warn`, red for `crit` —
                                               // and one at 1 and `crit` is spent: an empty
                                               // pink track, its caption pink
{ "group": { "accent": true, "rows": [ … ] } }  // 0.9.52: rows on a tile of
                                               // their own, a faint ground and rounded
                                               // corners, tinted blue with `accent` — one of
                                               // several like things, as an account and its
                                               // limits; a group in a group is its rows alone
{ "figure": { "text": "65%", "note": "645k of 1M" } }
                                               // the release after 0.9.54: a big figure and a
                                               // word after it — what a window of details is about
{ "heading": "How it grew" }                   // the release after 0.9.54: a small heading over
                                               // what follows
{ "actions": { "items": [ { "id": "compact", "text": "Compact", "mark": "↓", "tone": "info",
                            "note": "Same topic", "tag": "Now", "now": true } ] } }
                                               // the release after 0.9.54: things to do, a slim
                                               // line each — a sign in a tinted square, what it
                                               // is, when it is for on the right; one `now` is
                                               // blue with its `tag`. A click sends `press`
{ "facts": { "items": [ { "label": "Cache", "value": "Warm", "note": "60 more min", "tone": "ok" } ] } }
                                               // the release after 0.9.54: facts as tiles, two
                                               // to a line — a small label, the value in its
                                               // tone, a word under it
{ "spark": { "values": [10, 30, 65], "style": "area", "top": 100,
             "limit": { "value": 85, "text": "Compacted at 85%" }, "forecast": { "value": 85, "text": "≈ 4 turns" } } }
                                               // the release after 0.9.54: an area, not bars;
                                               // `top` the chart's top, `limit` a dashed line
                                               // with its words, `forecast` dotted from the last
                                               // value to the right edge. A uDeck before it
                                               // draws the values as bars
{ "note": { "text": "the week ends in 19 h", "tone": "warn", "dot": true } }
                                               // 0.9.52: a short line of
                                               // small text in its tone (dimmed without one),
                                               // a dot of the tone before it with `dot`

{ "list": [
    { "text": "u-pilot", "note": "1d15h", "icon": "wait", "state": "warn" },
    { "text": "print-lab" }
  ] }

{ "spark": [30, 52, 41, 68] }
{ "spark": { "values": [30, 52, 41], "caption": "last hour" } }

{ "table": { "columns": [ {"title": "branch"}, {"title": "min", "align": "trailing"} ],
             "rows": [ ["release/1043", "12"], ["main", "8"] ] } }

{ "log": ["04:14 restic ok", "04:02 snapshot lock"] }
```

`icon` is a closed vocabulary: `ok warn crit wait run idle done pause info dot`.
It is closed on purpose — an open-ended icon name would let one plugin dress
itself up as a different application inside the panel.

`state` anywhere is one of `ok warn crit unknown`.

There is one further type, `canvas`, which is a plugin drawing its own content:

```json
{ "canvas": { "kind": "svg", "payload": "…", "height": 120 } }
```

It is **described by the format and not drawn by this version.** It appears as a
labelled placeholder. When it does arrive it will be drawn inside a frame uDeck
owns, so that a plugin drawing itself can never pass as something uDeck drew.

#### Rows that take input (resident plugins)

Four rows exist for a resident plugin's card (uDeck 0.9.1 and later). What the
person does with them goes back to the plugin as an event; uDeck draws them and
knows nothing of what they are for.

```json
{ "chips": [ { "id": "s-41", "text": "release notes", "selected": true },
             { "id": "s-42", "text": "tests", "state": "warn" },
             { "id": "new", "text": "＋ New" } ] }

{ "feed": [ { "id": "1", "role": "user", "text": "Look at the folder" },
            { "id": "2", "role": "tool", "text": "Bash  ls", "detail": "README.md\nSources" },
            { "id": "3", "role": "assistant", "text": "Two entries…", "streaming": true },
            { "id": "4", "role": "note", "text": "Resumed from history" } ] }

{ "ask": { "id": "req-7", "title": "Wants to use Bash", "detail": "make test",
           "buttons": [ { "id": "allow:req-7", "label": "Allow", "primary": true },
                        { "id": "deny:req-7", "label": "Deny" } ] } }

{ "input": { "id": "message", "placeholder": "Message — Return sends", "enabled": true, "stop": "stop" } }
```

* `chips` — a choice among things the plugin keeps; a click sends `select` with
  the chip's `id`. `selected` draws it chosen, `state` puts a dot on it.
* `feed` — a conversation or a running log, oldest first. `role` is `user`,
  `assistant`, `tool` or `note`; a `tool` entry's `detail` opens under it;
  `error` tints it; `streaming` marks text still arriving. Keep `id`s stable
  across cards: they are how the feed knows an entry it has already drawn. A
  card with a feed fills its window: the feed takes the room and scrolls, the
  rows under it stay in view.
* `ask` — a question with its answers as buttons; a click sends `press` with
  the button's `id`.
* `input` — a text field; Return sends `submit` with the row's `id` and the
  text, Shift-Return starts a new line. `enabled: false` greys it out; `stop`,
  when present, adds a Stop button that sends `press` with that id.
  `files: true` (uDeck 0.9.17 and later) lets files go with the text: dragged
  onto the field, pasted with ⌘V — a screenshot on the clipboard too — or
  chosen with 📎. They show above the text, each with ✕, and `submit` carries
  their paths in `files`; a pasted picture is written to a PNG file in uDeck's
  temporary folder first. A uDeck before it ignores the field and sends text
  only.
  `fill` (uDeck 0.9.19 and later) — `{ "id": "unsent-1", "text": "…" }` — puts
  text into the field once: after what is typed there already, on a line of
  its own, for the person to edit and send. A fill the field has had is not
  put there again, so a new fill takes a new `id` — after a restart too; keep it on
  the card until the person sends from the field: a uDeck up to 0.9.44 that
  restarts meanwhile puts it back, and one after it has the text still. A uDeck
  before it ignores it — say
  `"minUDeck": "0.9.19"` when the text must not be lost.
  `history` (uDeck 0.9.43 and later) — texts sent from the field before, newest first,
  50 at most: ↑ in an empty field brings back the last one, again the one
  before it, ↓ the later ones and at the end the empty field. Give the one
  shown's own when one field serves several conversations.
  `draft` (uDeck 0.9.45 and later) — whose the text in the field is, when
  one field serves several conversations: an id that stays a conversation's own,
  after your plugin starts again too. What is typed and not sent stays with it:
  the field has another's text with another's id, and this one's again with this
  one's, wherever the card is shown. Without it, the text is the field's. Either
  way uDeck keeps it, with its files, for 30 days, through a restart. A uDeck
  before it ignores the field.
  `suggest` (uDeck 0.9.25 and later) — what the field suggests: commands,
  skills, files. A list opens over the field when the person types a tab's
  `trigger` — at the start of the text only for a tab that is `start`, after a
  space anywhere otherwise — and from the «/» button by the field, ⌘/ (⌘⇧/ for
  a searched tab) and the field's own menu. ↑↓ move, Tab or a click puts the
  item's `text` in place of the trigger and what was typed after it, Return
  does too — and sends a `start` item typed whole, as a terminal does — and
  Escape closes the list. uDeck adds a tab of its own, *All*, of every tab not
  searched, with the `recent` ones — ids, newest first — on top while nothing
  is typed.

  ```json
  { "suggest": {
      "tabs": [ { "id": "commands", "title": "Commands", "trigger": "/", "start": true },
                { "id": "files", "title": "Files", "trigger": "@", "search": true } ],
      "items": [ { "id": "c:compact", "tab": "commands", "text": "/compact",
                   "detail": "free up context", "note": "claude" } ],
      "recent": [ "c:compact" ],
      "found": { "tab": "files", "query": "grid",
                 "items": [ { "id": "f:1", "tab": "files", "text": "@Sources/GridRows.swift",
                              "title": "GridRows.swift", "detail": "Sources" } ] } } }
  ```

  A tab that is `search` has its items found for each query rather than given
  whole: uDeck sends `{"event":"suggest","row":"message","id":"files","text":"grid"}`
  a moment after the person stops typing, and shows the card's `found` items
  once their `tab` and `query` are that. Up to 500 items, 100 found, 20 recent
  and 8 tabs are kept. A uDeck before it ignores the field.

uDeck 0.9.4 adds a fifth row, menus, and more to say in a feed:

```json
{ "bar": { "id": "head", "items": [
    { "title": { "text": "release notes", "tone": "run" } },
    { "menu": { "id": "session", "text": "", "selected": "s-41", "options": [
        { "id": "s-41", "text": "release notes", "group": "Open", "tone": "run" },
        { "id": "h-7", "text": "yesterday's tests", "group": "History", "note": "2 h ago" } ] } },
    { "tag": "Claude" },
    { "badge": { "text": "1", "tone": "wait" } },
    { "spacer": true },
    { "button": { "id": "new", "icon": "plus", "options": [
        { "id": "new:claude", "text": "Claude" }, { "id": "new:codex", "text": "Codex" } ] } } ] } }

{ "bar": { "id": "status", "items": [
    { "badge": { "text": "Working 0:42", "tone": "run", "icon": "run" } },
    { "badge": { "text": "context 14%", "tone": "info", "fill": 0.14 } } ] } }

{ "badge": { "text": "Working: 2 · Waiting for you: 1 · Ready: 4", "tone": "wait",
    "parts": [ { "text": "2", "tone": "run", "busy": true }, { "text": "1", "tone": "wait", "icon": "wait" },
               { "text": "4", "tone": "idle", "icon": "done" } ],
    "menu": { "id": "states", "text": "", "groups": [ { "name": "Waiting for you", "count": true } ],
              "options": [ { "id": "s-41", "text": "release notes", "group": "Waiting for you",
                             "note": "A question · 3 min", "tone": "wait" } ] } } }

{ "input": { "id": "message", "stop": "stop", "pickers": [
    { "id": "model", "text": "Opus 5.5", "icon": "model", "selected": "opus",
      "note": "Right away, in this session",
      "options": [ { "id": "opus", "text": "Opus 5.5" }, { "id": "sonnet", "text": "Sonnet 5.5" } ] } ] } }
```

* `bar` — a line of small things, left to right: a `title` (bold, with a dot
  of its `tone`), a `menu`, a `tag` (outlined), a `badge` (tinted by its
  `tone`; with `fill`, 0…1, it fills from the left like a battery; with
  `busy: true`, uDeck 0.9.24 and later, a ✻ turns before its text — still
  under Reduce Motion — so that something slow is seen to be going on; with
  `shorter`, uDeck 0.9.24 and later, a list of shorter forms of its text,
  longest first, uDeck shows the longest that fits the card and cuts the last
  one short when none does, rather than letting the text run past the card's
  edge — up to four are kept; with `details`, uDeck 0.9.32 and later, a
  list of rows — any a card has, up to 24 — that a click on the badge shows
  beside it: what a short badge stands for, said in full, with buttons that
  send their events as on the card; a badge among them shows none; from the
  release after 0.9.54 they are drawn in the proportional font; with
  `parts`, uDeck 0.9.39 and later, it is drawn as one capsule of up to
  four parts in place of its text — each `{ "text", "tone", "icon", "busy",
  "quiet" }`, tinted by its tone, its icon (or a turning ✻ for `busy`) in the
  tone's colour, a `quiet` one — a zero — faint, so the parts keep their
  places; the `text` is read aloud and is what an older uDeck shows; with
  `menu`, the same release, a click opens that menu — options, groups and
  all, as a bar's `menu` opens — and choosing sends `choose` with the menu's
  `id`; `details` are then not shown; with `rings`, the release after 0.9.55
  — sent only to a uDeck whose `hello` names `bar.badge.rings` in its
  `fields` — it is drawn as one capsule of up to eight rings in place of its
  text, one a thing, an account's limits: each `{ "text": "Л", "help":
  "Основная", "outer": 0.71, "outerTone": "warn", "inner": 0.12,
  "innerTone": "info", "selected": true, "note": "71%" }` — `outer` and
  `inner` two rings filled to their share (0…1) in their tone, an empty grey
  one where a share is not given, `text` (one or two characters) in them,
  `help` said on hover; the `selected` one outlined in blue and breathing
  softly — still with Reduce Motion — its `note` after the rings in the
  badge's `tone`; the `text` is read aloud and is what an older uDeck shows),
  a `button`
  (an icon, a `label` or both; a click sends `press` with its `id`, and with
  `options` it opens them as a menu and sends `choose`), and a `spacer`, after
  which everything sits at the right edge. From 0.9.52 a
  bar also takes a `mark` — `{ "text": "✳", "tone": "wait" }`, a sign in a
  small square tinted its tone: what kind of thing the line is about — and a
  `note`, `{ "text": "resets fri 04:00" }`, small text, dimmed or in its
  `tone`; an older uDeck leaves them out. With `divider: true`, uDeck 0.9.47
  and later, a thin line is drawn over the bar, from what comes before it — the
  heading of one of several like groups, an account in a list of accounts in
  a badge's `details`; an older uDeck draws the bar without it. The title gives way first when the
  card is narrow. A `title` followed at once by a `menu` is drawn as one
  button — the title, its dot and the menu's chevron — that opens the menu
  (uDeck 0.9.14 and later; before, only the chevron did). **A card whose first row is a `bar` has that bar drawn as its
  window's title line**, in place of the card's name — the window is still
  dragged by it.
* A menu — a `bar`'s `menu` item or one of an `input`'s `pickers` — shows its
  `text` (and `icon`) and opens its `options`: grouped under their `group`, in
  order, the one named by `selected` checked, each option's `note` after its
  text, the menu's `note` last. Choosing sends `choose`. An option may carry a
  `button` — `{ "id": "close:s-42", "label": "✕" }` — drawn at its end (uDeck
  0.9.14 and later): a click on it sends `press` with the button's `id`, not a
  `choose`, and the menu stays open; its `note` is said when the pointer rests
  on it (uDeck 0.9.37). An older uDeck draws the option without it.
* **A menu's `groups`** (uDeck 0.9.37 and later) give the headings of its
  options' groups more than a name: each `{ "name": … }` heads the options
  whose `group` is that name, with a `badge` — a letter or two in a rounded
  square of its `color` (`blue`, `green`, `orange`, `red`, `purple`, `pink`,
  `teal`, `brown`, `gray`) — the number of its options after the name with
  `count`, a quiet `mark` after them (`✦ Haiku`) — with `markNote`, uDeck 0.9.40 and later, said when the pointer rests on the mark — a `button` at its end — a
  plain sign such as `＋`, no background; a click sends `press` with its `id`
  and closes the menu — and `actions`, its right-click menu. An option may
  have `actions` too. An action — `{ "id": "rename:g1", "text": "Rename…" }` —
  sends `press` with its `id` and closes the menu; the ones with the same
  `group` go into a submenu of that name, where the first of them stands; one
  with the tone `crit` is drawn red, after a line. A group with `drop` takes
  the menu's options dragged onto its heading or its options: uDeck sends
  `{"event":"drop","row":…,"menu":…,"option":…,"id":"<the group's name>"}`
  and the menu stays open. An older uDeck draws the headings as names, with
  no right-click menus and nothing to drag, so let everything an action or a
  drop does be done some other way when `minUDeck` allows an older one.

  ```json
  { "id": "session", "text": "",
    "options": [ { "id": "s:1", "text": "PoP migration", "group": "Warren",
                   "actions": [ { "id": "move:1:g2", "text": "uDeck", "group": "Move to…" } ] } ],
    "groups": [ { "name": "Warren", "badge": "W", "color": "blue", "count": true, "mark": "✦ Haiku",
                  "button": { "id": "new:g1", "label": "＋", "note": "New chat in Warren" },
                  "actions": [ { "id": "rename:g1", "text": "Rename…" },
                               { "id": "drop:g1", "text": "Dissolve", "tone": "crit" } ] } ] }
  ```
* `input` with `pickers` is drawn as a panel: the text on top, the menus under
  it beside Stop and Send. While there is a `stop`, a spinner turns beside it.
* **A picker with a `panel`** (uDeck 0.9.35 and later) opens a panel of
  settings rather than a list: each row of `panel` is a menu of its own,
  named by its `text` and showing the text of its `selected` option, drawn by
  its `style` — none: the value, whose `options` open under the row; `levels`:
  the options side by side, one chosen; `switch`: two options, the first
  meaning on, a click choosing the other. Choosing in a row sends `choose`
  with the row's `id` as the menu's, as a picker of its own would. A row with
  `pin` (`true` or `false`) has a pin: a click sends `press` with
  `pin:<the row's id>`, and the plugin decides — listing that menu among the
  `pickers`, beside the panel's, or no longer. The picker's `marks`, up to
  four bar icons, are drawn after its text: what is on. With `settings` — the
  id of one of the plugin's `settingGroups`, or empty for its first — the
  panel ends with a link that opens uDeck's Settings on the plugin's page, on
  that group: where its defaults are. One level: a row's own `panel` is not
  drawn. A row's `section` (uDeck 0.9.53; `hello` names
  `menu.section` in its `fields`) begins a part of the panel: its heading is
  said above the row, with a line over it when rows come before — the chat's
  own settings, say, then those of new chats. An older uDeck draws the rows
  with no headings, so name such rows by what they are for when it does not
  say it. A picker with a panel needs no `options`. An older uDeck draws it as
  a plain picker with no options, so give it the panel's most-used rows as
  pickers of their own when `minUDeck` allows an older one.

  ```json
  { "id": "panel", "text": "Opus 5.5 · very high", "marks": ["browser"], "settings": "",
    "note": "The effort and Chrome: the session continues with them",
    "panel": [
      { "id": "model", "text": "Model", "pin": false, "selected": "opus",
        "options": [ { "id": "opus", "text": "Opus 5.5" }, { "id": "sonnet", "text": "Sonnet 5.5" } ] },
      { "id": "chrome", "text": "Chrome", "icon": "browser", "style": "switch", "selected": "on",
        "options": [ { "id": "on", "text": "on" }, { "id": "off", "text": "off" } ] } ] }
  ```
* A row that takes input keeps its identity from one card to the next by its
  `id`, so what is typed in a field stays when rows appear above it.
* A `feed` entry may carry `name` — a `tool` entry's operation, short, such as
  `Bash`: two or more tool entries in a row fold into one line, «4 actions ·
  Bash ×2, Read ×2», that opens to them — and `label`, a small line: above an
  `assistant` entry, who answered; under a `user` entry, its state (such as
  *queued*), the bubble drawn paler. A `user` entry's `files` (uDeck 0.9.23
  and later) — absolute paths — are drawn above it: pictures as pictures, one
  alone larger, any other file as its icon and name; a click opens them in
  Quick Look, the entry's files one after another. A uDeck before it draws
  the text alone. An `assistant` entry's `pages` (uDeck 0.9.42 and later) — absolute
  paths of `.html` files, six at most — are drawn under it as cards: the page's
  picture, title and path, made from the file with nothing fetched; a click
  opens it in a window of uDeck's. There the page has its scripts and the
  network, as in a browser, and reads its own folder only: nothing hidden in
  it, and as scripts and styles `.js`, `.mjs` and `.css` files alone. What is
  left open, knowingly: a key written in such a `.js` beside the page can be
  read by it and sent. An `assistant` entry's text is
  markdown: paragraphs, `-` and `1.` lists, `#` headings, fenced code, and
  inline emphasis, code and links. uDeck 0.9.27 and later draw more of it:
  lists nested by their indent, heading levels, fenced code with its language
  over it and a Copy button, `>` quotes, `---` rules and tables — a clean
  table where it fits the card, and where it does not, a list: each row's
  first cell as its title, the others in a line under it. An earlier uDeck
  shows those as their text. A link to a web page opens in the browser; any
  other link — a `file:` one, say, with `#L12` for a line — is the plugin's to
  open: uDeck sends `link` with it.
* A feed follows its newest entry while the person is at it, and stays where
  they read once they scroll up (macOS 15 and later). A long conversation need
  not be sent whole: give the first entry you send `before` — how many earlier
  ones you hold back (uDeck 0.9.37 and later) — and the feed says so at its
  top and asks for them with the `feed` event when it is scrolled there. With
  `more: true` there (uDeck 0.9.43 and later), earlier ones are to be had though you do
  not know how many; `after` on the last entry you send says how many newer ones
  you hold back while the person reads further up. Past
  its limit of 300 entries uDeck keeps the newest and counts the ones it left
  out in `before`. A feed whose entries are all new — another conversation
  shown — starts again at its newest entry.
* Tones are `run`, `wait`, `idle`, `ok`, `warn`, `crit` and `info`; bar icons
  are `plus`, `history`, `folder`, `model`, `effort`, `account`, `gear`, `run`,
  `wait`, `done`, `idle` and `info`, and `browser` (uDeck 0.9.35 and later).
  Both are closed sets, like the list icons.

Say `"minUDeck": "0.9.4"` when the card uses them.

On a `poll` plugin's card these rows are drawn, but nothing hears what the
person does with them.

A row type uDeck does not recognise is kept and rendered as a visible
diagnostic, not dropped. A hole in a card with no explanation is a bug report
waiting to happen.

### Actions

```json
{ "label": "Empty the cache", "run": ["./tools/purge"], "confirm": "Delete every cached file?" }
```

**uDeck runs the command, not your plugin.** That is what makes the `exec`
permission mean something: if the operator did not grant `exec` for that
command, the button does nothing and says why — in code your plugin does not
control.

Matching is literal. A grant for `df` permits the action `["df"]`, which uDeck
resolves on its own search path — and nothing else: not `/bin/df`, not
`/tmp/mine/df`, not `./df`. If your action runs a tool you shipped, declare the
path you will use (`"exec": ["./tools/refresh"]`) and run exactly that. The
operator then reads the path they are agreeing to rather than a name that could
mean any file on the machine.

The action's environment is built the same way a producer's is — a known search
path, a UTF-8 locale, and nothing carried over from however uDeck was started —
with fewer of uDeck's variables in it: `UDECK_API`, `UDECK_PLUGIN_ID` and
`UDECK_PLUGIN_DIR`, beside `PATH`, `HOME`, `LANG`, `LC_ALL` and `TMPDIR`. No
`UDECK_CACHE_DIR`, `UDECK_LANG`, `UDECK_APPEARANCE`, `UDECK_REFRESH_REASON` and
no settings: an action is a command the operator pressed, not a run that
answers with a card.

`confirm`, when present, asks the operator before running. Use it for anything
that changes something.

**An action may be ended when your plugin is updated or removed.** It runs in a
process group of its own, with standard input, output and error at `/dev/null`,
and it counts as running until everything in that group has ended. While your
plugin's folder is being replaced or removed, no action starts; one already
running is given as long as a poll could take — your `timeout` and a second and
a half — and then its group gets `SIGTERM`, a second later `SIGKILL`. uDeck
never swaps your folder under a running process. So an action that takes long
should leave things in a state it can resume from, and should not start work in
the background it expects to survive.

**The grant follows the version, and the manifest has to still be asking.** A
grant is decided against the `version` in your manifest, so bumping it re-asks —
except when uDeck replaces a **Verified** copy from the official repository with
another one asking for exactly the same permissions, which carries the decision
to the new version ([Updating](plugin-repository.md#updating)), and the same
for a copy of a source the operator trusted, between two copies of that source
— and an action runs only when the manifest on disk *now* declares `exec` for
that command. A decision is also held to the source of the copy it was made
for: the same id and version from another source asks again ([Consent for
unverified code](plugin-repository.md#consent-for-unverified-code)).
A copy from a branch or a pull request — code nobody verified — is decided
against its folder's content instead: every change to it asks again, under the
same version too, and so does a plugin of that kind that asks for nothing
([Consent for unverified code](plugin-repository.md#consent-for-unverified-code)).
The operator can trust a plugin's updates when allowing it: a later copy from
the same place asking for nothing more then runs without asking, a new version
or new content alike ([Trusted updates](plugin-repository.md#updating)). A version that drops a permission drops the buttons that used it, in
the same release rather than the next one the operator happens to reinstall.

**A relative path is resolved with symlinks followed, on both sides.** Declaring
`exec: ["./tools/refresh"]` means the file at that path inside your folder. If
it is a symlink pointing outside the folder, it does not run — the operator read
a path and agreed to it, and a name that can be repointed afterwards is not a
path they agreed to.

---

## Settings

A manifest can declare settings, and uDeck renders a settings screen for them.
Your plugin never has to ship a settings UI or invent a config file.

```json
{ "key": "list_rows", "type": "int", "default": 6, "min": 0, "max": 40,
  "label": "Sessions to list", "help": "0 shows the counts only." }
```

| `type` | `default` | Extra fields |
|---|---|---|
| `bool` | `true` / `false` | — |
| `int` | a number | `min`, `max` |
| `string` | a string | — |
| `enum` | one of the option values | `options`: `[{ "value": "x", "label": "X" }]` |
| `color` | `""`, `"#rrggbb"` or `"#rrggbb #rrggbb"` | none. A colour for the dark panel and one for the light (uDeck 0.9.39 and later), drawn as two wells with «Reset»; the value is the text a card's `look` takes, so a plugin hands it on as it is. `""` is none. |

`key` is lowercase letters, digits and underscores. `label` is what the operator
sees and must not be blank. A value the operator stored that no longer fits the
declared range is brought back into it on read, so tightening `max` in a new
version of your plugin does not break their settings.

### Settings in groups, with a preview

A plugin with many settings can put them in groups, each a tab of its own in
Settings, and start a heading within a group (uDeck 0.9.32 and later):

```json
"settingGroups": [ { "id": "context", "label": "Context", "preview": true } ],
"settings": [
  { "key": "editor", "type": "string", "label": "Editor", "default": "" },
  { "key": "badge", "type": "enum", "label": "Badge", "default": "tokens",
    "group": "context", "section": "The badge",
    "options": [ { "value": "percent", "label": "Percent" }, { "value": "tokens", "label": "Percent and tokens" } ] }
]
```

A setting with no `group` is in the first tab, «General». `section` is said
once, above the setting that has it, for it and the settings after it. A
group's `id` is lowercase letters, digits and underscores; there are at most
eight; a setting names one the manifest declares. A translation names them:
`"settingGroups": { "context": { "label": "Контекст" } }`, and a setting's
`section` beside its `label`.

With `"preview": true`, a resident plugin draws what the group's settings do.
While Settings shows the group, uDeck sends `{"event":"preview","id":"context"}`,
and again after every change of a setting — right after the `settings` event
that says it. Answer with a card, drawn beside the settings as on the deck,
and not to be pressed: a sample.

```json
{"preview":{"group":"context","card":{"title":"Sample","rows":[ … ]}}}
```

A plugin that is not running shows no preview; Settings says so.

### Settings a resident plugin fills itself

A setting for each thing your plugin finds as it runs — an account, a
server, a project — which no manifest can list: print it as a `list`, the
release after 0.9.55, whenever its things change (an older uDeck leaves the
line alone).

```json
{"list":{"key":"letters","label":"Буква","section":"Аккаунты","max":2,
  "help":"Пусто — первая буква имени",
  "items":[{"id":"main","text":"Основная","placeholder":"О"},{"id":"pers2","text":"pers2"}]}}
```

Settings shows it in the tab of its `group` (none: the first), under its
`section`, after the settings the manifest declares: a line an item, its
`text` and a field `label`led, at most `max` characters (none: 200),
`placeholder` while empty. What the person writes is kept as your setting
`<key>.<id>` — `letters.pers2` — and told you in a `settings` event, one of
which uDeck sends as the list comes; an item never written in is not in it.
`key` is a setting's key (lowercase letters, digits, `_`); an item with no
`id` or `text` is left out, a second with the same `id` too, and past 50 the
rest.

### How settings reach your plugin

As environment variables, holding **JSON**:

```
UDECK_SETTING_WARN_PERCENT=85
UDECK_SETTING_HIDE_SYSTEM=true
UDECK_SETTING_VOLUMES="physical"
```

JSON, not bare text, so a plugin can tell `false` from `"false"` and `12` from
`"12"` without guessing. Read them defensively: a missing or unparseable
variable should fall back to your declared default rather than crash.

A resident plugin keeps running while the person changes them: it is told
every setting again, in a `settings` event, after each change (uDeck 0.9.32
and later).

### The rest of the environment

| Variable | Meaning |
|---|---|
| `UDECK_API` | The contract version uDeck is speaking (`1`). |
| `UDECK_PLUGIN_ID` | Your plugin's id. |
| `UDECK_PLUGIN_DIR` | Your plugin's folder. Also the working directory. |
| `UDECK_CACHE_DIR` | A directory that is yours to write in. Created before each run. The only place you should write: see below. |
| `UDECK_APPEARANCE` | `dark`. The panel hangs over whatever is on screen, so it does not follow the system appearance; the variable exists so that it can start to without breaking you. |
| `UDECK_REFRESH_REASON` | `launch`, `interval` or `manual`: see below. |
| `UDECK_LANG` | The language the panel is currently speaking, as a code: `en`, `ru`. Answer in it if you can, and fall back to whatever you write in if you cannot. |
| `PATH` | uDeck's configured search path, not the one it inherited. |
| `HOME`, `LANG`, `LC_ALL`, `TMPDIR` | `LANG` and `LC_ALL` are set to `en_US.UTF-8` so a producer can print UTF-8 without configuring a locale. `TMPDIR` is uDeck's own, as it is written, or the system's temporary folder when uDeck was started without one. |

`UDECK_REFRESH_REASON` says why this run is happening. `interval` is your
`interval` passing; `manual` is the operator asking — the panel opening, the
⟳ button, **Refresh all**. `launch` is the first run of your plugin since uDeck
started, whatever asked for it — and every run after it until one prints a card:
a plugin that appears while uDeck runs (copied in, linked, installed) is told
`launch` on its first run too, and a first run that fails, or times out before
printing a card, does not use the word up — a card printed before the run went
past its `timeout` is a card drawn, and does. So a producer that does its slow work at launch — warming a
cache, a first full scan — is asked for it again until it has done it once.

`UDECK_LANG` is the one to read, not `LANG`. `LANG` and `LC_ALL` are pinned to a
UTF-8 locale on purpose — they are there so your runtime prints UTF-8 rather
than mangling anything non-Latin, and they stay pinned whatever language the
panel is in. A producer that picks its language from `LANG` will always be in
English; one that reads `UDECK_LANG` follows the panel.

The environment is **built, not inherited.** Nothing else from uDeck's own
environment is passed through, which is deliberate: a third-party plugin should
never see whatever secrets happen to be in the shell that started the app.

**Write only into `UDECK_CACHE_DIR`**, never into `UDECK_PLUGIN_DIR`, even
though it is your working directory. A plugin installed from a repository is
compared with what the repository holds every time uDeck reads the plugins
folder, and a file written into its own folder makes it **Modified locally** on
every run — it loses its **Verified** mark and is offered a reinstall it does
not need. Your cache directory is yours, survives updates, and is removed with
the plugin.

---

## Speaking more than one language

Two different things are translated in two different ways, because they are read
at two different times.

**Your cards** are made when your producer runs, so uDeck tells it which language
to answer in and gets out of the way. Read `UDECK_LANG` — `en`, `ru` — and print
your text in it. There is no format for this and nothing to declare: use
whatever your language already has, a dictionary, gettext, a table of strings.
A producer that ignores the variable keeps working exactly as it did.

```sh
case "$UDECK_LANG" in
  ru) title="Сборки" ;;
  *)  title="Builds" ;;
esac
```

**Your manifest** is read without running you at all — it is what the operator
sees in the plugin list and in the sheet that asks whether to allow you — so it
is translated on disk. Put a `manifest.<code>.json` next to `manifest.json`, one
file per language, as many as you like:

```
my-plugin/
  manifest.json
  manifest.ru.json
  manifest.de.json
  run.sh
```

A translation holds strings and nothing else:

```json
{
  "name": "Наблюдатель",
  "description": "Смотрит за вещами.",
  "settings": {
    "only_failing": {
      "label": "Только упавшие",
      "help": "Скрыть всё, что в порядке."
    },
    "sort": {
      "label": "Сортировать по",
      "options": { "name": "имени", "age": "возрасту" }
    }
  }
}
```

Rules, all of which follow from that one:

- **A translation can never change what your plugin does.** There is no `run`
  here, no `permissions`, no `id` — not "ignored", but absent from the format.
  The operator read what you asked for and agreed to it; a file arriving later
  must not be able to change what he agreed to.
- **Settings are matched by `key`, options by `value`.** Those are what the
  setting is *stored* as and are never translated — only the label beside them.
  A key you did not declare in `manifest.json` is ignored: a translation renames
  a setting, it does not invent one.
- **Anything you leave out falls back**, field by field, to `manifest.json`. A
  half-finished translation shows the half that is finished.
- **The file name is `manifest.<code>.json`**, where the code is two or three
  letters and an optional region: `ru`, `de`, `pt-BR`. Anything else —
  `manifest.backup.json`, `manifest.old.json` — is not a language and is left
  alone.
- **A translation that will not parse costs that one language.** It is reported
  next to your plugin in the settings, and your plugin goes on running in the
  language its manifest is written in.
- **A language uDeck does not speak yet is still kept.** Ship `manifest.ja.json`
  today and it starts being used the day uDeck learns Japanese.
- **A translated `name` and `description` are one line each**, as the
  manifest's are — see [One line](#one-line).

---

## Permissions

A manifest declares what it needs:

```json
"permissions": {
  "read":    ["~/Notes/*.md"],
  "write":   ["~/.udeck/cache/mine/*"],
  "exec":    ["df", "open"],
  "network": ["api.example.com"],
  "screen":  false,
  "secrets": ["my-service-token"]
}
```

uDeck shows the operator what the plugin asked for, and does not run it until
they agree. If they decline, the plugin does not run at all.

**Be honest with yourself about what this is.** A plugin is an ordinary program
that uDeck launches as the operator, and uDeck does not sandbox it — it cannot,
because plugins are expected to run commands. Once your process is running,
nothing in uDeck stops it from reading a file it did not declare. What is real
is:

* **uDeck decides whether to launch you at all.** All of your declared
  capabilities, or none: half-granting would be theatre.
* **Services uDeck performs for you are genuinely gated.** It runs your card's
  actions, and refuses ones you were not granted `exec` for.
* **uDeck hands plugins no secrets.** You may declare `secrets`, and the
  operator is asked about them like any other capability, but this version of
  uDeck delivers none: nothing is put in your environment or anywhere else for
  you. A plugin that needs a token has to get it itself.

So uDeck's interface says *"this plugin asks to…"*, never *"this plugin is
forbidden from…"*. Declare honestly anyway: the declaration is what the operator
reads when deciding whether to trust your plugin at all, and an understated one
is a good reason not to.

Changing your plugin's `version` re-opens the question, so an update that starts
asking for more cannot inherit an answer given to an earlier version. (A
verified update from the official repository that asks for exactly what the
installed version asks for keeps the answer, and installs itself:
[Automatic updates](plugin-repository.md#automatic-updates).) And what
the operator agrees to is what they were shown: a manifest that asks for more
while the question is on the screen — a linked folder you are editing, say — is
asked about again when **Allow** is pressed, and nothing is granted until it is.

`screen` needs macOS Accessibility and is **not implemented in this version.**

---

## Versions

`version` is three whole numbers:

```
MAJOR.MINOR.PATCH        each part 0, or 1–999999999 with no leading zero
```

`1.2.0`, `0.1.0` and `10.0.3` are versions; `1.2`, `v1.2.0`, `1.2.0-beta` and
`01.2.0` are not. Two versions compare part by part, as numbers: `1.10.0` is
newer than `1.9.0`. As a guide: PATCH for a fix, MINOR for something new (a
setting, a row, a permission), MAJOR when something the operator relied on
changes — a setting's `key` renamed or removed, or the card meaning something
else.

A folder you put into `~/.udeck/plugins` yourself still runs with any `version`
string; one that does not parse gets a note in Settings. A plugin installed from
a repository has to have one uDeck can compare — without it there is no "1.3.0
available" and no going back — so there it is required.

`minUDeck` uses the same grammar and is compared with the running uDeck's own
version. It says which *release* first had something your plugin uses inside
its `api` — a row type, a setting type, an environment variable — where `api`
says which *contract*. A uDeck older than `minUDeck` refuses the plugin, with a
message naming both versions, whether it was copied in by hand or offered by a
catalogue; a uDeck from before the field existed ignores it, as it ignores any
field it does not know. Leave it out if any uDeck that speaks your `api` will
do.

How repositories use both is in [Plugin repositories](plugin-repository.md#versions-and-compatibility).

---

## Versioning

`api` is the contract version. This document describes `api: 1`.

The promise: **a plugin written against `api: 1` keeps working.** Concretely,
within a major contract version uDeck will not remove a field, change what a
field means, tighten validation on something that used to be accepted, or change
how an existing row type is interpreted.

What may change without a new `api`:

* New optional manifest fields, new row types, new settings types, new
  environment variables. Old plugins ignore them.
* Visual design. A plugin describes what to show, not how it looks — that is the
  whole point of a declarative card, and it is what lets one plugin set look
  right next to another.

What a new `api` would be for: changing or removing something that exists today.
When `api: 2` arrives, uDeck will keep running `api: 1` plugins.

A manifest declaring a **higher** `api` than uDeck understands is refused rather
than guessed at, with a message naming both numbers. A manifest declaring a
lower one keeps working — that is what the number is for.

---

## Writing a producer that behaves

* **Print one JSON object and nothing else on standard output.** Diagnostics go
  to standard error, where uDeck keeps the end of them for you — the last
  64 KiB of each run — and Settings shows the end of the last run's on your
  plugin's card, a good run's as much as a failed one's.
* **Do not police your own deadline — uDeck does.** A stock macOS has neither
  `timeout` nor `gtimeout`, so a shell producer genuinely cannot. uDeck kills a
  run that overruns `timeout`, and kills whatever it started with it.
* **Do not leave background children.** Every run gets a process group of its
  own, and uDeck ends the group when the run ends — on a deadline, on the
  output cap, and on an ordinary successful exit alike. `(sleep 300 &)` does not
  survive your producer, and neither does a child that ignores `SIGTERM`: the
  polite signal goes to the group, and what is left after the grace period is
  killed. If your plugin genuinely needs something long-lived, it wants to be a
  `resident` plugin — see [Runtime kinds](#runtime-kinds).
* **Never call anything that can block forever.** The classic is a command
  that touches a network mount whose server has gone away: it does not fail, it
  waits, and it may wait for the rest of the session. Anything speaking to a
  daemon over a socket can do the same — accept the connection and never
  answer. Bound the call with a timeout of your own, restrict it to what cannot
  hang (`df -l` is local filesystems only), or read a file the source writes
  instead.
* **Be fast.** A five-second interval means your producer runs seventeen
  thousand times a day. Read small files; avoid walking large directories.
* **Fail partially, not totally.** One unreadable file out of thirty should
  count as one unreadable file, not poison the card.
* **Do not print more than a megabyte on standard output.** uDeck stops a
  producer that does, and keeps only the first megabyte — the count it reports
  is what you actually sent, the buffer is what it was willing to hold.
  Standard error is not counted: it is never what stops a run, and uDeck keeps
  its last 64 KiB.

### What uDeck does when a producer misbehaves

Each of these produces a different, readable message on the card:

| What happened | What the operator sees |
|---|---|
| Ran past `timeout` | `the producer did not answer within 3s and was stopped` |
| Exited non-zero | `the producer exited with status 3` |
| Printed nothing | `the producer printed nothing` |
| Printed something that is not a card | the parse error, naming the field |
| Printed too much on standard output | `the producer printed more than the 1048576-byte limit` |
| Could not be started | the reason it could not |
| Was never permitted | which capability is missing |

**And it is asked again less often.** After a failure the wait doubles — 5 s,
10 s, 20 s — capped at a minute, and reset by the first run that produces a
card. A plugin that is broken should not cost the machine what a plugin that
works costs. The operator's ⟳ button ignores the backoff, so the way to test a
fix is to press it rather than to wait.

---

### How much a card may contain

The output limit is in bytes, and bytes are the wrong unit for what makes a
panel slow. A megabyte of `{"text":"x"}` is about eighty thousand rows — well
inside the byte limit, and enough to stop the panel responding while it lays
them out. So a card is also bounded by what it asks uDeck to draw:

| | Limit |
|---|---|
| Rows in a card | 200 |
| Items in a `list` | 200 |
| Rows in a `table` | 200 |
| Columns in a `table` | 12 |
| Lines in a `log` | 200 |
| Values in a `spark` | 512 |
| `actions` on a card | 12 |
| Words in one action's `run` | 64 |
| Characters in any single piece of text | 1000 |
| Chips in a `chips` row | 200 |
| Entries in a `feed` | 300 |
| Characters in one `feed` entry's text or detail | 20 000 |
| Buttons in an `ask` | 12 |
| Items in a `bar` | 16 |
| Options in one menu | 100 |
| `pickers` in an `input` | 4 |
| Rows in a picker's `panel` | 16 |
| `marks` of a picker | 4 |
| `groups` of a menu | 32 |
| `actions` of an option or a group | 16 |

"Any single piece of text" is every string uDeck draws, an action's `label` and
`confirm` and each word of its `run` included. A card is a card, not a control
panel: if you have twelve buttons, the thirteenth is telling you the plugin
wants a window of its own rather than a card.

Going over is not an error — the card is drawn up to the limit and gains a row
saying it was cut short, so a card that is mostly useful and slightly too long
still shows the useful part. But the notice is there for you: if you see it, the
card is telling you to send less.

If you have more to say than this, a card is the wrong shape for it. Summarise,
and put the detail behind an action.

### One thing uDeck cannot clean up

If uDeck itself is killed — force-quit, or crashed — while one of your runs is
in flight, that run is orphaned along with its process group. It keeps going
until it finishes on its own, and a producer that never finishes keeps going
until the machine restarts.

macOS offers no way to say "die when my parent dies", so this is a real hole
rather than an oversight. It is bounded — at most one group per plugin, and only
when the host died at exactly the wrong moment — but it is a reason to write
producers that terminate on their own even when nobody is waiting for them.

Measured, so the size of the hole is known: with a plugin that hangs on purpose
and ignores `SIGTERM`, polled every five seconds for a minute, a **running**
uDeck left nothing behind at all. Every stray process observed came from the
host being killed mid-poll.

## Testing your plugin

Run it the way uDeck will, and see what uDeck makes of it:

```sh
udeck-plugin run ~/src/my-plugins/plugins/hello
```

`udeck-plugin run` runs the producer with uDeck's own code: in the plugin's
folder, with the environment above built the way uDeck builds it — every
`UDECK_` variable, the search path, the account's home folder as `HOME` (as
uDeck hands it: `CFFIXED_USER_HOME` when that is set, then the account's own,
and the shell's `HOME` only for an account without one), and of the shell's
own only `TMPDIR` — or the system's temporary folder without one — as uDeck
passes on its own — under `timeout`, in a process
group of its own, with the output limit. Then it says how the run
ended and how long it took, prints its standard error — the last 64 KiB of it,
which is what uDeck keeps, and how much came before — the card as uDeck
reads it or the failure uDeck would show, in uDeck's words, and what uDeck would
have let pass without a word: fields it ignores (`stat`, `tll`), row types it
does not draw, what it cuts to the limits above, standard output dropped past
the limit, a card printed and then a run past `timeout`, files the run wrote
into the plugin's own folder. It asks for no permission; it says what uDeck
would ask. `UDECK_CACHE_DIR` is in a folder made for the run — in
`udeck-plugin-<uid>` in `TMPDIR`, or in the system's temporary folder without
one, as the `home:` line says — unless `--home <folder>` names one — a uDeck folder — whose `plugin-settings.json`, if
there is one, gives the settings' values and whose `settings.json` the search
path; `--lang` and `--reason` set `UDECK_LANG` and `UDECK_REFRESH_REASON`. It
runs on a Mac only: uDeck's way of running a process is the Mac's.

`udeck-plugin` comes with uDeck: **Install command** under Settings → Plugins
links `~/.local/bin/udeck-plugin` to the copy inside uDeck.app — no
administrator password — so it is the version of the uDeck you have and
updates with it. Settings says whether your shell looks in `~/.local/bin`, and
the line to add to its startup file when it does not. A development build has
no copy inside it; build the command from this repository instead (see
[writing-a-plugin.md](writing-a-plugin.md)). A uDeck that will not stay where
it is makes no link and offers no **Install command**, and says why instead:
one opened where it was downloaded, which macOS runs from a temporary copy
(App Translocation), and one opened on its disk image under `/Volumes`. Move
uDeck to Applications first and open it from there; an update keeps it there,
and the link keeps leading to it. Without uDeck — on Linux, in CI — every
release carries the command as archives for macOS and Linux and as a container
image ([docs/plugin-repository.md](plugin-repository.md#where-the-command-comes-from)).

`udeck-plugin check --strict <folder>` holds the folder to every rule a plugin
repository's CI does. Then let uDeck load it: link it in
(`udeck-plugin link <folder>`, or **Link a folder…** in Settings → Plugins — a
[linked folder](#linked-folders)), add it to a tab, and watch what it says.
Use the ⟳ button to run it on demand.

### The run log

A linked folder can keep a log of every run, on disk: the plugin you are
writing is the one whose run that went wrong an hour ago you want to read, and
the panel keeps only the last one. It is for linked folders only — every other
plugin keeps its last run in memory and nothing on disk — and it is off until
you turn it on: **Keep a run log for linked folders** under Settings → Plugins,
kept as `"linkedFolderRunLog": true` in `settings.json` in uDeck's folder.
**Show the logs**, beside the switch once there is a log, opens the logs folder
in Finder.

* **Where:** `~/.udeck/logs/<id>.log` — under `UDECK_HOME` when that is set —
  and never inside your folder: uDeck writes nothing into the folder a link
  leads to, and a uDeck folder kept inside it gets no log.
* **What:** one entry per run — when it started, why (`launch`, `interval`,
  `manual`), how long it took, how it ended (exit status, signal, timeout,
  output limit), what it came to (a card, a card and a failure, or the failure
  in the card's words) — and below it the last 64 KiB of its standard error,
  each line marked `  | `, with how much came before if anything did:

  ```
  2026-10-04T21:04:05+02:00 launch, 0.21 s: exit status 3; a failure: the producer exited with status 3
    | Traceback (most recent call last):
    |   ...
  ```

* **How big:** a file is turned over past 1 MiB — `<id>.log` becomes
  `<id>.log.1`, replacing the one before — so a plugin's log is at most 2 MiB.
* **When it goes:** **Remove** takes it, with the cache. A link taken away by
  hand leaves it, and the plugin's runs go on into it when the link is back.

A run that never happened — the plugin not permitted, not loadable — is not
one: the card says why.

The four plugins in [`examples/`](../examples) are also uDeck's own test
fixtures: `hello-card` uses every row type, `disk-space` is a real plugin with
its own tests and a translation, `slow-plugin` hangs on purpose, and
`broken-card` prints something that is not a card. They are the fastest way to
see what each failure looks like.
