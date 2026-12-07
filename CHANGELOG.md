# Changelog

All notable changes to uDeck are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

The **plugin contract** is versioned separately from the application, by the
`api` field in a plugin manifest. See [docs/plugin-api.md](docs/plugin-api.md)
for what that promises.

## [Unreleased]

- **A chat's context, a window of its own**: the context's badge opens a
  window in the proportional font — the figure big, what it is made of, three
  slim actions with the one that is best now in blue and «Сейчас», why in one
  line under them («Места хватает — ничего делать не нужно» when nothing is),
  how it grew drawn up to the line where it is compacted with how many turns
  are left, what took the most without «cd …», and tiles of the cache, the
  week, the session and the model. «Сжать» is best five turns or fewer before
  compaction; «Новый с итогом» once a chat was compacted twice and is past 70%
  again, or its model offered a new one. Agents (installed separately) draws
  it so on this uDeck and as before on an older one.
- For plugins: a badge's details in the proportional font, as tall as the
  screen leaves under the panel (they were cut at 520 points); `figure`,
  `heading`, `actions` and `facts` rows, and a `spark` as an area with a
  `limit` and a `forecast`.
- On a light panel the tiles' green, yellow and red words — the limits'
  list, the context's window — are the deeper ones: the soft ones were pale
  on white.
- **Right-click menus hold still** — a plugin's menus on the side (a chat, a
  group: «Вложить в… ›», «Цвет ›») and in a picker's panel are AppKit's,
  made once at the right-click, as the board's «Add plugin ›» in 0.9.55:
  SwiftUI's were made again at every redraw, and their open submenus blinked.
- Agents: a chat's uDeck tools — the call, «here», «chats», its status line —
  no longer stop for good when another Agents process takes their socket
  and ends: a live Agents's socket is not taken, and Agents takes its own
  back within 10 s when it was taken or is gone (12-07 they were refused for
  hours after a second Agents started and ended).
- **⏎⏎ sends now** — while a chat works, Return once leaves the message
  waiting for the current step, as before; Return twice quickly stops the step
  and sends it at once, as «Отправить сейчас» does, and the field says so
  («Работает · ⏎ — после шага, ⏎⏎ — сейчас»). For plugins: a field's `twice`
  — the `press` a second quick Return sends with nothing left to send.

## [0.9.55] — 2026-12-07

- **The board's right-click menu holds still** — **Add plugin ›** on the free
  space between and below the cards is AppKit's menu now, made once at the
  right-click: SwiftUI's was made again whenever the panel redrew, and while
  chats worked its open list closed and opened under the pointer.
- Agents: what Claude Code itself puts into a chat as the person's turn — a
  helper's report, «[Request interrupted by user…]», «[SYSTEM NOTIFICATION …]»
  — is no longer drawn as the person's message; a helper's report is a quiet
  line «Помощник закончил: …» with its first line.

## [0.9.54] — 2026-12-06

- **Chats pinned on top, and groups in groups** — for plugins: a side's
  section can be pinned (a pin, the pinned ones headed «Закреплённые» with a
  line after them), a part of another one (drawn under it, indented, counted
  in it, one level deep) and have a right-click menu; an item can be pinned.
- Agents: groups and chats pinned on top of the list «По проектам» by a
  right-click «Закрепить наверху»; a group put into another with «Вложить
  в…» — one level — and taken out again; Haiku puts a chat into a part of
  its group and makes a new part only when a second chat is about it.
- **A card shown in a window is not shown twice** — «Окном», «Вкладкой» and
  «Мини-окном» move the whole card, Agents too: its cell in the panel says
  «Agents — в окне» with «Показать окно» and «Вернуть в панель», and draws
  nothing else of it. Before, Agents sent the chat it showed to a window and
  kept a second live card in the panel; such a window is now the card's own,
  where it was, with that chat. A card's own window and mini window are in
  the panel's colours: on a light Mac a dark panel's words were pale on white.

## [0.9.53] — 2026-12-06

- **A field's settings panel in parts, under headings of their own** — for
  plugins: a row's `section` begins a part, its heading over it, a line
  before it; `hello` says the newer fields of rows it draws (`fields`).
  Agents puts its new chats' model and effort under «Новые чаты» there.
- Agents: the model and the effort new chats start with — any of Claude's or
  Codex's models, any level, «Максимум» too, which Claude Code will not keep
  in its own settings — chosen in the panel by the field under «Новые чаты»
  (with an older uDeck: «Модель новых чатов», «Усилие новых чатов»). A level
  a model does not take is brought down to the nearest it does; a chat going
  on «Новый с итогом» keeps what was chosen in the one before.
- Agents (installed separately): the limits' tiles begin their lines with a
  capital again — «Основная», «Неделя», «Сброс Пт 04:00», «Исчерпана — до
  Вс 23:59» — as everything standing alone does; small letters only after
  «·». 0.9.52's small letters were a misreading.
- Agents: a chat is put in a group by the same steps as all of them at once —
  a plugin, a module or a release goes with its product, so a chat about
  Agents stays in «uDeck» and is no longer made a group of its own. Haiku now
  sees each group with some of its chats, and the group a chat is in stays
  unless the chat is now about another group's thing. Tried on the
  operator's 20 chats with the real Haiku: 95 % in the group he keeps them
  in, against 59 % before.

## [0.9.52] — 2026-12-05

- **The limits' list as tiles**: «Лимит» clicked by the context shows each
  account on a tile of its own, in small letters — the chat's tinted blue,
  «· этот чат» by its name, ✳ for Claude and ◎ for Codex, when it resets at the
  right, its 5 hours and week on thin bars. A window used up is a pink empty
  track with «исчерпана — до …» under it; the pace is said only when the week
  would end before it resets. Agents (installed separately) draws it so on
  this uDeck and as before on an older one.
- For plugins: a `group` row — rows on a tile, tinted with `accent` — a `note`
  row, a `mark` and a `note` on a bar; `hello` says the row types uDeck draws,
  `rows`, so that a plugin sends a newer one only where it is drawn.

## [0.9.51] — 2026-12-05

- **The panel's sides, quieter**: no grey strips along them any more. With
  the pointer on the open panel there are the strip at the bottom and two
  corners; at a side a thin line lights up as you reach it — drag it, and the
  panel widens to both sides; a corner under the pointer stretches along both
  edges with a soft light — drag it, and the panel grows wider and taller at
  once. A double click on a corner, as on the strip, brings back the screen's
  own size.
- **The panel opens again when a menu said it had opened and never said it
  closed**: for three minutes every push at the top was turned away while no
  menu was anywhere. Now a menu said open is held against the screen after a
  moment, and let go of when none shows.
- Agents (installed separately): **notified when you are needed, not at
  every turn's end**. A chat's model calls you itself once it has finished and
  you are needed — what you asked for is done, a decision is yours — with a
  line on why. A turn you did not begin (a background command's notice, a
  watch, another chat's message) ends quietly, marked in the list; one you
  began that it did not call at the end of comes anyway, and the model is
  reminded. How turns ended is counted by day and model in
  `~/.udeck/agents/calls.json`. Setting «О конце хода — когда чат зовёт», on;
  off, every turn's end is said, as before. A chat already open when this
  Agents is installed cannot call yet: it says every turn's end, as before,
  until it is started anew.

## [0.9.50] — 2026-12-05

- What a chat's feed did that matters when it is seen black again — grew
  much shorter at once, stood past its end, was drawn empty — is kept in
  `~/.udeck/feed.log` too, with the moment and uDeck's version: numbers only,
  never what an entry says. The system's log keeps a day or less on a busy
  Mac; this file keeps weeks of it (two of 256 KiB, the older turned over).
  [#2](https://github.com/iillyyaa1997/udeck/issues/2)
- **A chat's models are listed again**: with Claude's and Codex's models
  together — more than a dozen — the model's list under the field opened as an
  empty strip. A long list is as tall as its options now, up to a screenful,
  and scrolls past that; in a model's own picker too.

## [0.9.49] — 2026-12-05

- **How loud uDeck's sounds are, a setting of its own**: Settings → Звуки, a
  slider between the quiet and the loud speaker, its figure beside it and
  «Прослушать»; 45% unless chosen. It is every sound of uDeck's — each chat's
  own, «нужен ты», «сделано», «обновление», «лимит», «ошибка» — and the Mac's
  volume stays as it is. «Тихо», the menu's switch, is there too.

## [0.9.48] — 2026-12-05

- The line between accounts in the limits' list runs the list's whole width;
  it was a short stub.
- Agents (installed separately): the limits say how much is **used**, as the
  context does — «Лимит 17%», the list and the account menu alike. 0.9.47's
  list said what was left.

## [0.9.47] — 2026-12-05

- **A list of like measures lines up**: a meter can be drawn on one line, in
  the card's own text — its label, the bar, the figure on the right — and a
  bar can have a thin line over it, to start one of several groups. For
  plugins: `meter.inline`, `bar.divider`. Agents draws the list of its
  accounts' limits with them.
- Agents (installed separately): a message written while a chat waits for a
  long command — 15 seconds or more — sends the command to the background, as
  Ctrl+B in the terminal: it goes on and its result comes when it ends, nothing
  is stopped, and the message is read at once. The chat says so. A setting
  turns it off. A message waited behind a command until it ended.
- Agents (installed separately): a link an answer writes to a file by its bare
  path — `[1-машины.png](/Users/…/1-машины.png)` — opens the file. It was drawn
  blue and a click did nothing.
- Agents (installed separately): **how much of the limits is left**, beside the
  context in each chat — «Лимит 92%», the lesser of its account's 5 hours and
  week, yellow under 40% and red under 15%. A click shows every account, the
  chat's first: both windows left, when each resets, and how long the week
  lasts at the pace of the last hour. The account menu says what is left too,
  not what is used. A setting hides it.

## [0.9.46] — 2026-12-04

- **A chat's settings open over its field**: since a chat goes down to the
  panel's bottom (0.9.44) the menu under the field had no room left, and a
  setting's list — the models — opened as an empty strip.
- Agents (installed separately): a chat stopped at an account's limit goes on
  as soon as any account it may run under has room again — not at its own
  account's reset — and one waiting when the plugin starts again goes on
  waiting. A chat waited a day for Monday's reset while the other account had
  room since the night.
- Agents (installed separately): a chat says «Пауза» no more once it has gone
  on — written in, or moved to another account. A message written while uDeck
  compacts a chat in a pause stops the compaction and goes at once; and no chat
  is compacted while its offer of a new chat waits for you. A chat of 874k
  tokens compacted for half an hour with a message waiting behind it.
- Agents (installed separately): a chat whose program takes no Stop — nothing
  heard from it for thirty seconds after Stop, or Stop pressed again while it
  is silent — is started again where it was, and what waited is put back to
  send. Stop did nothing before, however often it
  was pressed. The plugin's log now says when Stop was pressed.

## [0.9.45] — 2026-12-03

- **What you type is not lost**: a message half typed is in its field again, its
  files with it, after uDeck starts again — as it does for every update. It is
  kept for 30 days in `~/.udeck/drafts.json`, which no other user can read. For
  plugins: an input's `draft` says whose the text is.
- Agents (installed separately): each chat has the text you typed in it, and
  another chat's field has none of it. A chat you sent nothing in yet is there
  again after a restart.
- **An update does not wait for a panel left open**: with nobody at the Mac for
  a quarter of an hour uDeck restarts into it, and opens the panel again as it
  was left.
- Agents (installed separately): sorted into groups, a chat that has turned to
  another project for a while stays with what it is for.

## [0.9.44] — 2026-12-03

- **A chat grows with the panel**: its card goes down to the panel's bottom,
  however tall the panel is, full screen too, unless another card is under it.
  Dragged lower, the panel was empty under the chat. One you make shorter stays
  short.
- Agents (installed separately): a chat that works by itself — it answers a
  bot's messages or a mailbox — and has stopped listening after an error or a
  restart is started again, and the chat says so. One asked to stop is left.
- Agents (installed separately): a chat gets its name and its group again when
  its account's own folder is signed out and another carries it: Haiku is asked
  from that one.

## [0.9.43] — 2026-12-03

- **Each tab has a panel size of its own**: drag the open panel to what a tab
  needs and that tab keeps it, on that display; another tab's is as you left
  it. The tabs and the panel's buttons moved up beside the notch — on a screen
  without one, the tabs to its middle — so that a tab stays under the pointer
  when the panel changes its size, and the cards have a row more.
- **A new tab's name can be typed** again on macOS 27: the field took no keys, and
  the tab stayed «New tab».
- **One uDeck at a time**: started a second time, by its own program, uDeck
  shows the panel of the one that runs and goes. Two used to take the plugins
  from each other. `uDeck --version` says which it is, and a word that is no
  option opens nothing.
- **A chat scrolls up to its first message**: it stopped at the last 300
  entries, and after Agents started again at less. Earlier ones are read from
  the chat's file as you get to them, what you read staying where it is, and
  let go once you are back at the newest. For plugins: a feed entry's `more`
  and `after`.
- **The notch says who waits for you**: its ears show the two letters of the
  chat that has waited longest, and how many wait. Point at the notch, or at
  an ear, for its question with the buttons — the peek is now tall enough for
  them.
- **↑ in an empty field brings back what you sent**, ↑ again the one before,
  ↓ forward to the empty field — each chat its own. In a text of several
  lines the arrows move the caret. For plugins: an input's `history`.
- **A click on the open panel's empty space closes it**, as a click past it
  does: where it has neither a card nor a button, the space between cards
  aside. Settings → Opening has it do nothing instead.
- On a very busy Mac uDeck's plugins are no longer started again for being slow
  to answer.
- A badge's details are readable on a dark panel when the Mac is light.
- Agents (installed separately): as a chat's context fills, its model may
  write a summary and offer to go on in a new chat. A strip over the field
  says so, with the summary to read first; you decide. From 60% of the
  context and once in ten turns, unless set otherwise.
- Agents (installed separately): the open chats are sorted into groups all at
  once — a project of its own is a group of its own, even with one chat, and
  the rest are in broad areas: games, the home, papers. Asked about one at a
  time, Haiku gave 19 chats 16 groups. A new chat goes into one of them, and
  what you move stays moved. A worktree or a copy in a temporary folder counts
  as its repository.

## [0.9.42] — 2026-12-03

- **The open panel's size is yours**: with the pointer on it, a strip shows at
  its bottom and thin edges at its sides — drag the strip to make it taller,
  a side to make it wider, to both sides at once, as it hangs under the
  notch. The size is said while you drag, kept for each display, and a
  double click on the strip brings back the screen's own.
- **uDeck no longer hangs after a message is sent** (macOS 26): the list a
  conversation was drawn in could go on measuring itself for ever. A feed now
  draws its newest entries and more as you scroll up; a long one opens
  sooner.
- **A page in an answer is a card**: an `.html` file on this Mac the answer
  speaks of is drawn under it — its picture, title, path and when it changed,
  made from the file with nothing fetched. A click opens it in a window of
  uDeck's beside the panel, drawn again as the file changes; ⌘ and «In the
  Browser» open the browser. The page reads its own folder only, and there
  nothing hidden. A site opens in such a window from its link's
  menu. For plugins: a feed entry's `pages`.
- **A link's menu on a right-click** in a feed: a file opens in the editor,
  in Quick Look or in Finder, and its path is copied or put in the card's
  field; a folder opens in Finder, copied or put in the field; a site opens
  in the browser or is copied. The menu takes the panel's appearance.
- A path in the field — put there from a link's menu, or pasted — no longer
  opens the list of commands.
- A question's «Разрешать всегда» and «Отклонить» are readable on a dark
  panel when the Mac is light: they take the panel's appearance, not the
  system's.
- Agents (installed separately): chats are grouped by what they are about —
  Haiku puts each chat nobody placed in a group by its project or area, never
  by the tool, the skill or the plan folder it uses, and places again, once,
  the ones it placed by such folders before; a chat's name, letters and sound
  stay as they are. An update of Agents no longer starts chats again when
  their account's own folder is signed out and another carries them: they go
  on, their background tasks with them.
- Agents (installed separately): the work is said in one place — the dot by a
  chat's name is blue while it works, orange while it waits for you and green
  when it is done, and the line above the field says what it does and for how
  long, once. A chat paused at a limit says there when it goes on.
  On a Mac it never ran on, its first chats have uDeck's tools and their
  status line at once, not after Agents is started again.

## [0.9.41] — 2026-12-03

- **The field's first line is whole again**: since 0.9.40 a message field
  whose text fits it showed only the bottom of its first line, seemed not
  to grow and had a scroller.
- **A tall card fits the panel**: one a little taller than the panel was cut
  off at its top; its rows are shrunk further now, before that.
- **The board of all chats fits its card**: with many groups it was wider
  than the card, with no ✕, no search and no chat's name in sight, and could
  not be scrolled. Its columns are scrolled sideways now.

## [0.9.40] — 2026-12-01

- **The chats on the card's left**: a plugin's card may show its things as a
  rail of squares (`side`) — point at one to peek at what waits there and
  answer it; drag the rail's handle and it widens into a list with names,
  beside the conversation while that keeps 360 points and over it when not,
  its width kept for each window; ⌥↓ goes to the next one waiting for you; a
  row has its own right-click menu; and a board shows them all over the card.
- **The feed follows you**: after your message it goes down and follows;
  scrolled back near the end, it follows again, and a growing answer no
  longer scrolls you up — a «↓» takes you back to the newest. A feed drawn
  empty with entries to show starts again at its newest, said in the log.
- **A feed scrolled past its end** — a card's title over an empty, black
  feed — goes back to its newest entry when you were following it; when you
  read above, it stays where you are. Either is said in uDeck's log, and so
  is a feed that grows much shorter at once, with how tall it is and where it
  stood.
- **Typing no longer jolts the field**: it scrolls only once it stops
  growing.
- **Chats have sounds of their own**: a short motif fitting each chat's name,
  played when it is done or waits for you, in place of macOS's sound — none
  while that chat is in front of you. A plugin's notice may carry a sound
  uDeck synthesizes (`sound`) and the places that show what it is about
  (`views`).
- **«Тихо»** in uDeck's menu: plugins' notices without a sound until it is
  switched off.
- **uDeck's own sounds**, in a glass timbre of its own: done or needs you for
  a plugin's notice without a sound of its own, in place of macOS's; an
  update installed; paused at a limit (a plugin names it: `"sound":
  "pause"`); something broke, when a plugin stops running. «Тихо» silences
  them too.
- A menu group heading's mark says what it means when you point at it:
  «✦ Haiku» — Haiku put these chats here.
- Agents (installed separately): the chats as a rail on the card's left — by
  state or by project, Haiku's two letters on the group's colour, what each
  does now, its question answered there; the title line's counter and chat
  menu are a setting; a chat is named again after each answer only in its
  first hour; every session gets uDeck's own MCP server — where it runs, and
  tools to see its chat and the others; a sign-in that ends is said a day
  before with «Войти снова», and a session goes on under the same account
  signed in longer; each chat's sound is chosen by Haiku with its
  name in its first hour; a session whose account ran out goes on under
  another at once — one claude woke for a background task too — and a message
  stopped at the limit is not lost; a skill's command with words no longer
  leaves a chat «working»; Codex asks before an MCP tool and for more
  permissions as questions in the card, and its chats have uDeck's server too;
  a chat stopped at a limit with no account to go on under says so — «Пауза»,
  until when, with uDeck's pause sound — and no «Готово» for that turn; the
  models say what they are doing in a few words of their own — a ✦ line by
  their chat in the list and the card, in place of «Сейчас: …», gone when the
  turn ends — and Agents reminds them once in a turn that goes on for a
  minute without one.

## [0.9.39] — 2026-11-30

- **A chat's look**: Читалка, Мессенджер or Терминал, the feed's and the
  field's colours, your messages', the links' and the text's size, for every
  chat in Settings and for one chat by ◐ — a plugin's card may now say how its
  conversation looks (`look`), and a setting may be a colour for the dark and
  the light panel (`color`).
- **A badge of parts**: three numbers in one capsule, each tinted by its own
  colour, a zero faint — and a menu its click opens.
- **A site named without https:// is a link** in a chat — nexusmods.com — but
  not a file (`notes.md`), a path or an address.
- What stands alone starts with a capital letter: states, buttons, summaries,
  notes.
- The groups of a menu are moved by dragging their headings.
- Agents (installed separately): the sessions as three numbers — working,
  waiting for you, ready — in place of «ещё 7», by state on a click; a new
  answer you have not seen waits for you too; sessions go on while Agents
  restarts; «Новый с итогом» closes the old chat; Stop stops a compaction.

## [0.9.38] — 2026-11-29

- **An update no longer restarts the chat's helper**, nor the agents it runs:
  the helper runs from a copy of its own build outside the application, which
  an update leaves alone, and the updated uDeck takes the running helper back.
  Agents' sessions go on through an update with their monitors and shells.
  This one update still restarts it once; the next ones do not.
- Agents (installed separately): sessions in groups — gathered by the files
  they work with or by Haiku, a plain «＋» for a new chat in a group, colours,
  dragged between groups; background tasks shown as «◉ Фоновые» and brought
  back after a restart; «Отправить все сразу» for waiting messages; /mcp as a
  compact list in the card.

## [0.9.37] — 2026-11-28

- **A chat stays where you read**: scrolled up while the agent writes, what
  you read no longer moves; back at the bottom it follows the newest again.
- **Another chat opens at its newest message** — it showed an empty, black
  stretch until scrolled.
- **Earlier messages come as you scroll up**: a plugin may send only the
  newest and say how many it holds back — «Выше ещё N записей» — and uDeck
  asks for them at the top.
- **«/» after text** opens the suggestions that work there: Agents' skills,
  named in the middle of a message. Commands stay first-only.
- For plugins: a menu's groups under headings of their own — a badge in a
  colour, a count, a mark, a plain «＋», a right-click menu, options dropped
  on them — and right-click menus on options; the `drop` and `feed` events.
- Agents (installed separately) sends a long chat in pages: the newest 60,
  earlier ones as you scroll up, at most 300.

## [0.9.36] — 2026-11-28

- **A panel row's choices open in a box of their own**: indented under the
  row, outlined and set a shade deeper, the row lit while it is open — they
  ran into the rows around them before.

## [0.9.35] — 2026-11-28

- **A field's picker can open a panel of settings** — for plugins: each row
  a list, levels or a switch, pins that put a row beside the panel as a
  picker of its own, small marks of what is on, and a link to the plugin's
  own settings. A new bar icon, `browser`.
- **A menu under a field closes by its own picker**: a click on it while it
  was open opened it again.
- **A plugin's sample in Settings is as wide as your text needs**: with
  larger text or the cozy density its chips were cut at both edges.
- Agents (installed separately, needs this release) has one picker under the
  field — «Opus 5.5 · очень высокое» — opening the session's panel: account,
  model, effort and the Chrome browser, any of the first three pinnable
  beside it. Chrome is a switch of each session — it continues with or
  without it — and a setting for new sessions.

## [0.9.34] — 2026-11-28

- **Each installed plugin has a page of its own.** Settings → «Плагины» in
  the sidebar now lists «Все плагины» — the installed ones as tiles, the
  catalogue, sources and the developers' tab — and a row for each plugin,
  its page the window's whole width: its name and state in two lines, the
  «⋯» menu and the switch beside them, what it asks for in one line once
  you have decided, its settings in boxes with short switches two to a
  row, and what it is, where it came from, its versions and its last run
  under them as «О плагине».
- **A plugin's sample stays in sight** beside its settings while they
  scroll, and stands under them in a narrow window.
- Agents (installed separately) keeps the model and the effort you chose
  for a session when it starts again, and names the model at once.

## [0.9.33] — 2026-11-28

- **A plugin's settings fit a narrow Settings window.** The live sample
  stands beside the settings where there is room and under them where there
  is not; in 0.9.32 it pushed the page past the window's left edge. Switching
  to a tab with a sample no longer keeps uDeck busy for seconds.
- **A card's buttons named in words look like buttons** — «Сжать»,
  «Отправить все» and the like were drawn as plain words.
- Agents (installed separately) always shows every part of the context you
  chose, saying when one will be known, and a session continued after Agents
  starts again shows its line, turns, what took the most and its cache at
  once, read back from the session's transcript.

## [0.9.32] — 2026-11-28

- **A plugin's settings in tabs, with a live sample beside them.** A plugin
  can group its settings — each group a tab of its own in Settings → Plugins,
  with headings — and draw a card that shows what a group does, redrawn as
  the settings change. A running plugin is told its settings again after
  each change, without starting over.
- **A badge that says more when clicked, and a bar made of parts** — for
  plugins to show what a short number stands for.
- Agents (installed separately, needs this release) shows the context the
  way you set it up: «25% · 249k / 1M», live as the agent works, and on a
  click what it is made of, how it grew, turns left, what took the most,
  the cache, the week, the session's cost and time, the model and the
  account, with buttons to compact, to compact with a hint, or to start a new
  chat carrying the summary. It compacts in the pause after a turn past 70%,
  not in the middle of one; a compaction is marked in the feed with its
  summary; ☕ replaces the two lines about the Mac staying awake. Every part
  is a setting, in Settings → Plugins → Agents → «Контекст».

## [0.9.31] — 2026-11-28

- **The peek's text is inside the panel again.** 0.9.30 laid the peek out at
  the width of the open panel, so its first letters were cut off on the left.

## [0.9.30] — 2026-11-28

- **The panel opens with shorter stalls.** Every reveal of the whole panel
  built its cards afresh; they are now built once and kept, hidden, between
  reveals, laid out at the size the panel opens at. The window's size limits
  are no longer worked out from the content on every update. In the lab the
  longest stall of a whole-panel reveal went from 132–188 ms to 66–149 ms.

## [0.9.29] — 2026-11-27

- **Resting the pointer on the notch opens the panel.** It listened only to
  the top six points of a notch about thirty tall, so a pointer on the notch
  did nothing until pushed to the very edge. The whole notch counts now; the
  menu bar beside it keeps the thin strip.
- The panel opened by the keyboard shortcut is timed in the log as well, the
  whole panel with its cards being what is slow to arrive.

## [0.9.28] — 2026-11-27

- **A feed's text is read once.** A card redrawn — and the panel redraws it as
  it opens — no longer parses every message's markdown again; the opening of
  the panel is kept in the log, how long it took and how long the app stood
  still, to find what still slows it.
- Agents (installed separately) shows what `claude` puts in by itself — a
  background task's notice — as a quiet line, not as your message. `/compact`
  says «Сжимает разговор» while it runs, ends its turn and shows how full the
  context is right after; `/cost` and the other built-in commands no longer
  leave the session «working». Stopped, every session closes at once.

## [0.9.27] — 2026-11-27

- **Tables, quotes, rules and code with Copy in a feed.** A table is a clean
  table where it fits the card, and where it does not, a list: the first
  cell of each row as its title, the rest in a line under it. Lists nest by
  their indent; fenced code shows its language and a Copy button, strings
  and comments a shade apart. A link that is not a web page's is the
  plugin's to open: the new `link` event, with the keys held.
- **Plugins back in seconds after an update.** uDeck now starts the helper of
  the version before it again as soon as it cuts every connection, not after
  10 s; the helper gives a plugin 10 s to go on its own, not 21.
- Agents (installed separately, needs this release) makes paths to files in
  its answers links: a click opens the file in the editor at its line — the
  Mac's choice, VS Code, Xcode, Cursor or Zed, a new setting — ⌘ shows it in
  Finder, ⌥ in Quick Look. It no longer waits without end for a `claude` that
  does not go when asked.

## [0.9.26] — 2026-11-27

- **The panel opens smoothly again.** 0.9.25 kept a card's measures for the
  field's suggestions — the feed's height, the room above the field — as view
  state; the panel opens on a spring that changes both on every frame, so
  each frame redrew the whole card. They no longer redraw anything.
- Why a hover at the top of the screen did not open the panel is now kept in
  the system log (it was logged at a level the system does not keep).

## [0.9.25] — 2026-11-27

- **A field suggests commands, skills and files.** An input may say what it
  suggests (`suggest`): tabs, each with a trigger — «/» at the start, «@»
  anywhere — items, recent ones, and what a searched tab found, asked for with
  the `suggest` event. uDeck draws the list above the field, taking its room
  from the feed: *All* and the plugin's tabs, groups, recent ones first; ↑↓,
  Tab, Return — which sends a command typed whole — Escape, ⌘1–9. It opens on
  a trigger typed, from the «/» button by the field, with ⌘/ (⌘⇧/ for files)
  and from the field's menu, then with a search of its own.
- Agents (installed separately, needs this release) suggests claude's
  commands in Russian — those that do nothing in a card or cost money left
  out — its skills, Codex's skills, sent to Codex as skills, and the folder's
  files on «@». /model, /effort and /clear are the card's own, as its menus;
  in Codex, /compact, /review and /new too.

## [0.9.24] — 2026-11-27

- **A live line that shows it is alive.** A badge may be `busy` — uDeck
  turns a ✻ before it, still with Reduce Motion — and have `shorter` forms:
  where its text does not fit, uDeck shows the longest form that does
  instead of letting its end go past the card's edge.
- Agents (installed separately, needs this release) shows above the field
  what the agent does and for how long this step, «тишина» in yellow when
  the CLI has said nothing for 30 s outside a running tool, the whole turn's
  time, and its tokens counting thinking as it goes.

## [0.9.23] — 2026-11-27

- **A message's photos in the feed.** A message sent with pictures shows
  them above it — one alone larger — and any other file as its icon and
  name; a click opens Quick Look over the panel, ←/→ through the message's
  files. A file in the field opens the same way before it is sent. For a
  plugin: a feed entry's `files`.
- Agents (installed separately, needs this release) sends a message's files
  to the feed this way instead of a «📎 names» line, and a picture can go
  with no words.

## [0.9.22] — 2026-11-27

- **A plugin's card comes back as it was after an update.** A resident
  plugin started again — every update of uDeck restarts it — was told its
  windows kept nothing, so Agents could not continue the session a window
  showed. It is told what each keeps now.
- Agents (installed separately) closes its sessions when uDeck stops it, so
  none is left running on its own and found «running elsewhere»; it brings
  every open session back, keeps a message written while a session restarts
  until it is up, and writes what it decided in ~/.udeck/agents/agents.log.

## [0.9.21] — 2026-11-27

- **A screenshot pastes into a card's field again.** 0.9.20's field took a
  Finder file but not a picture alone on the clipboard: Paste was greyed out
  and ⌘V did nothing. A file dropped on the field is attached, not written
  out as its path.
- Agents (the plugin, installed separately) brings back every session that
  was open after it starts again — an update of uDeck restarts it — not only
  the one a window kept; a message waiting for the step the agent is on can
  be sent at once («Отправить сейчас»); the effort shows the level the CLI
  runs with.

## [0.9.20] — 2026-11-26

- **A card always fits the panel.** A grid row's height follows the panel:
  a tab fills it exactly on any screen, density and text size, where an
  8-row card was some 20 points too tall and its top or its bottom was cut
  off. A window is its cell's size whatever its card holds.
- **The field scrolls a long message** inside, from its sixth or eighth line,
  instead of stopping at it. A paste of files is the paste itself, from any
  keyboard layout; Return sends, Shift-Return starts a line, Escape stops.
- **Typing after a click on an answer goes into the field** of that card.

## [0.9.19] — 2026-11-26

- **⌘V pastes files whatever the keyboard layout.** It was read by its letter,
  and a Russian layout's ⌘V gives «м»: a file copied in the Finder went into
  the field as its name. A layout that types Latin letters is still read by
  its letter, any other by the V key.
- **A plugin can put text into its field** (`fill` on an `input` row): once,
  after what is typed there, for the person to edit and send.
- Agents (the plugin, installed separately, needs this release) no longer
  says «Working» while nothing happens: a line above the field says what the
  agent does, the turn's time and its tokens, as the terminal does, and a
  call tried again says why. An account's limit stops the turn at once and
  the conversation goes on under another account, with what was written
  meanwhile; a session continued from the history goes on under the account
  «Авто» picks. Stop stops everything: what was written meanwhile stays in
  the feed, not sent, with «Отправить все» and «В поле», kept across restarts.

## [0.9.18] — 2026-11-25

- **A dialog opens above the panel.** 📎's dialog, the folder dialog a plugin
  asks for and the question before a plugin's command opened under the panel,
  their buttons hidden by it: macOS puts a dialog uDeck waits for back to the
  modal-panel level as it comes up, whatever level it was given. uDeck now
  raises it again while it is up.

## [0.9.17] — 2026-11-25

- **Files with a message.** A card's field that takes files (`files: true` on
  an `input` row) has 📎: files dragged onto it, pasted with ⌘V — files copied
  in the Finder, or a screenshot on the clipboard — or chosen with 📎 show
  above the text, a picture by its thumbnail and any other file by its icon,
  each with ✕, and go with the message: `submit` carries their paths in
  `files`. A paste of text is still the field's.
- Agents (the plugin, installed separately) sends them: a picture as a
  picture to Claude and to Codex, any other file by its path for the agent to
  read. Its session names now come from a model above a terminal's status
  line, its history's sessions are named once, and a Codex picture goes as
  `localImage`, as the app server takes it.

## [0.9.16] — 2026-11-25

- **A style card shows both of its variants while the look changes by
  itself**, as the big preview above does: following the Mac or the clock, the
  dark variant on the dark half and the light one on the paper. Set by hand,
  the card shows the one variant, across the seam.

## [0.9.15] — 2026-11-25

- **Calmer style cards in Settings → Look.** Each card is now a small copy of
  the big preview above it: the dark half and the paper half with their thin
  grey ruling, and the panel across the seam in the look in force now. The
  coloured stripes behind every card are gone.
- Agents (the plugin, installed separately) names its sessions: by the name
  you give with `/rename` in its field, the session's own name, a name its
  agent makes up after the first answer, or the first words said in it. Its
  history leaves out sessions that scripts ran, and every ✕ asks before it
  closes a session.

## [0.9.14] — 2026-11-25

- **A card's title opens its menu.** Where a title is followed by a menu — the
  session menu in Agents — the whole title is the button, not just the small
  arrow after it.
- **A menu option can carry a button** (`button`: `{"id", "label"}`), drawn at
  its end; a click sends `press` and leaves the menu open. Agents puts ✕ there
  to close a session from the list.
- A card's own window takes its plugin's name once the plugins are read, not
  the plugin's id.
- Escape with a card's menu open closes the menu, not the whole panel.
- Agents (the plugin, installed separately) closes a session with ✕ in its
  title line or by the session in the menu; the conversation stays in the
  history, and one that is working asks first.

## [0.9.13] — 2026-11-25

- **Cmd+Tab reaches a card's own window.** While a card is shown in a window of
  its own, uDeck is in the Dock and in the Cmd+Tab switcher, as it is while
  Settings is open; when the last such window closes, the icon goes again.
- **Plugins keep running in the helper after an update.** The helper the
  version before left running cut every connection from the new uDeck — the
  file it ran from had been replaced — so resident plugins such as Agents ran
  inside uDeck and did not outlive it. uDeck now starts such a helper again.
- Agents (the plugin, installed separately) keeps the Mac awake while an agent
  works: said on its card, with who else keeps it awake, and a sleep that
  stopped an agent said in that session.

## [0.9.12] — 2026-11-25

- **Update in one press.** Settings → General has one button, **Check and
  update**: it looks, downloads the new version, checks its signature and
  restarts uDeck into it. Before, it took **Check now**, a wait and **Update**.
  A version already found or downloaded is put in by the same button, named
  **Update**. About has it too.
- **Check and Update uDeck** in uDeck's menu does the same without opening
  Settings; what it is doing is written under it when the menu opens, and when
  there is nothing newer a notification says so.
- After an update you asked for, uDeck says "uDeck updated to …" once it is
  back, as it did after updating by itself.

## [0.9.11] — 2026-11-24

- **See the island's marks before anything waits.** Settings → Look → Island
  shows a menu bar with a notch and one without, with the ears or the glow as
  chosen; «Агент ждёт / Не ждёт» switches the preview only.
- **The style cards show what each style does.** They looked the same: each was
  a flat tint over a flat colour. Now each card is the real material over
  stripes and lines of text, so Glass blurs them, Solid covers them, Smoke dulls
  them and Ghost barely touches them.

## [0.9.10] — 2026-11-24

- **The island says when something waits for you.** On a MacBook the notch
  hid it: now ears grow beside the notch while an agent waits — a dot and how
  many — or, as chosen in Settings → Look → Island, a glow along the notch's
  edge, or ears always in the colour of how things are. Without a notch the
  island glows. Peeking at the panel shows the waiting question first, with its
  buttons, and the panel goes once it is answered.
- **A card can say what waits for the person** (`attention`): how many things,
  and the question to show first. Agents says it for every session.
- Claude Code's and Codex's protocols live in the Agents plugin now, not in
  uDeck.

## [0.9.9] — 2026-11-24

- **Each session in a place of its own.** A card that says what it shows —
  Agents does, a session — sends *that* to a tab, a window or a mini window
  from its place menu, whose heading names it, and stays on the board showing
  another. Each session is in one place: chosen where another place shows it,
  that place comes forward. *As a card* in a place of its own brings the
  session back to the board; closing it leaves the session running. Places
  open again where they were, with the same sessions, after uDeck starts again.
- **Answer from the notification.** A plugin's notification may carry buttons
  and a field to reply in, and the answer goes to the plugin without opening
  anything: Agents asks for a permission with *Allow*, *Allow in session* and
  *Deny*, a question with its options and *Own answer…*, and a finished turn
  takes the next message. Answered on the card, the notification goes away.
- **Sessions outlive uDeck.** Resident plugins run in uDeck's helper and go on
  while uDeck quits, crashes or updates; the next uDeck takes them back where
  they are, a question still waiting. macOS says once that uDeck added a
  background item.
- **The open panel goes when the pointer leaves it**, as the peek does, and
  the next reveal brings it back as it was, whatever was being typed still in
  its field. Settings → Opening chooses: back as it was, back as a peek, or
  kept open until a click past it, Escape or the shortcut, as before. It stays
  while a card's menu or a folder dialog is open, while a mouse button is
  held, and when the shortcut opened it with the pointer elsewhere.
- **What you type in a card's field survives the panel going away** — another
  application switched to, the pointer leaving it.
- **The first click on the panel always holds it.** A click on a card's title
  line, on a conversation's text or on a field left the panel a peek, and it
  took another click or two to work in it.
- **A click past the panel always closes it.** Once a card's menu had gone
  away with the panel, uDeck went on taking every click past the panel for a
  click at that menu, and the panel stayed open.

## [0.9.8] — 2026-11-24

- **Show a card wherever you want it.** A button at the end of every card's
  title line, and its right-click menu, show it *As a card*, *As a tab* (the
  whole tab of the panel), *In a window* of its own, or *In a mini window*
  that stays above every other in a corner. Its cell keeps its place on the
  board and offers *Show* and *Bring back here*; closing the window brings
  the card back. Each place remembers its own size and position, and the card
  is drawn for that size: Agents in a mini window keeps only its feed and its
  field.

## [0.9.7] — 2026-11-24

- **Trust a plugin's updates.** A checkbox under Allow — *Trust uptime's
  updates while it asks for the same* — lets a later copy from the same place
  run without asking again: a new version, and for a branch's or a pull
  request's code new content too. Anything asking for more is asked about as
  before. Settings → Plugins takes the trust back.

## [0.9.6] — 2026-11-23

- **What you type survives a question.** A question arriving above a card's
  field made it a new field and threw the text away; rows now keep who they
  are from one card to the next.
- **You can see that something runs, and what waits.** A spinner turns by the
  field while there is a Stop, and a message sent meanwhile is marked as
  queued under it.
- **A plugin's folder dialog opens above the panel**, not under it with its
  folders hidden.

## [0.9.5] — 2026-11-23

- **Choosing in a card's menu no longer closes the panel.** A choice made in a
  menu's popover — a new conversation, a saved one to continue — lies outside
  the panel, and was taken for a click past it; so was a click in the folder
  dialog a plugin asks for. Both now count as uDeck's own.
- **Working in a resident plugin's card holds a panel that was only peeking.**
  Its menus, buttons and field take their clicks themselves, so the panel did
  not hear them as the click that holds it, and let go when the pointer went
  to a popover or a dialog.

## [0.9.4] — 2026-11-22

The Agents card gets its new look, and the cards of resident plugins get the
parts it is made of — every plugin can use them.

- **A card can open with a title line of its own.** A new `bar` row holds a
  title with a dot of its state, menus, tags, badges and small buttons; a card
  that starts with one has it drawn as its window's title line instead of the
  plugin's name.
- **Menus.** A bar's menu or button, or the menus of an input, open a list of
  options grouped under headings, the chosen one checked, with a note under
  them; choosing one tells the plugin.
- **Badges** — a state, a count, a figure — tinted by meaning; one with a fill
  fills like a battery, for how full something is.
- **The message field as a panel.** With menus, the field is drawn with the
  text on top and the menus, Stop and Send under it. Shift-Return starts a new
  line in any field; Return sends.
- **A conversation reads better.** Two or more tool calls in a row fold into
  one line, «4 actions · Bash ×2, Read ×2», that opens to them; an answer's
  lists, headings and code are drawn as such; an answer can say who gave it.
- **A plugin exiting while uDeck tells it something no longer takes uDeck
  down.** Writing to a program whose input was just closed raised an exception
  no Swift code could catch.
- **Plugin authors:** all of it is in `docs/plugin-api.md`; say
  `"minUDeck": "0.9.4"` to use it.

## [0.9.3] — 2026-11-22

- **A resident plugin's card no longer goes blank when nothing happens.** Its
  card was aged like a producer's: three minutes after the last change it was
  hidden as "silent since", though the plugin was running and simply had
  nothing new to say. While its process runs, a card with no `ttl` of its own
  stays; once the process exits it ages as before.

## [0.9.2] — 2026-11-22

A conversation on a card no longer slows the panel down.

- **A card with a feed fills its window.** The feed takes the room and scrolls
  inside; what is under it — a question, the field to answer in — stays in
  view. Before, the whole card scrolled as one, the field could end up out of
  sight under a long conversation, and every entry was laid out at once, which
  is what made the panel slow.
- **The feed reads over any glass.** It sits on a dense backing instead of
  showing whatever is behind the panel through the text.
- **Refresh no longer breaks a resident plugin's card.** Refresh, showing the
  panel or a change in the plugins folder ran every plugin as a producer; a
  resident plugin answered "not implemented in this version", and that was
  shown over its live card.
- **A busy plugin cannot keep the panel busy.** What a resident plugin prints
  is read off the main thread, and its card is redrawn at most ten times a
  second, the newest one winning.
- **Plugin authors:** resident plugins and the rows that take input are now
  described in `docs/plugin-api.md`.

## [0.9.1] — 2026-11-22

uDeck is only the board that holds plugins: the chat window 0.9.0 brought is
taken out again, and what it did comes back as a plugin. For that, uDeck now
runs resident plugins and lets their cards take input.

- **Resident plugins run.** A plugin of kind `resident` is started once and
  kept running while it is placed, enabled and allowed — whether or not the
  panel is out — and started again, after a growing pause, if it exits. It
  prints its card whenever it changes; it may ask for a macOS notification
  (a click shows the panel and tells it) or for a folder.
- **Cards that take input.** Four new row kinds for resident plugins: `chips`
  (a choice among things the plugin keeps), `feed` (a conversation or running
  log, newest last), `ask` (a question with its answers as buttons) and `input`
  (a text field, with Stop). What the person does goes back to the plugin as
  an event; uDeck draws everything and knows nothing of what a plugin is about.
- **The chat window is gone.** Its sessions continue in the Agents plugin
  (Claude Code sessions on a card), installed as a plugin.

## [0.9.0] — 2026-11-22

The chat: Claude Code sessions inside uDeck. 0.9.0 adds nothing to the plugin
contract. The update to it goes by 0.8.8's rule.

- **A chat window.** The status menu's Chat… opens it: sessions down the side,
  the chosen one beside them. A new session starts in a folder you choose,
  under the account you choose — the main one, or any `~/.claude-<name>`
  folder with a login of its own.
- **Your own Claude Code, as it is.** uDeck runs the `claude` your shell finds,
  with your shell's environment, in stream-json mode: your settings, hooks,
  plugins and MCP servers apply as in the terminal. Variables that would bill
  an API key instead of the subscription are left out.
- **The conversation.** The answer arrives word by word; each tool call is one
  line that opens to its result; permissions and questions are cards with
  buttons. Return sends, Option-Return starts a new line, Escape or Stop
  interrupts, and a message sent during a turn waits behind it.
- **History.** The most recent saved sessions; opening one shows its
  conversation and continues it where it stopped — sessions are the same ones
  the terminal uses, in both directions.
- **Not yet.** A session ends when uDeck quits, as one in a terminal does, and
  continues from History; the helper that keeps sessions running, a
  notification when one waits for you, model and effort controls, the context
  bar, @-files and images come next.

## [0.8.15] — 2026-11-22

The first release signed with a Developer ID and notarised by Apple. 0.8.15
adds nothing to the plugin contract. The update to it goes by 0.8.8's rule.

- **Signed and notarised.** uDeck, its udeck-plugin command and the chat's
  helper are signed by "Developer ID Application: Ilia Volkov (W27Z66HA4N)"
  with a secure timestamp, and the bundle carries Apple's notarisation ticket:
  a downloaded copy opens on any Mac without the right-click-and-Open step.
  Updates from earlier, ad-hoc signed copies are accepted as before — they are
  checked by the same EdDSA key.
- **No provisioning profile, ever.** The build refuses a bundle that carries
  one: uDeck registers no device and takes none of the account's device slots.
- **The chat's helper travels in the bundle, unused.** `udeck-agentd` and its
  launch agent are inside (Contents/Helpers, Contents/Library/LaunchAgents),
  so that the chat, when it comes, keeps its agents running while uDeck quits,
  crashes or updates. Nothing registers it yet: this release starts no
  process it did not start before.

## [0.8.14] — 2026-11-20

Look's Fine tuning redrawn, and a fix to By panel state. 0.8.14 adds nothing
to the plugin contract. The update to it goes by 0.8.8's rule.

- **Fine tuning as rows.** Every knob is a row of the form: its name on the
  left, its control on the right, a line between rows — the same ten knobs as
  before, nothing taken away. On By panel state each row keeps its chain.
- **By panel state no longer pushes the window sideways.** At the size the
  settings window opens at, the page was wider than its column and moved the
  whole window's content 25 points to the left, sidebar included (0.8.13 did
  it too). The preview is narrower and the variant picker has its own row;
  the lab check that holds every section under the title bar now holds each
  one to its left edge as well.

## [0.8.13] — 2026-11-20

A fix to 0.8.12's Plugins pane. 0.8.13 adds nothing to the plugin contract.
The update to it goes by 0.8.8's rule.

- **Settings no longer slides under its title bar on Plugins.** At the size
  the window opens at, the Plugins pane pushed the whole window's content up:
  the sidebar's first rows and the pane's title hid under the title bar and
  the tabs were cut by it. The pane's title, tabs and page now scroll as one,
  and everything starts where it does on the other sections.

## [0.8.12] — 2026-11-19

Settings' redesign, fourth part: Plugins. 0.8.12 adds nothing to the plugin
contract. The update to it goes by 0.8.8's rule.

- **Four tabs instead of one long page.** Installed, Catalogue, Sources and
  For developers, each with its icon and a line saying what it holds. The
  Catalogue tab, and the Plugins row in the sidebar, show how many updates
  wait as a blue arrow and a number.
- **Installed: a list and a card.** Each plugin's line says the one thing
  worth a glance — waiting for permission, an update, off, a failed run, on.
  The chosen plugin's card shows everything at once (More is gone): what it
  asks for, where it came from, its own settings, its last run, and Earlier
  versions…, Show in Finder and Remove along the bottom.
- **Catalogue: Update all (N).** Every update waiting, one after another, as
  each row's Update would; one that has to warn first is left to its row and
  named under the button. A row with an update shows "1.2.0 → 1.3.0". Your
  sources' plugins are listed here too, under each source's name.
- **Sources** holds the sources and Install from a link…; **For developers**
  holds Link a folder…, the run log, where to look for commands and the
  `udeck-plugin` command.
- The sidebar is wide enough for its Russian names.

## [0.8.11] — 2026-11-19

Settings' redesign, third part: Look. 0.8.11 adds nothing to the plugin
contract. The update to it goes by 0.8.8's rule.

- **Appearance and style, apart.** Whether the panel is light or dark is one
  row — Match the system, Light or Dark — and what it is made of is a style:
  Glass, Solid, Smoke or Ghost. Each style holds a light and a dark variant,
  and uDeck wears the one the appearance asks for, so a style is one click.
  While the panel follows the Mac, the page shows it both ways side by side.
- **Your own style.** Fine tuning edits either variant, every knob as before;
  Save style… keeps both under a name, and it joins the cards. Looks saved by
  an older uDeck become styles that wear the same look in both.
- **By panel state** sets up the states as before, can save a group's look as
  a style, and a style chosen on the main page reaches the states set up on
  their own, each keeping how visible it is.
- Changing by the clock instead of with the Mac moved into fine tuning.
- Plugins follows in the next release.

## [0.8.10] — 2026-11-19

Settings' redesign, second part: Opening. 0.8.10 adds nothing to the plugin
contract. The update to it goes by 0.8.8's rule.

- **The top edge, drawn.** Beside the gesture's three sliders, a small picture
  of the top of the screen shows where the cursor opens the panel; the sliders
  are plain bars, and the first says which way it cuts.
- **The shortcut is recorded, not spelled.** Click the field and press the new
  combination — it replaces the four modifier buttons and the list of keys.
  Escape cancels. A combination that would take typing (⇧U) or a menu command
  (⌘W) away from every application is refused with the reason. The field
  works with the shortcut switched off, and recording one switches it on.
- **Behaviour** gathers what the panel does once it is out: retracting when you
  switch applications, opening over fullscreen ones, and keeping plugins
  running while the panel is away — moved here from Plugins.
- Look and Plugins follow in the next releases.

## [0.8.9] — 2026-11-19

Settings begin their redesign: the sidebar of System Settings, General with
uDeck's own updates, and About as a card. 0.8.9 adds nothing to the plugin
contract. The update to it goes by 0.8.8's rule.

- **A sidebar as System Settings draws one.** Each section has its symbol on a
  square of its own colour; Plugins says how many plugin updates wait with an
  arrow and a number.
- **General holds uDeck's updates.** Open at Login and the language, then
  Updates: what is installed and what was found, **Check now** and **Update**,
  automatic checks, what happens when a new version is out, and notifications —
  rows on grouped panels, each control at the right and what it does under it.
  A notification about an update opens General.
- **About is a card**: the icon, the version, **Check for updates** (and
  **Update** when there is something to put in), what's new, then this build.
- Opening, Look and Plugins follow in the next releases, as chosen on the
  redesign canvas.

## [0.8.8] — 2026-11-18

Settings opened from the panel comes up in front. 0.8.8 adds nothing to the
plugin contract. The update to it goes by 0.8.7's rule.

- **Settings opened from the panel's gear is the active window.** It came up
  behind the application you were in before the panel (2026-11-18: "when I
  press the settings, they do not become the active window"): the panel gave
  the keyboard back to that application as it closed, and its window came
  forward over Settings. Now the panel keeps the keyboard for Settings, which
  comes up on top with uDeck's menus in the menu bar; closing Settings gives
  the keyboard back to the application from before. The same goes for
  **Settings…** in uDeck's menu and for a notification about an update.
- **Lab**: `settings.opened-from-the-panel-in-front`, and a command of the
  accessibility helper's own that reads the window server's order of windows —
  which window is over which, something no accessibility attribute says.

## [0.8.7] — 2026-11-18

A plugin can be put on a tab that has cards already, and a source is added at
once after Sign in. 0.8.7 adds nothing to the plugin contract. The update to it
goes by 0.8.6's rule.

- **+ Plugin at the top of the panel, and Add plugin on a right-click.** A
  plugin could be put only on an empty tab; on a tab with cards there was no
  way to add another (2026-11-18: "I don't understand how to add another
  plugin to the tab"). **+ Plugin** opens the installed plugins in the panel
  and puts the one chosen on the tab showing, in its first gap; a right-click
  on a free cell, **Add plugin** ▸ a plugin, puts it in that column.
- **A source found after Sign in, or with a token, is added at once.** Until
  now it waited for a second **Add**: on 2026-11-18 the operator signed in to a
  private repository, did not see that Add was still wanted, and started over.
  A source looked up without a token still shows what it is before **Add**.
- **Lab**: `plugins.add-to-a-tab`; the Sign in and token steps no longer press
  Add. A SwiftUI `Menu` in the panel, and a transparent layer under its grid,
  each made the lab's accessibility walk of the panel end in an exception: the
  list is drawn in the panel, and the right-click is the grid's own.

## [0.8.6] — 2026-11-17

What uDeck does with a new version is your choice, and it can tell you about
one in a notification. 0.8.6 adds nothing to the plugin contract. The update
*to* 0.8.6 goes by 0.8.5's rule: found within the hour and put in by itself.

- **When a new version is out — your choice in Settings → About.** *Only tell
  me* downloads nothing until you press Update; *Download it ahead and wait for
  Update* downloads it and checks its signature at once, so Update is only a
  restart; *Download and install it by itself* is how uDeck has updated since
  0.8.1, and stays the default. The first launch after 0.8.5 keeps what its one
  switch, *Install updates automatically*, meant: on, install by itself; off,
  only tell. The button is **Update** whichever it is, and **What's new** opens
  the release's page.
- **A notification about a new version**, on as uDeck ships, once for each
  version: found, with **Update** and **Later**; downloaded, the same; or, after
  a restart into it by itself, that uDeck updated. macOS asks whether uDeck may
  send notifications the first time it has one to send. Clicking one opens
  Settings → About. An application signed ad hoc, as uDeck is until it has a
  Developer ID, is refused macOS's current notification API before anybody is
  asked ("Notifications are not allowed for this application"), so uDeck uses
  the older one — measured on a real Mac: macOS asked, Allow, and the banner
  showed — through which macOS does not say whether you refused, so "Don't
  Allow" at its question costs that version's notice; with a Developer ID,
  About will say so and open macOS's notification settings.
- **A version found and not put in no longer stops the hourly check.** Until
  now a found version held Sparkle's session until Install, and no check
  happened meanwhile: on 2026-11-17 a Check now found 0.8.4 at 12:07 UTC, and
  0.8.5, out at 14:32, could not be found until Install. In *Only tell me* the
  next hour's check happens, and Check now asks again. A version *downloaded*
  ahead still waits for Update, and no check happens meanwhile: Sparkle's
  session is held until Update, or until uDeck quits and the download goes in.
- **Lab**: `updates.tells-when-found` (the notice sent, nothing downloaded,
  Check now reaching the feed again) and `updates.downloads-ahead` (downloaded,
  the notice sent, no restart by itself, Update with the feed gone puts the
  download in); `updates.installs-by-itself` now also waits for the notice that
  uDeck updated; `updates.notice-shows` holds the banner itself, after a banner
  of macOS's own as the control — a GitHub runner shows none, so there it
  cannot check.

## [0.8.5] — 2026-11-17

uDeck looks for an update once an hour instead of once a day. 0.8.5 adds
nothing to the plugin contract. The update *to* 0.8.5 still goes by 0.8.4's
rule — the uDeck running decides when to look — so a 0.8.4 finds it at its
daily look, or when you press Check now.

- **uDeck looks for an update about once an hour while it runs**, not once a
  day, and what it finds goes in by itself as before. An hour is the least
  Sparkle allows. On 2026-11-17 0.8.4 was
  published at 11:06 UTC, and a 0.8.3 that had last looked at 03:01 would have
  looked again only at 03:01 the next day. Each look is one request for the
  appcast on github.com, as before, and none is made while an update it found is
  waiting for Update or for its restart. Settings → About, README and
  `SECURITY.md` say an hour.
- **Lab**: `updates.it-looks-every-hour` writes uDeck's last look as an hour
  less 40 s ago by the guest's clock, starts it, presses nothing, and the feed
  must hear it when the hour is up, judged on the feed's own stamp — red for the
  plist as 0.8.4 shipped it, and for a uDeck that looks at every launch.

## [0.8.4] — 2026-11-17

A settings window left open no longer holds an update. 0.8.4 adds nothing to
the plugin contract. The update *to* 0.8.4 still goes by 0.8.3's rule — the
uDeck running decides when to restart — so a window left open holds that one.

- **A settings window left open no longer holds an update.** Settings holds
  uDeck's restart into an update only while it is in use: touched in the last
  three minutes — thirty with a form open in it, a source being added or a
  token pasted — or in front of you while you are at the Mac, for ten minutes
  of stillness and thirty from your last click. Before, it held it
  for as long as the window was on the screen — on 2026-11-17 a 0.8.1 downloaded
  0.8.3 at 04:01 and restarted into it at 07:39, a minute after a window left
  open behind others was closed. A restart with Settings open opens it again
  where it was: its pane and its place on the screen, in front only if it was
  in front, in the Dock if it was minimized. A log out or a shut down while an
  update is going in opens nothing at the next login.
- **A Sign in under way holds the restart too**, as the panel, a plugin's
  install and a card action do; the code expires by itself, so it never holds
  for long.
- **uDeck's log says what holds the restart**, each time that changes:
  `log show --predicate 'subsystem == "place.unicorns.udeck" AND category == "updates"'`.

## [0.8.3] — 2026-11-16

What an audit of 0.8.2 found, fixed. 0.8.3 adds nothing to the plugin contract.

- **One word uDeck does not know no longer costs the settings file.** An
  island state, a hot-key modifier or a preset id that this uDeck has no name
  for — one a later uDeck wrote — is dropped on its own; before, the whole file
  was refused and every setting went back to its default.
- **A plugin that writes past the output limit and exits at once is said to
  have run past it.** Before, a producer quick enough to exit before the limit's
  watcher looked was taken for a clean run.
- **Installing a plugin while uDeck checks the installed ones keeps what the
  install wrote.** An install, update, removal or link stops the check under
  way, and the check writes only while none runs; it starts again after each.
- **The theme editor moves one shared value alone.** With a link selected, a
  value marked the same everywhere moves into the theme's look by itself,
  never the link's whole look with it.
- **udeck-plugin uses its folder in the temporary folder only while it is its
  own.** A folder, not a link, of this user's, that nobody else may write in,
  made `0700` with its scratch folders: on a shared Linux `/tmp` nobody can make
  it first and swap what `pin`, `check` or `run` write there.
- **The disk-space example pools only volumes that share a pool.** Partitions of
  one disk that is not APFS are rows of their own; two partitions of exactly
  one size and exactly the same free space still pool, as its README says.

## [0.8.2] — 2026-11-16

**Sign in** for sources of one's own — the last of stage 4 of
[docs/plugin-repository.md](docs/plugin-repository.md#sign-in). 0.8.2 adds
nothing to the plugin contract.

- **Sign in with GitHub, or with GitLab.** A private source's token step, and
  **Token…** on a source, offer Sign in before the token's field: uDeck shows a
  code, you enter it on the host's page — **Copy the code and open…** opens it
  when you press it, never by itself — and the source is read with what the host
  gives, kept in the Keychain like a pasted token. GitHub signs in through the
  uDeck Plugins app, which reads only the repositories you install it on
  (contents, read-only); a `404` right after says to install it, with the page
  that does. gitlab.com through uDeck's own application; a GitLab of your own
  through an application registered there, whose id you paste under
  *Application ID on <host>*. Without an application there is no button.
- **GitLab tokens from Sign in renew themselves**, a minute before they end, the
  new pair written to the Keychain before it is used; one the host refuses says
  *Signed out of <host>: sign in again.* GitHub's do not expire: GitHub renews a
  token only with the app's secret, which uDeck does not keep.

## [0.8.1] — 2026-11-14

uDeck puts its own updates in place by itself now. 0.8.1 adds nothing to the
plugin contract.

- **uDeck installs its updates by itself.** What its daily check finds is
  downloaded, its signature checked, and put in place with nothing pressed:
  uDeck restarts into it as soon as the panel is away, your plugins, windows and
  settings kept. **Settings → About → Install updates automatically**, on as
  uDeck ships, turns that off; an update then waits there for **Update**, as one
  **Check now** finds always does. (0.8.0 and older look once a day and wait for
  the press: from them, this is one press more.)

## [0.8.0] — 2026-11-14

Plugins come from sources of one's own now — stage 4 of
[docs/plugin-repository.md](docs/plugin-repository.md#stages), all but **Sign
in**. Under **Settings → Plugins → Your sources**, a GitHub repository or a
GitLab project — gitlab.com's or your own GitLab's — is added by its address
and read from its own host, by the number its host knows it by, so a rename
follows it and a new repository at the old name is never read in its place. A
private one is read with a token you paste once, checked against that address
and kept in the Keychain: sent only to that host, never across a redirect or to
a raw host, and taken back the moment the source points elsewhere. A source's
plugins are **Unverified** and ask before they run whenever their code changes,
until you **Trust…** the source: its default branch's plugins are then marked
**Trusted source: <name>**, keep your decision for each version — for that
source alone — and update themselves like verified ones. **Official
catalogue** off stops none of it. Every screen of it is in English and Russian.
0.8.0 adds nothing to the plugin contract.

- **Going back to 0.7.0.** 0.7.0 shows a copy from a source of one's own as
  **Unverified**, trusted or not, asks before it runs it, and cannot update or
  reinstall it. It leaves `sources.json`, `~/.udeck/catalogue/<id>/` and the
  Keychain item of tokens untouched, for a later uDeck to read again, where the
  copies are the source's — and trusted — as before.
- **Every message names what it is about.** A problem with the official
  catalogue, a link or a history read is said as a sentence naming the
  repository — never "GitHub could not be found", never an error's Swift
  description. The consent card's lines of what a plugin asks for are in
  uDeck's language, Russian included, as the rest of the card is.
- **Trust… on a source.** A source's block offers **Trust…**, which says in
  full what trusting it means before **Trust** does it, and **Stop trusting…**.
  Its default branch's copies are marked **Trusted source: <name>** — on their
  rows, the source's catalogue rows and its block — keep the permission
  decision for each version, update themselves under **Update verified and
  trusted plugins by themselves** (shown while a source is trusted, even with
  **Official catalogue** off), and the card asking about one says whose
  guarantee it is. **Stop trusting**, **Remove…** of a trusted source and a
  `sources.json` that stops trusting it take effect at once, before anything
  is hashed again: its copies are Unverified, nothing of them updates itself,
  and each asks again before it next runs.
- **Trust, underneath.** A source of one's own can be trusted (`trustedAt` in
  `sources.json`): a copy of its default branch,
  exactly as installed, stands **Trusted source** — never Verified — and is
  recorded `trusted` by it; its permission decision is held to its version, as
  a verified copy's is, and to that source: a decision now records the source
  of the copy it was made for (`decidedForSource`), one written before — or by
  0.7.0 — counts as the official source's, so that the official uptime's
  decision never runs another source's uptime under the same version. A
  decision is carried across a swap only between two copies with the same
  guarantee, and a trusted copy updates itself as a verified one does.
- **Private repositories as sources, with a token.** When **Look up** cannot
  find a repository, it may be private: the step under it opens the host's page
  for a read-only token with its fields filled in, and a token pasted there is
  checked with one request, sent to the address looked up and no other — one of
  the other provider's, by its prefix, is not sent at all — and kept only when it
  read the repository. A source's **Token…** replaces it or forgets it. Every
  request asks the token's lease first: **Forget the token**, **Remove…**,
  `sources.json` switched to no token or to another repository, and the host's
  `401` take it back from every read and install under way, and a refused token
  is not sent again — not by the clock, not when Settings opens, not by an
  install retrying — until **Check now** or **Token…**. A source read with a token
  is never read without one: after a relaunch an install or a history read looks
  its token up first, and a token missing from the Keychain is said, not worked
  around. **Remove…** forgets the token first, and keeps the source, saying why,
  when the Keychain cannot be written.
- **⌘V, ⌘C, ⌘X, ⌘A and ⌘Z work in Settings' fields.** uDeck had no main menu,
  and AppKit finds a field's key equivalents there: ⌘V pasted nothing, a token
  under **Token…** or the token step included — only the field's own menu
  could. uDeck now has one, with **Edit** in the language in force, shown in the
  menu bar while Settings is open. Found by the lab's
  `plugins.source-token-clipboard`.
- **A token given under Token… is used at once, whatever the limit without one
  said.** A source whose reads without a token ran into the hour's limit kept
  that block for the token too: the read with it sent nothing until the
  address's hour was over. A token kept now starts from what its host says of
  it. Found by the lab's smoke against the real GitHub, from a runner whose
  address had none of its sixty left.
- **A GitLab token whose scope falls short is said as the scope it wants.**
  GitLab's `403 insufficient_scope` names every scope that would do, joined by
  spaces (`api read_api`); uDeck read only an answer naming one, and said the
  rest as a bare *HTTP 403*. It now says *wants a token with read_api* when
  `read_api` is among them, and the first scope GitLab names otherwise — still
  never anything but a scope GitLab has.
- **Tokens, underneath** (not yet offered on any screen). A source's token is
  kept in one Keychain item, bound to the provider, the number and the origin
  it was checked with, and handed out only for requests to that origin, over
  HTTPS or to this machine: never to GitHub's raw host — a GitHub source read
  with a token takes its files from the API's contents endpoint — never on the
  official catalogue, never across a redirect, which a request carrying a token
  refuses. A Keychain that will not be read is remembered, and asked again only
  when the person asks; every change reads the item afresh and writes nothing
  after a failed read. A `401`, a `403`, a `404` and a move are said as what
  they say of the token, in English and Russian, and no error of a request that
  carried a token quotes its answer. GitHub's `401` and a move without a token
  are said as before.
- **Earlier versions… on GitLab costs six requests, not fifty-one.** The
  manifests of a dozen commits come in one request to GitLab's GraphQL — the
  project by the path the source has now, believed only when the answer comes
  from where it was asked and names the source's number, each file only when it
  hashes to the blob id given with it, one past 5 MB left out; a GitLab whose
  ceiling is lower is asked for as many as fit, and one without GraphQL is
  asked through the files API, by the number, as before. On any host, what a
  read found at each commit is kept in `catalogue/<source>/versions/<id>.json`,
  so a read after the head moved asks only about the commits it brought, and a
  commit whose listing the catalogue keeps — the head's — is not asked about.
- **Back to from a pull request's copy no longer pins the verified copy.**
  Back along the copy's own line — an update undone — still pins it; back from
  another line of history — a pull request or a branch tried, a copy of
  another source — puts the copy back as it was, pinned only if it was, so a
  verified copy returned to goes on updating itself. `installed.json`'s
  `previous` now names the source it was a copy of, and its pin when it had
  one (`source`, `pinned`): **Back to** finds a source renamed since by its id,
  and never takes a copy from another source added at a removed one's old
  address. 0.7.0 reads past both keys and drops them when it writes the record.
- **A manifest past 5 MB on GitLab is said as rule 8 says it** — *plugins/…/
  manifest.json is 6.0 MB; one file of a plugin may be up to 5 MB.* — and, its
  blob id being its content's, not asked for again at every read.
- A GitHub source's describe that names no number is not believed, as a
  GitLab's was not already; a link into a GitLab project added is told apart in
  any case and over `http://` too, and an `http://` GitLab link offers its page
  over HTTPS to **Add as a source…**.
- **A public GitLab project as a source of its own** — on gitlab.com, or on a
  GitLab of one's own at `https://<host>/api/v4`. **Add a source…** takes its
  page as the browser shows it, nested groups, `/-/` pages, `.git` and a port
  included; **Look up** asks for it by its encoded path once
  (`/api/v4/projects/group%2Fproject`) and then, by the number GitLab knows it
  by, for its default branch's head and its passport; a host whose `404` is not
  GitLab's *did not answer as GitLab*. From then on it is read by its number
  alone — `/api/v4/projects/{id}/…`: its root, and `plugins/` only when the root
  has one, page after page; every file through the files API, hashed against
  the listing; a rename written back under the same id — and installed,
  updated, put back, reinstalled and given its earlier versions through it,
  **Unverified**. GitLab's listings give no sizes: a row says *4 files* and no
  bytes, and a file past 5 MB, or files past 10 MB, are refused as they arrive,
  nothing installed and staging empty. GitLab's limits are read without the
  `x-`, and gitlab.com's two limiters are kept apart by name, each GitLab source
  with a limit of its own: a `429` stops that source alone, and says *gitlab.com
  asked uDeck to wait …*, with what a token would change on gitlab.com. *Open on
  <host>* opens its pages, on the real host. A manifest past 5 MB is its plugin's
  alone, and a description naming no number, or another's, renames nothing.
  **Install from a link…** of a GitLab project's page — a port and all — says
  *… is not GitHub. A GitLab project can be added as a source of its own.* with
  **Add as a source…**, and once the project is added, a link into it is refused
  as a GitHub source's is. **Official catalogue**'s words
  now say what it governs: no request to the official repository, nor to its
  forks for **Install from a link…**. **Earlier versions…** of an official copy
  goes from the screen while its address belongs to another repository, and a
  link looked up before is said to be refused; a copy updated after its source
  was renamed keeps its previous copy under the name the source has now, so
  **Back to** is offered; and a catalogue's state is written one write at a
  time. A test build says where it reads each GitLab from (`UDeckPluginsHostMap`,
  which a build as shipped never carries). `grants.json`, `followed.json` and
  `settings.json` keep their shape.
- **A public GitHub repository as a source of its own.** Settings → Plugins →
  **Your sources** → **Add a source…** takes a github.com repository's address
  as the browser shows it; **Look up** asks for it by its name once, then for
  its head by the number GitHub knows it by, and for its passport, and **Add**
  writes it into `~/.udeck/sources.json` with the id derived from that number.
  From then on it is a catalogue of its own, read by its number alone —
  `/repositories/{id}/…` — on the official catalogue's schedule, with its own
  **Check now** and **Remove…**: **Install**, **Update**, **Earlier
  versions…**, **Back to** and **Reinstall** of its copies go through it, never
  the official repository, and its plugins are **Unverified** and ask before
  they run, saying *Nobody verified this code: it comes from the default branch
  of …, a source you have not trusted.* A rename GitHub reports is written back
  under the same id, and nothing asks the old name, where another repository
  may be by then. One id is one copy across sources: a source's row over the
  official copy offers **Install from here…**, the official row over a source's
  copy **Switch to verified**, and each warning names both. A source removed
  takes its entry and its cache with it; its copies stay, run, and say the
  source is no longer added, and nothing reinstalls or puts them back until it
  is added again. **Official catalogue** now governs the official repository
  alone: off, the sources added are still read until they are removed. **Install
  from a link…** of a repository that is no fork offers **Add as a source…**,
  and a link into a source added is refused before any request. The official
  repository's daily describe is held to its number, 1393324153
  (`UDeckPluginsRepositoryID`): another number stops its catalogue, before
  anything of the other repository is read, until a describe answers the
  official number again; meanwhile no verified plugin updates itself, the
  catalogue's rows are taken off the screen, its copies are offered no update,
  reinstall or earlier version, and no **Back to** a copy of the official
  repository, and **Install from a link…** says
  why before any request. **Earlier versions…** lists, and installs from, the
  history of the source the copy is of now. A test build says where it reads
  github.com from.
  `installed.json`, `grants.json`, `followed.json` and `settings.json` keep
  their shape; the released 0.7.0, run over these files, shows a source's copy
  as **Unverified**, asks before it runs it, and leaves `sources.json` and
  `catalogue/<id>/` as they were.
- **Sources of one's own, underneath.** The ground for stage 4 of
  [docs/plugin-repository.md](docs/plugin-repository.md#stages), which nothing
  in uDeck reads or offers yet: Settings is as it was, and no request is new.
  `~/.udeck/sources.json` — a GitHub repository or a GitLab project per entry,
  known by the number its host gives it (`remoteID`), never with a secret in
  it — is read and written: a key uDeck does not know is ignored and written
  back as it was, an entry it cannot use is left out with its reason and
  written back as it was, and the whole file is broken, and never written
  over, when an entry's id is not the one derived from its provider, host and
  number, when two entries share an id or a repository — entries left out
  counted, so Add refuses one beside them — or when it does not parse. A
  source's id is the host, the repository's last name and 8 hexadecimal digits
  of SHA-256 over provider, host and number, so a renamed repository keeps it
  and a new one at the old name gets another. An address pasted as a browser
  shows it is read as the repository or the project it names — github.com's,
  gitlab.com's or a GitLab of one's own, with a port, nested groups and `/-/`
  pages — and refused before any request when it is `http://`, git's SSH
  address, holds a login, is a github.com page that is no repository, or is
  the official repository. A source's name on screen is its passport's with
  controls, format characters and line and paragraph separators taken out,
  inside a bidirectional isolate — or its address, when there is no name,
  nothing is left of it, or it is the official passport's or *uDeck plugins*.
  Underneath the catalogue, a copy now says which source it is a copy of: its
  row in another source's catalogue, the update offered only from its own
  source's head, a switch between two sources' default branches warned of and
  named, **Back to** of a copy whose source is gone not offered, its check
  against its own source's head, and one schedule of updates by themselves per
  source; and the GitHub client can name a repository by its number,
  `/repositories/{id}/…`, and so named asks of no other repository, nor of its
  own by a name it had before. The official catalogue says and does what it
  did. `installed.json`, `grants.json`, `followed.json` and `settings.json`
  keep their shape: the files 0.7.0 wrote read as they did, and are written
  back byte for byte — `settings.json` but for the order of the shortcut's
  modifiers, which 0.7.0 does not keep from one run to the next either.

## [0.7.0] — 2026-10-17

Plugins come from pull requests and branches now, and the verified ones keep
themselves up to date — stage 3 of
[docs/plugin-repository.md](docs/plugin-repository.md#stages). **Install from a
link…** takes a pull request or a branch of the official plugin repository, or
a branch of a fork of it, and installs a plugin from there as **Unverified**:
said wherever the plugin is, asked about before it runs whenever its code
changes, followed along its own line and offered what that line has, never
updated by itself. Once exactly that folder is merged it is **Verified**, with
nothing downloaded. A verified plugin updates itself after a read of the
catalogue when its new version asks for exactly what the old one asked. Every
screen of it is in English and Russian.

- **Verified plugins update themselves.** After a read of the official
  catalogue that finds a new version of a **Verified** plugin asking for
  exactly the permissions the installed one asks for, uDeck puts it in place
  with nothing pressed — the update **Update** makes, one plugin at a time,
  its window kept and `previous` written — and its row says *Updated by itself
  on October 10, 2026*, with **Back to** as after any update. A new version that
  asks for different permissions is only offered, and its row says *1.3.0
  available, asks for different permissions*; a plugin changed on disk, one
  holding a file of yours such as a `.env`, a linked folder and one kept at an
  earlier version are only offered too — asked again at the moment of the swap,
  so that a file of yours put there while it downloads leaves it as it was. An
  update by itself never ends a card action: it waits, and is asked about again
  every minute. A failed one is said on the row and tried again after the next
  read. **Settings → Plugins →
  Update verified plugins by themselves** turns it off (`autoUpdateVerified` in
  `settings.json`); it is on as uDeck ships, and does nothing while **Official
  catalogue** is off. README, SECURITY.md and docs/plugin-repository.md no
  longer say that no plugin is installed by itself.
- **A new version asking for what the old one asked does not ask again.** When
  one **Verified** copy replaces another — **Update**, **Switch to**, **Back
  to**, an earlier version, or an update by itself — and the new manifest asks
  for exactly the same permissions, byte for byte, your permission decision is
  carried to the new version, a refusal included, and the card goes on running.
  Anything else asks on the card, as before. `installed.json` gains an
  `automatic: true` on a copy uDeck put in place by itself; a uDeck from before
  reads it and skips the key.
- **Install from a link…** Settings → Plugins takes a link to a pull request or
  a branch of the official repository, pasted as the browser shows it, and
  lists the plugins there that are not what the catalogue has — new, or
  changed — each marked **Unverified**. **Install** takes one exactly as a
  catalogue row does, at the commit the link was read at, through the official
  repository: a pull request opened from a fork is read by commit there, never
  from the fork. A link to one commit or another host is refused with what it
  is, before anything is asked — and another repository that is no fork of the
  official one once GitHub has said so. Over the verified copy,
  **Install** first says what goes and what comes — *uptime is the verified
  1.0.0 from github.com/…; installing 1.0.1 from pull request #3 at a1b2c3d
  replaces it*, and that the code that comes asks before it runs — and
  **Switch to verified 1.0.0**, on the catalogue row and on the plugin's own,
  goes back the same way, its folder there or gone; the copy replaced is kept
  as **Back to**. **Unverified** is said on the plugin's row, with the pull
  request or the branch and a link to its page, on the header of each of its
  windows, and on its card's question, which says where the code comes from;
  a plugin that asks for nothing can be allowed or declined in Settings too.
  Such a copy is never offered an update against the catalogue, and never
  updates by itself. Off with **Official catalogue**, as every request about
  plugins.
- **Branches of forks.** **Install from a link…** takes a branch of a fork of
  the official repository, `github.com/someone/udeck-plugins/tree/x`, a folder
  under it, or a fork's own page for its default branch. uDeck first asks
  GitHub whether that repository is a fork of the official one — one request,
  `GET /repos/{owner}/{repo}` — and refuses any other repository there, with
  what it is and nothing more asked of it; a fork's branch is then read from
  the fork itself, its files fetched from the fork's raw host, by a client for
  the fork that counts against the same hourly limit as the official
  repository's. The copy is recorded with the fork as its repository,
  **Unverified**, named with its fork wherever its line is named — *Unverified ·
  branch x of someone/udeck-plugins at a1b2c3d*, in English and Russian — its
  branch followed in the fork, compared there, offered there, and put back from
  there by **Back to**. A copy installed from a link is now followed from what
  **Look up** heard only over what a read heard before it: a read after it,
  with the sheet left open — the branch deleted or moved on, a pull request
  closed — stands.
- **Code nobody verified asks before every new content.** What installing
  from a branch or a pull request stands on. `installed.json` keeps a branch's or a pull request's
  ref (`branch`, `pr`) and the status `unverified`, and every button that puts a
  copy back — **Reinstall**, **Back to** — keeps the ref the copy came from, so
  that a pull request's copy is never recorded as the default branch's, and so
  **Verified**; `previous` says the repository its copy came from. A status a
  later uDeck writes is read as `modified` rather than making the file
  unreadable. For such a copy the permission decision is held to the folder's
  content (`decidedForTree` in `grants.json`, beside the version): every new
  content asks again, a plugin that asks for nothing included — *"… asks for
  nothing, but its code is unverified"* — and it waits until its folder is
  hashed. Verified plugins, folders of your own and linked folders are decided
  per version, as before — and every folder but a link is held to its content
  while `installed.json` cannot be read. Going back to 0.6 after such a copy is installed is below.
- **Following the branch or the pull request a plugin came from.** After each
  read of the catalogue uDeck asks GitHub, one request each, where the head of
  the branch or the pull request every **Unverified** plugin came from is now —
  a branch with the commit installed, so that one that did not move answers
  `304` — and, when it moved, offers it on the plugin's row: *Changed in pull
  request #3, still 1.0.1*, with **Update** and *What changed*, counted among
  the updates waiting, never installed by itself, and asked about on the card
  once it is. A head that does not continue what is installed — pushed again
  over it, or gone back — is said, *The history of pull request #3 was
  rewritten…*, from one comparison of the two commits, never with `main`. A
  deleted branch is said, and the plugin keeps running. A read nobody asked for
  asks none of it while fewer than ten of the hour's requests are left, and
  the row says since when it was not checked — as it does when the read of the
  catalogue itself was left for later or failed; **Official catalogue** says
  what a read asks of them. After a pull request merged with
  changes, the catalogue row's button says **Update**, as the plugin's own
  does; **Back to** and **Reinstall** of a pull request's copy that `main` has
  name it as the verified copy it becomes; the link sheet says that a pull
  request merged into another branch than `main` verified nothing; and **Back
  to** a commit GitHub no longer has says so.
- **A merged pull request becomes Verified.** A plugin installed from a pull
  request — or a branch — of the official repository whose folder is exactly
  what `main` now has, by its git tree, is recorded as `main`'s and marked
  **Verified**, with nothing downloaded and nothing swapped: its window, its
  cache and your permission decision stay, and the card does not ask again.
  After each read of the catalogue uDeck asks GitHub, one request each, what
  became of the pull request every such copy came from — not for one `main`
  already has — and keeps the answer in `catalogue/official/followed.json`.
  Merged into `main`, and `main` moved on before uDeck looked: the copy is
  recorded at the commit it was merged as, and the update `main` has follows as
  for any verified plugin. Merged with changes: its row says *Pull request #3 was
  merged, and the verified version differs — update*, an update waiting for a
  press, never made by itself — or, with no verified version to offer, that
  none is offered and the plugin keeps running. Merged into another branch:
  nothing there is verified, and the copy stays **Unverified**. Closed without
  being merged: its row says so, and the plugin keeps running; opened again, it
  is not said. The installer applies the same rule,
  so that a pull request's copy put back that is exactly what `main` has comes
  back **Verified**. A window of a pull request's or a branch's copy whose folder
  has gone says what **Reinstall** puts back, and Settings no longer says
  *Nothing installed yet* above a **Missing** row.
- **A click past a held panel leaves you where you clicked.** When uDeck heard
  the click before macOS said which application it had brought forward, the
  panel went away and the application that was in front before it came back
  over the window you had just clicked — on a GitHub-hosted Mac 12 clicks of
  12. uDeck now gives such a click two seconds to answer. An application it
  brings forward stays in front. A menu it opens without bringing one forward —
  the one the Dock shows for an icon — stays open, and the earlier application
  comes back once the menu has closed. A click that does neither, on the Dock's
  separator for one, brings the earlier application back after the two seconds,
  as Escape, ⌘W and the shortcut bring it back at once at a panel you were
  working in, so the next key still has somewhere to go. The panel opened again
  while a click waits, by the shortcut or the gesture, takes the keyboard as it
  always does, and gives it back to that earlier application. A Dock stack is the
  exception: the Dock draws it inside its own window, and nothing uDeck reads
  without a permission has been found to tell it from a click on nothing, so the earlier application comes back after the two seconds with the stack
  open, and that usually closes it.
- **About says how to open a downloaded copy on macOS 15 and later.** It said
  right-click → Open, which macOS 15 no longer lets past Gatekeeper for an app
  that is not notarised; the way through there is System Settings → Privacy &
  Security → Open Anyway, after the first refusal. The README's new
  Installing section says the same.
- **A template to start a plugin repository from, and the official one's check
  as it runs now.** docs/plugin-repository.md points to
  [`udeck-plugins-template`](https://github.com/iillyyaa1997/udeck-plugins-template),
  with the check for GitHub Actions and GitLab CI (writing-a-plugin.md links
  it), and says what its CI does
  with a lock file a pull request changes and with a mirror; how the official
  repository's `validate` runs `udeck-plugin check-repo` beside the Python
  check since udeck-plugins#2; and, in the CI example, which commit is the
  base: the first parent of GitHub's merge of the pull request, and the target
  branch's tip on GitLab.
- **Fixed:** `udeck-plugin` and uDeck made their temporary folders — the
  folder `udeck-plugin run` hands a plugin, the index `check` reads a commit's
  attributes through, the file `pin` downloads to — in the account's folder
  under `/var/folders`, whatever `TMPDIR` said, and uDeck handed a plugin no
  `TMPDIR` when it had none. They use `TMPDIR` when it names a folder, and the
  system's temporary folder otherwise, which a plugin is now always handed.
  The lock file's reader in the specification, and its CI example, make their
  file from a template in `TMPDIR`, which puts it there whichever `mktemp`
  runs them. And `examples/hello-card` and `examples/broken-card` print their
  card with `printf` or `echo`, `Scripts/make-app.sh` prints its ad-hoc warning
  with `printf`, and `Scripts/make-cli.sh` asks what it asks of bash itself: a Mac's `/bin/sh` and `/bin/bash` are bash 3.2, which writes
  every here-document and here-string to a file in `/var/tmp`, whatever
  `TMPDIR` says — hello-card did so once a poll.
- **The lab.** `plugins.screens-in-russian` reads the screens of stage 3 a
  person meets along the way with uDeck in Russian — the link sheet, the
  warnings of the switch between copies, the **Не проверен** row and card,
  history rewritten, not checked since, closed, merged with changes and with
  nothing offered, *Обновился сам* — each sentence held to Russian.swift by the
  lab's tests, and a screenshot of each kept; the rest of stage 3's sentences,
  a deleted branch and the link sheet's other answers among them, are not read
  in Russian yet. What only throwaway probes had held is three checks:
  `panel.the-key-after-a-click-on-the-dock`, and the panel opened again while
  that click waits, then Escape, by the shortcut
  (`panel.the-hotkey-while-a-click-waits`) and by the gesture
  (`panel.the-gesture-while-a-click-waits`), the gesture's way in run for the
  first time — green in a Tart guest and on a runner. And
  `smoke.real-pull-request` — run only when it is named, with `--pull-request
  <link>`, and only on a GitHub runner — installs a plugin from a real pull
  request of the official repository with a build that reads github.com itself,
  waits for somebody to close it unmerged, and reads its row saying so.
- **Going back to 0.6.1 after installing from a link.** 0.6 does not know the
  status `unverified` that a plugin installed from a pull request or a branch
  is recorded with, and reads the whole of `~/.udeck/installed.json` as broken.
  Its plugins keep running — a plugin is a folder, and 0.6 reads folders — but
  Settings → Plugins shows every one of them as a folder of your own, and a
  press that would install, update or remove one says *~/.udeck/installed.json
  cannot be read, so uDeck installs, updates and removes nothing until it can*.
  0.6 writes nothing into the file meanwhile, so 0.7 reads it again as it was.
  And 0.6 holds a permission decision to a plugin's version alone: a copy from
  a link that asks for nothing runs without asking, and one decided for its
  version runs whatever its code has become since. Before going back, press
  **Remove** on every plugin you have installed from a link, whether it is
  marked **Unverified** now or was put back to a verified copy since, and
  install the verified one again from the catalogue if you want it.
  **Switch to verified** alone is not enough: the copy it replaces stays in
  `installed.json` as `previous`, and 0.6's **Back to** puts that code back
  recorded as the default branch's, **Verified**. Already back, install 0.7
  again and do it there — or, with uDeck not running, delete from
  `installed.json` every plugin whose own `ref` or whose `previous`'s `ref` is
  of any kind but `default`, or whose `verification` says `"status":
  "unverified"`, and its folder in `~/.udeck/plugins`. A copy from a link whose
  folder has changed since is recorded `"modified"` — and stays so if the
  folder then goes — which 0.6 reads, and 0.6's **Reinstall** on it puts that code back recorded as the default
  branch's, **Verified**, too.

## [0.6.1] — 2026-10-08

What 0.6.0 holds, published. 0.6.0 was tagged, and its release stopped before
it published anything: ghcr.io answered the image's index with 500 Internal
Server Error, twice, because the index was annotated with the image's whole
licence expression — a probe package showed it takes each part of it, a flat
list of twelve licences, and the whole expression as the image's label.

- **The image's licences are its label, not an annotation of its index.** The
  expression is the same, every licence of the command and of the image's
  Alpine packages, and the index carries no annotation of them.
- **The sources of the image read aports from its GitHub mirror**, which a
  GitHub runner can reach (gitlab.alpinelinux.org answers one with 418); every
  object git takes is held to its id. And make-cli reads what it looks for
  whole: under pipefail a `grep -q` that has its answer early could fail a
  release by SIGPIPE, or let `readelf | grep -q INTERP` pass unread.

## [0.6.0] — 2026-10-08 — tagged, not published

Everything below first reaches anybody in 0.6.1.

Plugins come from somewhere now. uDeck lists the official repository's plugins
in Settings and installs, updates, takes back to an earlier version and removes
them — every file checked against the hash the repository lists, the folder
swapped into place in one step, and nothing a person put into a plugin's folder
thrown away without saying so first. Somebody writing a plugin gets
`udeck-plugin`, which checks a plugin with the code uDeck itself runs, inside
uDeck.app, and links a working copy in to run from where it is. And a release
carries more than the app for the first time: the command as archives for
macOS and Linux and as a container image, which a plugin repository's CI pins,
by its digest, in a lock file — with the source of the image's GPL and LGPL
packages beside it.

- **`udeck-plugin pin` and the lock file.** A plugin repository names the one
  release of `udeck-plugin` its CI runs in `.github/udeck-plugin.lock`, on
  GitHub and on GitLab alike: the version, the sha256 of the three archives
  and the image's digest, five `key=value` lines and nothing else, read from
  the base of each change so that a pull request cannot choose the check that
  judges it. `udeck-plugin pin` writes it from a release's `SHA256SUMS` and
  `udeck-plugin-image.txt` — the latest, or `--version X.Y.Z` — once the two
  agree, and `pin --check` exits 1 when the file is not what its release has.
  Releases are GitHub's unless `UDECK_PLUGIN_DOWNLOAD_BASE` names another
  place laid out the same way (`https://` or `file://`, never plain `http://`);
  they are read with the system's curl, which takes its proxy from
  `HTTPS_PROXY` and `NO_PROXY`. A login in that address
  (`https://user:token@…`, as a private GitLab's generic packages ask) is said
  as `***` wherever `pin` says the address, and reaches curl on its standard
  input, never among its arguments, which any process on the machine can
  read. Pinned from anywhere but GitHub, `pin` says that the lock file holds
  what that place serves — two files a mirror serves can agree with each other
  and with nothing GitHub published — and that `pin --check` against GitHub's
  release is what tells. A release from before the command was published —
  0.5.0 and earlier — is said to be one. The specification gives the shell
  reading a CI runs, with `sed` and never `source`, on the lock file of the
  change's base, read out of git rather than from the pull request's checkout;
  a test holds it to the command's own on a corpus of good and bad files, in a
  UTF-8 locale too and with bytes outside ASCII, and the image runs it with its
  own BusyBox on every push. The image now holds curl too, for `pin`.

- **`udeck-plugin` without uDeck.** Every release carries the command for
  whoever has no uDeck to take it from: `udeck-plugin-X.Y.Z-macos-universal.tar.gz`
  (arm64 and x86_64 in one binary, signed as the copy inside uDeck.app),
  `-linux-x86_64` and `-linux-aarch64` (static musl, stripped — nothing else
  to install), `SHA256SUMS` over them, and the container image
  `ghcr.io/iillyyaa1997/udeck-plugin` for linux/amd64 and linux/arm64 — Alpine
  with git, for a plugin repository's CI on GitHub Actions or GitLab CI —
  whose digest is in the release's notes and in `udeck-plugin-image.txt`. The
  command says the release's version, and a release whose command says another
  is not made. Everything goes out in the one `gh release create` that
  publishes the app, since a published release takes no asset afterwards; the
  image is pushed just before it: built once, pulled by its digest from a
  registry of the job's own and run on both platforms — its examples checked
  and a repository made inside it — and only then copied by that digest to
  ghcr.io. CI goes the same way on every push, to the image file, `SHA256SUMS`
  and the release's notes, and publishes nothing — a change to the release is
  proved before a tag needs it. `Scripts/make-cli.sh` makes all of it, for
  both. Each archive carries `THIRD_PARTY_NOTICES`, the licences of what else
  the command is made of (Swift's runtime and Foundation — swift-foundation's
  uuid.c, under a licence of its own, among it — swift-crypto and its
  BoringSSL, LLVM's libc++, musl, fts, mimalloc), and holds nothing of the Mac
  it was made on — no extended attribute, no AppleDouble `._` file; the image
  lists every Alpine package in it with its licence and where its source is,
  and its licenses label names them all.

- **The source of the image's GPL and LGPL packages goes out with it.** Git,
  BusyBox and the other Alpine packages in the image under the GPL or the LGPL
  (on 2026-10-07's index also apk-tools, musl's utilities, scanelf, libidn2,
  libunistring, zstd's library and Alpine's base layout) have their source in
  the same release: `udeck-plugin-image-sources-X.Y.Z.tar`, one asset and one
  line of `SHA256SUMS` — each package's folder of Alpine's aports at the
  commit it was built from, read by git, and the upstream archives its
  APKBUILD names, from Alpine's distfiles, each held to the sha512 the
  APKBUILD gives, with a README and a `SHA512SUMS` of everything in it. It is
  gathered from the package list of the very image that ran, before that
  image is published, and the image's `ALPINE-PACKAGES` and
  `THIRD_PARTY_NOTICES` name it. CI gathers it on every push, as a release
  does, and `udeck-plugin pin` knows it as one of a release's files.

- **`check-repo --strict` fails where rule 18 could not be checked.** A clone
  too shallow to compare a changed plugin's version — the one commit
  `actions/checkout` fetches by default, or a `--base` a shallow clone does not
  hold — got a warning and passed, or exited 2. With `--strict`, and so
  `--official`, it is an error now, exit status 1, that says how to fetch the
  history: `fetch-depth: 0` on GitHub, `GIT_DEPTH: 0` on GitLab — and with
  `--official`, for a base the clone lacks, rule 17's sign-offs too. A first
  commit, which has nothing before it, still passes, and without `--strict`
  nothing changes.

- **Every button that takes a link away says so first.** **Update**, **Switch
  to**, **Reinstall**, **Back to** and **Install this version** over a plugin
  whose place holds a link — one put there while the warning about the copy was
  up included — say first that only the link goes and the folder it leads to
  stays, as **Replace…** says it; they used to take the link away without a
  word. And they are held to the copy that comes, not only its version: a
  repository that published another tree under the version the warning named
  gets the warning again rather than an install of what nobody was shown.

- **Install command takes away only its own link.** Putting the link in place
  over another uDeck's, it puts back anything of somebody else's that appeared
  meanwhile — and now also reads what that putting back took out of the place:
  something written there in between stays, beside it, and Settings says
  where, instead of being deleted unread. Where the command cannot be linked —
  a uDeck run from its download or its disk image, or a development build —
  the button is not offered at all, rather than shown greyed out under the
  line that says why.

- **Link a folder… names both folders the same way.** Over a link, its warning
  wrote the folder chosen as `~/…` and the folder the link leads to as
  `/Users/…`; both are written from the home folder now, and so is a plugin's
  folder under **More**, which was written whole.

- **A plugin that will not load says in Russian that its details are English.**
  Why a manifest or a folder is refused is said in the plugin check's own words
  — those `udeck-plugin check` prints and a plugin's row in Settings shows —
  which are English; in Russian the sentence now says so, *плагин не
  загружается (подробности по-английски, словами проверки плагина): …*, rather
  than trailing off into English unexplained.

- **Settings → Plugins for somebody writing a plugin.** A linked plugin's row
  is marked **Linked** and says where its link leads (or that uDeck does not
  follow it), and **Remove** on it says first that only the link goes — the
  folder it leads to stays exactly as it is — as **Replace…** on a catalogue
  row over it does. **Link a folder…** links a working copy chosen in the
  system's folder panel: an id nothing has at once, and over a plugin uDeck
  installed, a folder of your own or another link only after it has said what
  becomes of what is there — deleted when it is exactly what uDeck installed,
  to the Trash when it holds anything of yours, a link pointed elsewhere — and
  a folder that is no plugin's is refused in so many words. **Keep a run log
  for linked folders** is a switch now, with **Show the logs** once there is
  one. Under **More**, every plugin says its last run whatever it came to —
  when, why, how long, a card or a failure — and the end of its standard
  error, its last eight lines and at most 800 characters of them, with how
  many bytes came before the 64 KiB uDeck keeps. Every text is in English and
  in Russian — why a run failed too, on the card and in Settings, with its
  seconds written the language's way.

- **A warning's button does what the warning said, or says what is there
  now.** **Remove**, **Replace…**, **Update**, **Switch to**, **Reinstall**,
  **Back to**, **Install this version** and **Link a folder…** carry what
  their warning showed — the id, what is at its place, whether it goes to the
  Trash, the version that comes — and, pressed after any of it changed, do
  nothing and warn of what is there now. **Link a folder…** shown over one
  plugin, its manifest's id changed to another before **Link** was pressed,
  used to put the link in the other's place and send its copy to the Trash
  without a word. **Install** on a row that said nothing was there warns first
  of a folder put there since. **Allow** grants nothing the consent card or
  Settings did not list: a manifest that asks for one command more while the
  question is up is asked about again.

- **No density button on the panel.** Density is set in Settings → Look, as it
  always could be.

- **A failed run is said on a card that is still fresh.** A run that fails —
  or prints its card and runs past its `timeout` — while the card before it is
  within its `ttl` puts an amber dot by the card's name and a line under its
  values: *Last run failed at 21:04: the producer exited with status 3*,
  *showing values from 21:03*. It goes with the next run that prints a card;
  a card past its `ttl` says it as before, and the whole standard error is in
  Settings. A card used to look healthy until it went stale.

- **Where to look for commands, in Settings.** The folders a bare command in
  a manifest — `"run": ["python3", …]` — is looked up in are a list under
  Settings → Plugins: **＋ Add a folder…** (first in the list), **−**, **↑**,
  **↓** and **Restore the defaults**, written to `settings.json` at once and
  read by the next run, with no restart. The last folder looked in cannot be
  removed. Only folders written from `/` are looked in, by uDeck and by
  `udeck-plugin run`, and handed to a producer in `PATH`: `bin` or `~/bin`
  written by hand would be read from two different folders by uDeck and by
  the producer's shell, and nothing expands `~` there; the list says so of
  such a folder, and of one that is not there now. A list with no folder
  written from `/` is the default, as an empty one was.

- **`udeck-plugin` inside uDeck.app, and Install command.**
  `Scripts/make-app.sh` builds the command from the same checkout and puts it
  in the bundle at `Contents/Helpers/udeck-plugin`, signed before the bundle
  that seals it, and verifies the whole bundle deep and strict. Settings →
  Plugins → **Install command** links `~/.local/bin/udeck-plugin` to it — the
  account's own folder, no administrator password — so the command is
  whichever uDeck is installed and updates with it; it says whether the
  shell's `PATH` has `~/.local/bin` (asked of the shell itself) and, when it
  does not, the line to add and where, without touching the shell's files. A
  link to another copy of uDeck's command is pointed at this one; anything
  else at that place is said and never replaced — also when it appears
  between uDeck looking and the link going in, which is one step that fails
  rather than replace it — and a uDeck opened where it was downloaded, or on
  its disk image, makes no link to a copy that will go: move it to
  Applications first. **Remove command** takes the link alone.

- **Paths read by their bytes, everywhere a command is resolved.** Whether a
  manifest's `run[0]` is a path from `/`, a path in the plugin's folder or a
  bare name, and whether a path stays inside the folder, were answered by
  Swift's `Character` — a `/` with a combining mark after it is one, which is
  not `/` — and so was what Linux calls a hidden name in the plugins folder,
  whether `udeck-plugin` reads an argument as absolute, and the folder name
  `check` prints. They are read by bytes now, as the system reads them.

- **Quieter in the background.** Hiding the panel while plugins keep running
  no longer starts every plugin's interval over; a hashing of the installed
  plugins made pointless by a later read of the plugins folder stops at its
  next folder instead of running to the end; and when the folders linked
  plugins lead to cannot be watched, uDeck says so in its log and asks again
  on the next read, where it used to take them for watched.

- **uDeck lists a plugin whose folder is a link: a linked folder.** A link in
  the plugins folder, `<id>` → a folder outside uDeck's own, is a plugin named
  after the link, read where it leads by the same rules as any folder, and
  watched there: an edit in the author's working copy reaches the card as an
  edit in `~/.udeck/plugins` always did, and a link pointed elsewhere or taken
  away is noticed too. A change there starts again only the plugin it changed —
  every other plugin's next run stays when it was due, where every read of the
  plugins folder used to start every plugin's interval over — and hashes no
  installed plugin. A link that leads nowhere, to a file, to another link (a
  `/` or `/.` at the end of it included), round in a circle, into `~/.udeck` or
  around it is listed with the reason and not run. Removing a linked plugin, or installing over it from a
  catalogue, takes the link and nothing else — the folder it leads to is never
  deleted, sent to the Trash or written into, `.env`, `installed.json` and
  `cache/` look-alikes in it included — and a linked folder is never in
  `installed.json`. uDeck can put a link in an installed plugin's place itself
  (**Link a folder…** in Settings, above): the plugin
  quieted, the link swapped in the way **Replace…** swaps a
  download, the copy it replaces deleted or sent to the Trash by the usual
  rule — judged once the plugin is quiet, so a file saved into it meanwhile
  sends it to the Trash — its record forgotten, its windows and decisions
  kept, and a crash halfway finished or undone at the next launch.
  `udeck-plugin link` stops saying uDeck skips a link, refuses a folder inside
  uDeck's own or one that holds it, and — like uDeck — finds the home folder in
  the account database rather than `HOME`, and reads `UDECK_HOME=~name/…` as
  Foundation does: `CFFIXED_USER_HOME` when that is set, the account `name`'s
  otherwise.

- **Standard error no longer counts toward the 1 MiB limit, and its end is
  kept.** The limit that stops a run is standard output's alone; a producer
  explaining itself at length is never stopped for it. uDeck keeps the last
  64 KiB of every run's standard error — the end, where an error is, cut on a
  whole character — with the plugin's last run, a card's as much as a
  failure's (it used to drop a good run's). Settings shows the last run's last
  lines, a good one's too, where it showed a failed run's first eight.
  `udeck-plugin run` keeps the same tail and says how much came before it.

- **A linked folder's run log.** With **Keep a run log for linked folders**
  on in Settings → Plugins (`"linkedFolderRunLog": true` in `settings.json`),
  every run of a linked folder is
  an entry in `<uDeck's folder>/logs/<id>.log` — when, why, how long, how it
  ended, what it came to, and its standard error's tail — written off the main
  thread, never inside the folder the link leads to, turned over at 1 MiB with
  one older file kept, and taken away by **Remove**. One that cannot be written
  says why in the system's words.

- **`UDECK_REFRESH_REASON=launch`, as the contract promised.** The first run
  of a plugin after uDeck starts — whatever asked for it — is `launch`, and so
  is every run after it until one prints a card: a plugin added while uDeck
  runs gets it on its first run, and a first run that fails, or times out
  before printing a card, does not use it up.
  Until now only `interval` and `manual` were ever sent.

- **The catalogue is read away from the main thread.** Every manifest in it —
  a file of somebody else's, read, hashed again and parsed strictly — used to
  be read on the main actor at launch and after each refresh, as was the
  manifest an install is checked by; now they are read on the cooperative pool,
  and a debug build stops a reader that slips back. So are the installed
  plugins hashed when the plugins folder is read, and at launch no record's
  verification is written before the catalogue is read: `checkedAgainst` no
  longer goes back to the install's own commit at every start.

- **The search path is said where it is.** The contract promised it was
  "changeable in settings"; it is `pluginExecutableSearchPath` in
  `settings.json`, which **Where to look for commands** in Settings sets
  (above), and says so.
  `udeck-plugin run --home <uDeck folder>` now looks a bare command up on that
  search path and hands it to the producer as `PATH`, as uDeck does.

- **A plugin's name and description are one line each — rule 20.** In
  `manifest.json` and in every translation, `name` and `description` hold no
  control character (C0, DEL, C1, the tab and every line break among them) and
  neither U+2028 nor U+2029: they are what a catalogue row, the plugin list and
  the consent sheet show on one line, and an escape sequence in them acts on
  the terminal that prints them. The contract says so (docs/plugin-api.md,
  "One line"), `check --strict` and `--official` call it an error naming the
  character, and `new` refuses such a `--name` or `--description` by the same
  test. uDeck itself loads such a manifest as it always has — the `api: 1`
  promise holds it to that.

- **`udeck-plugin new`, `run` and `link`: the commands an author works with.**
  `new <id>` makes a plugin that already works and passes `check --strict`:
  inside a plugin repository (`udeck-plugins.json` in the folder or above it)
  as `plugins/<id>/`, anywhere else as `./<id>/`, never in `~/.udeck` — a
  manifest, a Russian translation, a README with what a reviewer reads, an
  executable POSIX `sh` producer that builds its JSON safely, and, where the
  repository's own LICENSE is the Apache License 2.0, a LICENSE of the
  plugin's own, `Copyright <year> <author>` above that text. The author is
  `--author` or git's `user.name`; the author, `--name` and `--description`
  are one line each, with no control character, and the producer holds none of
  them. `run <folder>` (a Mac's command) runs the producer once with uDeck's
  own code — in its folder, with the environment uDeck builds, under its
  `timeout`, in a process group of its own, with the 1 MiB limit, a uDeck
  folder of its own unless `--home` names one — and says how it ended, how
  long it took, its standard error (the end uDeck keeps of it, and how much
  came before), the card as uDeck reads
  it or the failure uDeck would show, and what uDeck would have let pass
  without a word: a field it ignores (`stat`, `tll`), a row type it does not
  draw, what it cuts at a limit, a card printed before a run past its
  deadline, a file written into the plugin's own folder, output dropped at the
  limit — and, once a release adds to what a card can hold, a part of the card
  newer than `minUDeck`, which nothing in a card is yet. Its exit status is 0
  for a card, 1 for a failure — a card printed before a run past its timeout
  is one, as uDeck counts it — and 2 when uDeck would not run the plugin.
  `link <folder>` puts a link, `<uDeck's folder>/plugins/<id>` → the folder —
  `UDECK_HOME` or `~/.udeck`, as uDeck finds it, unless `--home` names another
  — for an id nothing else has taken, and never touches `installed.json`; over
  a plugin uDeck installed it names **Link a folder…** in Settings, which says
  first what happens to the installed copy.
  `run` hands the producer the account's home folder as `HOME`, as uDeck does,
  not the shell's.
  Running a producer moved into the plugin format's package for it — the
  process group, the deadline, the output limit, the environment, and what a
  run comes to — on the standard library, FoundationEssentials and Darwin, and
  uDeck runs every plugin with it, as before: its tests of running plugins are
  unchanged and pass. `Scripts/new-plugin.sh` is gone, and the guides start
  from `udeck-plugin` instead; the contract no longer offers `UDECK_HOME` as
  the way to keep a plugin under version control, and says exactly which
  variables a card's action gets. CI holds the examples to `udeck-plugin check
  --strict`, with no warning, instead of a shape check of its own, and fails
  when the tests leave a `udeck-tests-*` folder behind.

- **The plugin format is a package of its own, and `udeck-plugin` checks
  plugins with it, on a Mac and on Linux.** Stage 2 of
  [docs/plugin-repository.md](docs/plugin-repository.md) begins. Manifests,
  discovery, cards, capabilities, versions, the passport, the listing and
  git's hashes moved from UDeckCore into `Packages/UDeckPluginFormat`, which
  builds with FoundationEssentials and swift-crypto alone; uDeck links it by
  path, so one commit is one version of both. CI builds and tests it on Linux
  as well, x86_64 and aarch64, and links `udeck-plugin` into a static musl
  binary that needs nothing installed.

  `udeck-plugin check <folder>…` and `udeck-plugin check-repo` are every rule
  of the official repository's Python check, in Swift, in three layers: with
  no flag, what uDeck refuses to install, decided by the code uDeck itself
  runs; `--strict`, everything a repository's CI should hold a plugin to; and
  `--official`, the official repository's own rules 14–17, sign-offs only
  there. A repository is read through git at one commit, never through its
  working tree; one folder is read as committed in a working copy, from disk
  elsewhere, and through a link to it. Exit status 0, 1 or 2, as the Python
  check had. The two places the Python check was wrong are right: a `run[0]`
  that climbs out of the folder and back is rule 5, and a `restart` uDeck
  cannot decode is rule 3 — and `restart`, which the contract does not
  describe, is rule 12 under `--strict`, as it was. Held to a frozen corpus of
  what the Python check said about 273 repositories: all 273 agree, three of
  them as their divergence says. A repository is checked in time proportional
  to its plugin folders.

  Two rules are new. **Rule 18**: whenever anything in a plugin's folder
  changed, its `version` went up — against `--base`, the target branch's tip,
  for a pull request, and against the commit before for a push; a clone
  without that history, or without the blobs to compare (`filter: blob:none`),
  gets a warning or an error that says to fetch it, never a silent pass, and a
  clone without any other file the check must read is exit status 2.
  **Rule 19**: `minUDeck` is not below the release that has everything the
  plugin uses, worked out from a registry that dates every part of the
  contract — a test fails on one that is not dated — and one that does
  nothing is a warning.

  Git is told nothing by anybody's configuration, and nothing a repository's
  own configuration names can make it run a program: no clean filter (no
  `git status`), no file-system monitor or hooks, no transport and no fetch of
  a missing object, no `ssh` command; `safe.directory` is opened for the
  repository being checked only, at the path git itself answers for it. Git's
  answers go through files that have no names, so a run that is stopped
  leaves nothing behind but the one folder a strict check makes, in a folder
  of the check's own (`udeck-plugin-<uid>` in the temporary folder), which a
  run an hour later takes away. The passport is read by a JSON reader of the
  format's own, which takes `format` from the number as written — so
  `1.00000000000000000000001` is no format 1 — in time proportional to the
  text; and it has a limit, 64 KiB, past which uDeck refuses it unread, since
  its catalogue is read on the main thread. The words of every finding name
  fields and kinds of JSON values, never a Swift type — and where no field is
  to blame, the manifest, the translation or a producer's output, which uDeck
  says the same way.

- **uDeck installs plugins from the official repository, and says what it
  connects to.** Stage 1 of [docs/plugin-repository.md](docs/plugin-repository.md):
  Settings → Plugins lists the plugins of `github.com/iillyyaa1997/udeck-plugins`,
  read anonymously from `api.github.com` and `raw.githubusercontent.com`, and
  installs one by its files at the commit it showed — each checked against its
  hash, the folder against its tree, swapped into place in one step, recorded in
  `installed.json`. Updates are shown and applied on request, earlier versions
  come from the repository's history, and removal takes the plugin's grants,
  settings, cache and windows with it. The catalogue is read at launch, then once
  a day, and **Official catalogue** turns it off; uDeck's own update checks are
  on by default as well. README and SECURITY.md no longer say that uDeck makes no
  connection unless asked: they say what it asks, where, how often and how to
  turn each off, and — plainly — that plugins have no sandbox, that a permission
  is a declaration and not a wall, and that uDeck hands plugins no secrets. The
  plugin contract gains `minUDeck`, the `MAJOR.MINOR.PATCH` grammar for
  `version`, and the rule that a plugin writes only into `UDECK_CACHE_DIR`.

  What a first review of it found, and what changed:
  - a file whose name starts with `.` — a `.env`, a working copy's `.git` — put
    into an installed plugin's folder was deleted with the old copy on Update,
    **Back to** or **Remove**, because the folder's hash skips such names and the
    copy looked untouched. A copy holding anything the hash does not see now goes
    to the Trash; only the Finder's `.DS_Store` does not count;
  - **Update** and **Switch to** on the catalogue's row replaced a copy changed on
    disk without the warning the installed plugin's row gives; both rows now say
    *"Your changes to uptime will be moved to the Trash…"* first — and so do
    **Back to**, **Install this version** under **Earlier versions…** and
    **Reinstall**, on the row and on a window whose plugin will not run. The
    warning is shown whenever something of the operator's is about to go to the
    Trash, by the one rule the installer decides the Trash by (`OperatorsWork`):
    a copy changed on disk, a folder of their own, or one holding what the hash
    does not see. A `.env` beside a plugin leaves it **Verified** and used to go
    to the Trash without a word;
  - **Reinstall** asked GitHub with **Official catalogue** off. It is not offered
    then, on the plugin's row or on a window whose plugin is missing, and uDeck
    refuses every install, update and reinstall while the switch is off;
  - a card's action could start while its plugin was being swapped or removed.
    Actions are refused while a plugin is quiet, and one already running is
    waited for as long as a poll in flight is — the plugin's `timeout` and a
    second and a half. An action has no timeout of its own, so one still
    running then is ended: it runs in a process group of its own, which gets
    `SIGTERM`, a second, and `SIGKILL`, and only when nothing of it is left is
    the folder swapped or removed. If something will not end, the operation
    stops with *"Something uptime started would not end, so its folder was left
    as it was"*, and the folder is untouched;
  - on a volume that ignores case, a folder spelt `Uptime` was offered **Install**
    rather than **Replace…**, and the swap took it anyway. Whether `plugins/<id>`
    is taken is now asked of the disk, as the swap finds it. And the swap kept
    the name `Uptime`, which discovery refuses for a plugin whose id is
    `uptime`: **Replace…** put in place a plugin that did not run, and
    **Reinstall** did it again. A folder spelt otherwise is now renamed to the
    id before the swap;
  - on a volume that cannot swap folders in one step, a failed move and a failed
    move back threw the staging folder away with the old copy in it. The old copy
    now stays there, beside its journal, and the next launch puts it back — and
    if that launch cannot either, it deleted it on the line after trying. Now
    staging and its journal stay until a launch can; if something else has taken
    `plugins/<id>` meanwhile, the old copy goes to the Trash. A copy a crash left
    in staging is deleted only when it is provably uDeck's own — it hashes to a
    tree uDeck put there and holds nothing the hash does not see — and goes to the
    Trash otherwise. It used to be deleted whenever it hashed to the download: an
    old copy of the same version with a `.env` beside it hashes the same, and a
    removal whose folder had been put back lost the copy it had moved, `.env`
    and all;
  - docs/plugin-api.md said uDeck *"hands over secrets, or does not"*; it hands
    over none, as SECURITY.md says, and now so does the contract. The consent
    sheet said a plugin would *"receive the secret "X" from uDeck"*; it now says
    the plugin asks for the secret and that uDeck does not hand out secrets yet,
    in English and Russian;
  - **Reinstall** on the catalogue's row of a plugin whose folder was missing
    did not ask the Trash rule when pressed, as every other button that replaces
    a folder does; a folder put there since the row was drawn is now replaced
    only after the warning.
  - the settings window's sections could not be chosen at all: the badge that
    counts waiting updates was put on each sidebar row after its `tag`, so the
    List found no tag and selected nothing. Measured in the lab on 2026-09-28,
    four clicks on four sections left the General pane up
    (`.build/e2e/kept/20260928-210038Z`), and every `updates` check that opens
    About could not check (`20260928-205437Z`); with the tag after the badge, a
    click on About shows About (`20260928-210526Z`).

  The lab's `updates.it-does-not-look-by-itself` is now
  `updates.it-looks-by-itself`: uDeck as it ships, with nothing pressed and no
  window opened, has to ask the lab's feed within 20 s. And
  `updates.switched-on-it-looks-by-itself` starts from a machine whose operator
  switched automatic checks off — the one preference the lab writes — and fails
  if uDeck asks before the switch is turned back on. Measured on 2026-09-28: the
  four `updates` checks green at `--jobs 2` (`.build/e2e/20260928-211113Z`), and
  `it-looks-by-itself` red against a plist with automatic checks off
  (`20260928-212410Z`).

  The lab gains the thirteen `plugins` checks of the document, against a fake
  GitHub served inside the guest (`e2e/guest/fake-github.py`) from fixture
  commits (`e2e/fixtures/plugin-repository/`) that it hashes into real git ids
  itself — held against `git` by the lab's own tests, and against uDeck's Swift
  by every install. Every lab build now reads its catalogue from that fake and
  never from github.com (`--test-plugins`), and the build step refuses one that
  would. Each check was measured red against a mutant of its own on 2026-09-29.
  What the checks found on the way:
  - **Earlier versions…** could not be driven by identifier: the identifier on
    the history's box replaced every line's own, so each version and its
    **Install this version** answered to `plugin.<id>.history`. The box is now a
    container of its own.
  - the card's **Allow and run** and **Decline** carry identifiers
    (`consent.<id>.allow`, `consent.<id>.decline`), so the lab allows a plugin
    where the operator does.

  A second review of the checks: `plugins.remove-leaves-nothing` reads the
  setting value in `plugin-settings.json` before **Remove**, so its going means
  something, and keeps the file with the evidence; `plugins.limit-is-explained`
  used to listen for ten seconds after the second **Check now** — the fake's
  limit is now two and a half minutes, the check listens until the reset, and
  after it **Check now** has to reach the API again; `plugins.earlier-version`
  puts a `.env` into the folder first, and **Install this version** has to warn
  before it goes to the Trash.

- **A click past the panel closes it however late the news of it comes.** The
  workspace saying another application came forward is often the first news of
  a click past the panel, and uDeck read it as that click only within 0.15 s of
  the button going down. In a whole lab run at `--jobs 2` it came 232 ms after
  the button, and the operator putting the panel away was read as something
  interrupting him — the next reveal brought back work he had finished with.
  There is no time in the rule now. The news is that click when the pointer is
  past the panel, the last click came after the panel showed, and uDeck has not
  heard that click itself yet. That last condition is what keeps ⌘-Tab an
  interruption after a click inside the panel held it open: that click came
  after the panel showed as well, but it is uDeck's own, and a click uDeck has
  heard has been answered already. uDeck hears its own clicks by three roads:
  its local monitor for clicks on its windows, its global monitor for everybody
  else's — the messenger that arrives late, and the one that forgives a click in
  the margin round the panel — and its own menus. Every activation is logged
  with all four readings, the switch as much as the dismissal, and with how late
  uDeck was handed the last click it heard. Measured in the guest on 2026-09-27:
  twelve clicks past a held panel, the news 5 to 148 ms after the button, all
  twelve read as closed; three switches with no click after a click inside and
  three after a click in the margin, all six read as switches, uDeck having
  been handed that click 7 to 16 ms after the system dated it.
  `panel.a-switch-with-no-click` goes red, 2 times of 2, on a uDeck that takes
  any click since the panel showed for a click past it, and on one whose own
  click monitor notes nothing.

  **A choice in one of uDeck's own menus is a click it heard.** A menu — the
  context menu of a card or a tab, a picker in the settings window — tracks the
  pointer in a loop of its own, so the click that chooses in it reaches neither
  monitor while the system counts it like any other. Measured before the fix: a
  held panel, "Rename" chosen in its tab's menu, the pointer taken past the panel
  and another application brought forward with no click — read as a click past
  the panel and the work thrown away, 3 times of 3. uDeck now counts the click a
  menu lets go on as heard, dated by that click, which is AppKit's current event
  when the menu lets go: the choosing click, carrying the timestamp the system
  gave its last click, in all four choices logged. A menu dismissed by a click
  past it lets go on something that is not a click, and that click still closes
  the panel as dismissed, 2 times of 2 before the fix and 2 of 2 after. The
  status-bar menu is not the same case: with the panel held, a click on uDeck's
  item in the menu bar is a click past the panel by both roads, and puts the
  panel away before the menu opens, 2 times of 2. New lab check:
  `panel.a-switch-after-a-choice-in-a-menu`, red 2 times of 2 on a build that
  does not hear its menus (the lab can right-click now). Whether a picker in the
  settings window lets go the same way is not measured.

  **A click is heard when its button went down, not when uDeck got round to it.**
  The local monitor was handed its click 0.5 to 117 ms after the button, and the
  global one 11 to 321 ms after, in 21 clicks logged at `--jobs 2`.
  Dated by the handing-over, a click on the panel whose monitor ran late counted
  as heard every click made before the monitor ran — a click past the panel
  among them — and its news read as a switch, under the very load the window
  was given up for. Clicks are now dated by the event's own timestamp, which is
  the uptime clock the system dates its last click by: the system's date
  brackets the event's, 15 clicks of 15, and in the 8 switches that followed a
  click uDeck had heard the system's age of it came out 1.3 to 24.8 µs older than
  uDeck's, which is what keeps a tie "heard". The global monitor also decides
  whether its click was past the panel from where the click was, not from where
  the pointer is by the time it runs; the notification cannot, and that is
  written down in docs/open-questions.md.

  **The margin now has a check of its own.** Nothing in the repository held the
  global monitor counting the click it forgives in the margin as heard: the
  controller has no Swift tests, and no lab check clicked in the margin — while
  a build without that line had taken a margin click for a click past the panel
  2 times of 2 in a probe. New lab check:
  `panel.a-switch-after-a-click-in-the-margin`, red 2 times of 2 without that
  line. And a Swift test for the plainest case: a panel nobody has clicked
  into, clicked past, is closed.

- **An arrival at the edge that a timer saw first is still an arrival.** uDeck
  asks where the pointer is on two timers, and the answer can run ahead of the
  movement it has been handed: the window server has moved the pointer and the
  report that moved it is still on its way. A timer that asked in that gap found
  the pointer on the edge, and the report that took it there was counted as a
  push made while pinned. Measured in the lab: the pointer carried into the strip
  five rows short of the edge, left there about as long as the dwell's own timer
  takes to come round, and then one report onto the edge — 20 of 120 opened by
  the push, and every one of the 20 had a timer asking 0.16 to 1.05 ms after the
  arriving report's timestamp, which none of the 100 dwells had. Only a sample
  that moved says where the pointer was before the next report now; 40 of 40
  opened by the dwell afterwards.

- **A throw that stops at the edge is not taken for a push.** Now and then macOS
  hands one movement report to uDeck twice — through its global monitor and
  through its local one — with the movement halved between the two copies, one
  timestamp on both, and both placed where the whole report left the pointer.
  When that was the report arriving at the top edge, the first copy left the
  pointer pinned and the second counted as movement made while pinned: 32.6 to
  42.4 points against a threshold of 24, and the panel opened by the push under a
  hand that had stopped. `panel.a-throw-to-the-edge` was red about one run in
  five for it. The recognizer now reads the parts of one report — samples that
  share a timestamp — against where the pointer was before the report began, so
  both copies of an arrival are the arrival, and both copies of a real push
  still count. It was not `NSEvent.mouseLocation`, which the review that found
  the failure blamed: a build that logged each event's own location beside it
  found the two the same in 39 movements of 39, both copies of every split
  included, so reading the position from the event would have changed nothing.
  36 throws of 36 have opened by the dwell since, and 16 jumps of 16 to the top
  row over VNC, which used to be read as a push 2 times in 16. With the reading
  by report taken out again the throw went to the push 3 times in 16 and the
  jump 2 times in 16 — each time exactly the report that had come in two copies,
  and never one that had not.

- **The settings checks stop turning the lab's own misses into verdicts about
  uDeck.** A click at coordinates is aimed at where the accessibility API said
  the control was a moment earlier, so a window that moved or a pane still being
  laid out left the screen exactly as it was — and nothing read it back. The
  miss travelled: the settings file held nothing, and the check said "the
  operator's change is nowhere" about a uDeck that had never been asked for one.
  `ui.press` now walks the screen again until the control at that place says the
  click landed, and a control that does not is the lab failing to press it, with
  where the click went and what was found there in the reason.

  **A group of them works on a shared machine again.** The preparation refused a
  machine that already had `~/.udeck/settings.json`, and the first of these two
  checks leaves one — so the second could not run under `--vm per-group` or
  `per-run`, which is what a group is meant to be run under. A file a
  neighbouring check left behind is now taken away before uDeck is started, with
  the install having quit the uDeck that was running, and read back to be sure
  it is gone. That is the only thing the lab does to that file: the change
  itself is still a click in uDeck's own window.

  **The file is read whole, not one key deep.** Both checks read back the one
  key they had changed, so a save that kept the operator's change and dropped
  the twelve keys around it was green — and a key a settings file does not hold
  is read back at the next launch as whatever uDeck ships, which is a setting
  silently reset. They now require every key the encoder writes to still be
  there, and a few of them to still read the shipped default.

  **And when the file is not there at all, uDeck is asked why.** It says so when
  the store refuses it — `could not save the settings: …`, written through
  `DeckLog.plugins` — and the window these checks read kept two categories and
  not three, so "could not save" and "did not save" came out as the same
  sentence about two different people's problem. The window keeps that category
  now, and the verdict quotes the line when it is there.

  Four smaller ones with them. A control the walk could not print — a `|` or a
  line break in its text — was dropped silently and came back as "the Opening
  screen did not appear", which sends the reader to SwiftUI for a pipe in a
  label; it is now the lab's failure with the line in it. The only way into
  these screens is a translated menu title, so a guest that is not in English
  now fails saying which language it answers with and which titles its menu
  offers, instead of timing out with a shrug. The row's readings say the row is
  uDeck's and the machine is at rest and can say nothing about the order within
  it — four switches that all read on read the same in any order — so the prose
  that claimed otherwise is corrected, and the unit test that does hold the
  order now counts every `Toggle` on the screen rather than only the ones its
  regex happens to read. And the shortcut check says out loud that it asks two
  of its three sentences after the restart, and why pressing the replaced
  combination a second time would cost ten seconds to witness what the file and
  the line at launch have already said.

- **The lab can check the push.** `panel.push` — the pointer pinned against the
  top edge while the device keeps pushing — reported "could not check" since it
  was written, because no software in a machine could produce the movement.
  Posting a `CGEvent` delta never could: the window server tells applications the
  movement that actually happened, which at the edge is nothing. `IOHIDPostEvent`
  can, and the reason it was written off was the experiment, not the call — it
  had been tried under `sudo`, and the privilege it asks for is
  `kIOClientPrivilegeLocalUser`, which XNU answers with `CopyConsoleUser(euid)`:
  root holds no console session, so `sudo` guaranteed the refusal. As the
  logged-in user it succeeds. The check now throws the pointer at the edge and
  pushes there in one run, reads back that the pointer really is against the
  edge — a push with nothing to push against is "could not check", not a verdict
  — and then asks uDeck which path fired. It needs no driver, no system
  extension and nothing added to the golden image.

  This also measured something uDeck had only assumed: that at an edge the
  position stops changing while the delta keeps arriving. It does.

  **The throw stops at the edge**, and that is the check rather than a detail.
  uDeck counts upward movement made while the pointer was *already* pinned, so a
  throw that runs to a count instead of to the edge is itself a push — at sixty
  points a report it clears the twenty-four-point threshold twice over, the run
  says `fired by push`, and the push the check makes never matters. An audit of
  the lab on 2026-09-19 found exactly that: the first version overshot by 180
  points and the panel opened on the throw. The script now watches the pointer
  and stops when it arrives, so the threshold is left to the push. Measured
  after: twelve reports to reach the edge from the middle of the screen, nothing
  past it, and `fired by push`.

- **The login checks ask about the row they switched on, not whichever uDeck row is
  enabled.** More than one record can carry uDeck's identifier — another copy, a leftover
  — and `record_for` answered with whichever was enabled. Most of what that let through
  had already been closed by comparing the path and the row's UUID, which is worth
  saying: the audit's two named cases were red before this change. What was left was
  worse for being quieter. With uDeck's own row correctly switched off and another copy's
  row enabled beside it, the control read the other copy's and pronounced that uDeck had
  not switched off, when it had.

  After switching on, every check now looks its row up by that row's UUID. A replaced row
  arrives as no row, and says so, rather than being answered for by whatever stands in
  its place. Another copy set to open at login is named for what it is: in the control it
  is "could not check", because a machine where another copy opens at login cannot show
  this one's switch working either way, and after a restart it is named as what opened.
  A dump that prints no UUIDs still answers the old way, since no two rows can then be
  told apart.

- **`updates.sparkle` watches the uDeck that came back, instead of glancing at it.** It
  waited for a new pid after the install and returned the moment one appeared — the right
  thing for waiting, the wrong thing for judging, because an update that installed a uDeck
  which crashes on launch shows a new pid for exactly as long as the crash takes. The new
  process is now watched for ten seconds and has to be there every time it is asked, and
  the old one has to be gone: Sparkle replaces the copy that is running, so an old
  process still beside the new is an update that replaced nothing, whatever the version
  on disk says.

- **A lab that could not look stops counting as uDeck having done nothing.** Two places
  where the three outcomes broke in the direction nobody watches: an unreadable log and
  a dead feed came out as ❌ about uDeck.

  `GestureLog` is now two calls with two jobs. `read` is the oracle and raises — every
  panel verdict is a statement about what uDeck said, and an empty answer satisfies "it
  opened nothing" exactly as a real silence would, so a log that could not be read looked
  precisely like a panel that never opened. It also checks `log show`'s own exit code,
  which `ask` lets through by design: a predicate it will not parse handed back nothing
  at all, with nothing said about why. `collect` stays what it was — evidence for the
  report, and for the sentence a failing check quotes, deciding nothing.

  And `updates.sparkle` asks whether the feed still answers before it says uDeck did not
  find an update. The guest's server is a process the lab left running in a machine it is
  also driving; one that has since died gives uDeck nothing whatever to find, and the
  pane then says the check did not finish — quite correctly, about the lab.

- **`updates.wrong-key` has to see the archive served before it calls anything a
  refusal.** The control took two witnesses that uDeck had reached the signature, and
  the second was the pane saying "The check did not finish" — which uDeck prints for
  any trouble its updater runs into, including never having got as far as the archive.
  With that accepted, the control could pass having offered nothing, pressed nothing and
  downloaded nothing: the exact shape of a control that proves nothing, in the check
  written to be the one that proves something.

  Now the guest's own access log answering 200 for the archive is the only witness —
  Sparkle checks the signature after downloading, so an archive served is a signature
  that was checked and rejected. The pane's words stay in the report and decide nothing.
  An update uDeck was never offered is "could not check", because the appcast is served
  unsigned and the key is checked on download, so a missing offer is about the feed, the
  window or the click. And the control now asks whether uDeck is still there: refusing
  an update is something an application does while carrying on being itself, and "the
  version on disk did not change" is equally true of one that fell over on the press.

- **`login.survives-a-restart` proves the record opened uDeck, and says when it did
  not.** It demanded the generation stand still across the restart, from a measurement on
  2026-09-19 — 1 before, 1 after. Every one of those runs had left uDeck running across
  the restart, so the record was never what opened it, and the assertion had written the
  wrong reason for the check being green into the check. With uDeck quit and the machine
  left alone first, six restarts in six rewrote the record exactly once: 1 before, 2
  after, the same row, nothing reopened by macOS.

  So the generation is now the witness for who brought uDeck back. Unchanged: the record
  was not acted on, whatever opened uDeck was not it, and the run is "could not check".
  One more: the record opened it, which is what the check is for. More than that: uDeck
  registered itself again, which it must not, and that is still a failure.

- **And then leave the machine alone for half a minute, because quitting is not enough.**
  Measured across forty runs of the control, every one with a polite quit that took under
  a fifth of a second: three reopens in ten with no wait, and none in ten at each of
  twenty, forty-five and ninety seconds. Two explanations were measured and are wrong —
  the `pkill` fallback in `quit_app` never fires, and the record usually never leaves the
  database at all (still there after ninety seconds, eight times in ten), so what the
  ninety seconds first bought was the right answer for the wrong reason. What is left is
  the time itself. The wait is thirty seconds, which is where it was measured clean plus
  half again, and the checks still read the guest's log afterwards — a reopen that gets
  through the wait is reported rather than believed.

- **The restart checks quit uDeck first, so that only the login record can bring it
  back.** `login.off-stays-off` failed about one run in six with the record reading
  exactly what it should — `[disabled]`, the same row, the generation the switch-off
  left — and uDeck running anyway. Two days of it were spent on the database, and the
  database was never the cause. A machine caught red on 2026-09-20 said so in one line:

      loginwindow [com.apple.loginwindow.logging:TAL]
        -[PersistentAppsSupport persistentAppPreLaunch] | bundleID:place.unicorns.udeck

  macOS reopens what was running when the session ended, and both restart checks
  restarted the guest with uDeck on screen. So the control was blaming uDeck for the
  system putting back a window, and — the part that matters more —
  `login.survives-a-restart` had a second reason to be green that has nothing to do
  with the login record, on a feature whose whole point is the record.

  Both now quit uDeck before the restart, which rules it out by construction, and then
  read the guest's log to say so: a run macOS reopened into is "could not check", not a
  verdict, because it isolated nothing. "It should not happen" is what let this stand
  for two days, so it is asserted rather than assumed.

- **A control whose premise did not hold says so, instead of blaming uDeck.**
  `login.off-stays-off` fails intermittently in one of two ways, and one of them is the
  system rather than uDeck: the restart comes back with the record enabled at the
  generation it had *before* the switch — the database as it stood on disk, not uDeck
  registering again. The check already told them apart and already said which was which,
  and then reported both as ❌, blaming uDeck in the same sentence that explained uDeck was
  not the cause. That reading is now "could not check": the boot acted on a database that
  predates the switching off, so the control never got to check anything. A record at a
  later generation, or one that cannot be read, is still uDeck's to answer for.

  Seen twice on 2026-09-19 in fifteen runs, with two different signatures — this one, and
  another the check's own test does not cover, where the record after the restart is
  correctly disabled and uDeck is running anyway. The second has no explanation yet.

- **The login checks read the record they were given, not one that looks like it.**
  `login.survives-a-restart` asked only whether *an* enabled record for uDeck existed
  afterwards — not whether it named the copy that had been switched on, and not whether it
  was the same row. Both are what the feature exists to survive: another copy of uDeck with
  the same bundle identifier takes the record simply by running, which uDeck's own source
  calls the main failure, and a row can be replaced while naming the same path.
  `login.survives-an-update` had promised in its own words to catch an application racking
  up generations, and compared nothing.

  Both now compare against the record `_switch_on` returned, and the two checks want
  different things because the system does different things — measured in a guest rather
  than assumed. A restart rewrites nothing: the generation is 1 before and 1 after, so a
  later one is something having registered again. An update rewrites the record exactly
  once, 1 to 2, with the row's UUID unchanged — macOS re-filing it because the bundle at
  the path was replaced — so anything beyond that is uDeck registering itself on top.
  Asserting equality in both, which is the obvious move, would have turned a passing check
  red.

  The row's UUID is parsed for the first time, and it is what "the same record" means. A
  dump that stops printing it costs that one sentence rather than every run.

- **The panel checks ask whether the panel opened.** All three judged by `fired
  by <path>`, which uDeck writes three lines before it asks the panel to appear —
  so a panel that failed to open for everybody left every one of them green. They
  now also require the phase uDeck records from inside the change
  (`collapsed -> peek on revealRequested`), and the control requires its absence:
  a panel shown in the middle of the screen by anything at all is exactly as
  wrong, and the gesture line would never have mentioned it. The window server
  was measured as the stricter oracle and cannot be one: uDeck keeps a single
  window at the status-bar level from launch, and after the first reveal its
  shape does not go back.

## [0.5.0] — 2026-09-19

uDeck opens when you log in, if you ask it to. The setting exists because of a
measured absence: it was installed on 13 September, launched once by hand, and
after the Mac restarted nothing brought it back — for five days, until somebody
noticed it was not running. Around it, an end-to-end lab that checks this sort
of thing inside throwaway virtual machines instead of taking over the screen of
whoever is working.

- **"Open at Login".** A card in General with the switch, the path of the copy
  that would open, and — only when the system disagrees — what it says instead,
  naming the other copy of uDeck on the Mac when there is one. uDeck keeps **no
  copy of the setting**: the switch is a reading taken from the system each time
  there is a reason to take one (the pane appearing, uDeck being activated
  again, the window coming forward), because an application that remembers "the
  operator turned it on" shows a switch that is on while the system has nothing
  recorded. It registers only when asked, never at launch — registering at
  launch silently puts back a row the operator removed and makes macOS post
  "Login Item Added" at every login.

  What it says is kept honest about its own limits, measured in a machine: the
  system will not tell an application which copy holds the record, so a copy
  that exists is named as an explanation and never as proof; "the record went
  away" can only be said by an application that watched it go, because a record
  that was never there and one that was taken away arrive as the same answer;
  and the sentence under the switch follows the state — "Opens:" when it does,
  "Would open:" when it does not. A copy that is not an installed application —
  the bare binary a development build leaves behind, which carries the release
  bundle identifier — cannot register at all, and says so before it is clicked.

- **Four checks in a virtual machine prove it**, against the system's own
  Background Task Management database rather than uDeck's opinion of itself:
  switching it on puts a record there pointing at this copy, a machine that
  restarts comes back with uDeck running, a machine where it was switched off
  again comes back without it — the control, switched *on* first on purpose —
  and the record survives uDeck updating itself. Three oracles were wrong before
  one was right: System Events' "login items" is a different list from the one
  macOS acts on, `sfltool dumpbtm` answers without privileges only on a Mac
  whose shell has Full Disk Access, and the database files an application under
  `2.<bundle id>`.

- **A debug build is its own application.** `Scripts/make-app.sh --debug` now
  gives the bundle the identifier `place.unicorns.udeck.debug` and no update
  feed. Measured in a virtual machine: a second copy carrying the release's
  identifier takes over the release's login item just by being launched, either
  copy switching it off switches it off for both, and a debug build offered a
  release update installs the release over itself — becoming that second copy
  again.
- **`--test-feed` and `--test-key`** build the release configuration against a
  throwaway appcast and public key, baked into the bundle so they survive
  Sparkle's relaunch, for testing an update end to end without the real feed.
- **`--out`, `--version`, `--build` and `--zip`** in `Scripts/make-app.sh`, for
  the builds the lab tests updates with: somewhere other than `dist/`, a version
  of the caller's choosing in both keys — including `CFBundleVersion`, the one
  Sparkle compares — and the bundle left only as a zip. A lab build carries the
  release's identifier, so an unpacked copy could take the release's login item
  by being launched; it is unpacked inside a test machine and nowhere else. The
  bundle is removed however the script ends — a failed signature, a full disk, a
  signal — and `--zip` refuses to work without `--out`, so it can never empty
  `dist/`.
- **The settings window can be driven without reading its titles.** The sidebar
  sections and the update controls carry accessibility identifiers. The update
  buttons used to reach accessibility with no name at all — System Events read
  them as "button" and they could only be pressed by screen position — and every
  title is translated, so anything scripting the window broke on a language
  change.
- **The gesture says which path opened the panel.** The debug log line is now
  `fired by push on …` or `fired by dwell on …`. The two paths answer different
  input — a dwell only needs the pointer to stay in the strip, a push needs
  upward movement against the edge — and a test that drives the pointer by
  absolute position can open the panel by dwelling alone, so "it opened" is not
  evidence that the push works.

- **An end-to-end lab.** `e2e/run.sh` runs the checks that need a real login
  session inside throwaway macOS virtual machines, so they no longer have to take
  over the screen of whoever is working: a machine per check by default, cloned
  from a golden image, driven over SSH and through its own screen and pointer,
  and put back afterwards whatever happens — including on Ctrl-C. It reports
  three outcomes, not two, because "the lab could not tell" is not "uDeck is
  fine". The first checks are the update, with its wrong-key control, and the
  panel's dwell, with the pointer-in-the-middle control. (The push, the gesture's
  other path, cannot be produced inside a virtual machine — a posted delta is not
  what applications are told, and against the edge the movement is nothing — so
  that check reports "could not check" rather than passing on the dwell.) Not in CI:
  hosted runners have no nested virtualisation. See
  [`e2e/README.md`](e2e/README.md).

## [0.4.0] — 2026-09-13

The island stops being one appearance. Every situation it can be in — away,
revealed, open, full-screen, and each of those over another application's full
screen — can look its own way, and the ones that should look alike are grouped
by dragging them together. And revealing the panel now takes the keyboard, which
it had been asking for and not receiving since there was a panel.

- **The look travels instead of snapping.** Changing state used to swap the
  colours in one frame while the panel's shape was still moving — quiet island,
  hover, instantly dark, pointer away, instantly transparent, and only then the
  shape leaving. Colours and the material's own alpha now move over the same
  time the panel does: 0.12 s coming back, 0.3 s going away. Sampled mid-collapse
  over one wallpaper: `51,74,89` → `42,93,125` → `62,128,169` at rest.
- **Collapsing actually lets the keyboard go.** The panel does not disappear when
  it collapses — it is the island — so it kept first responder and key status,
  and uDeck kept the keyboard: the operator hovered, moved away, and could no
  longer type in the application he had been typing in. Collapsing gives up the
  responder and deactivates uDeck before handing the keyboard back.
- **Revealing the panel takes the keyboard, and collapsing gives it back.** A
  peek used to be deliberately non-activating, which meant the panel was on
  screen, under the pointer, and typing went into whatever was behind it. Now
  the application that had the keyboard is remembered on the way in and
  activated again on the way out — except over another application's full
  screen, where activating uDeck would not swap a focus ring but switch spaces
  and take the film away.

  It never worked before either: `takeKeyboard` asked `NSApp.isActive`, which
  for an accessory application reads `true` while another application is
  verifiably in front — measured through the panel's own log with Warp
  frontmost. So the activation never ran and nothing was ever restored. It asks
  the workspace who is in front now. Measured across a full cycle: Warp → uDeck
  → Warp.
- **A frame means "together", so one state does not get one.** Clearing
  «Настроить все вместе» left eight lone states in eight frames — eight
  statements about nothing. And clearing it now goes back to the arrangement it
  replaced rather than to that pile: the box remembers what it covered for as
  long as the window is open.
- **«Настроить все вместе» is back**, under the states. Checked means one group
  holding every situation — what uDeck shipped with — and clearing it puts each
  situation on its own, keeping what it looked like a moment before.
- **The settings file names its groups.** A dictionary keyed by anything but a
  string is encoded by Swift as a flat `[id, look, id, look]` array: correct,
  round-trips, and unreadable in the one file uDeck invites a person to open.
- **The island's material follows its state too.** The surface read the theme's
  glass while the text colours came from the state's look, so a state given its
  own material — a ghost island, say — was drawn with the theme's: the sample
  showed one panel and the screen showed another. Measured on the real island
  over the same wallpaper, before `67, 103, 126` and after `62, 128, 169`
  against a wallpaper of `60, 138, 186`.
- **A group is what you point at.** The buttons are gone and so is picking
  individual states: clicking anywhere in a frame sets the controls on that
  whole group, which is what a group is for. Joining and separating happen by
  dragging — onto a frame, or onto the strip below it. Selecting one state out
  of one frame and another out of a second was possible and meant nothing, and
  that is the shape of bug that survives a whole release because everyone
  assumes it is a feature.
- **The pane scrolls to its own end.** Scrolled to the very bottom, with the
  scroll bar at 1.0, the last control was still cut by the window's edge.
- **The notch note follows the panel's screen**, not whichever screen has the
  keyboard: it appeared and disappeared while the settings window had not moved.
- **The sample is the state you are editing.** It takes that state's shape —
  the island is an island, the open panel is a panel — fades to that state's
  «Видно», and over "another application full-screen" the two backdrops give way
  to a dark one, because the question there is whether the island is still
  findable on a film rather than whether it survives a white document.
- **States can be dragged.** Onto a frame to join it, onto the strip below to
  stand on their own; the buttons still do the same thing for anyone who would
  rather select and click.
- **A collapsed state says when it cannot be seen.** On a screen with a notch
  the hardware plays the island and nothing is drawn, so those two states carry
  a note saying so — and keep their controls, because an external monitor is
  where they apply.
- **Presets land where the knobs point.** Pouring one in changes the link being
  edited rather than always the theme, and saving one keeps what is on screen.
  Values marked as the same everywhere are left alone: a preset is about the
  character of the panel, not about undoing that decision.
- **«Вид» is two columns, and a value can be marked as the same everywhere.**
  The situations stay put on the left; the right half — what is being edited,
  the sample, the knobs — changes under them, so the sample sits directly above
  the controls that move it rather than a window away. Each value carries a
  small link switch: on, it is taken from the theme's own look whatever state is
  selected, and that beats any grouping. Both directions are written so nothing
  on screen moves at the click: switching it on makes the value you are looking
  at the one everybody gets, switching it off writes that same value into every
  group that had one of its own.
- **«Вид» has a states editor.** The eight situations are drawn as chips; the
  ones set up together sit in a frame. Click to select, «Связать» puts the
  selection in one frame, «Разъединить» takes states out of it — and a state
  that leaves keeps the look it had rather than snapping back to the theme's.
  Everything below the row edits whatever is selected, and a line under it says
  so in words. A selection that spans two frames edits nothing and says that
  too, instead of silently picking one of them.

  Not yet: dragging states between frames, and the per-value «как везде»
  switches. Both are the next slice.
- **The island has eight situations, and each can look its own way.** A state is
  a phase — away, revealed, open, full-screen — and what is behind it: ordinary
  windows, or another application holding the whole screen. States are grouped
  into links, and a link is a set of states edited together; every state belongs
  to exactly one. Values are per theme, because a Mac that switches itself at
  dusk needs both halves of the day set up; the grouping is shared, because it
  is structure rather than colour. Individual values can be marked as the same
  everywhere, and that beats any link.

  Nothing changes yet: out of the box one link holds all eight states and gives
  none of them a look of its own, which resolves to the panel that was already
  there. The editor for all of this is the next step; this one is the model
  underneath it, the resolution, and the panel drawing per state.
- **How much of the island is there is a value of the look, per state.** «Видно»
  says what share of the island — surface, tint and mark together — is on screen
  in that situation; five percent is the floor, because an island nobody can see
  is one the pointer cannot find, and that is how it comes back. It fades in
  0.3 s and wakes in 0.12 s: coming back answers something the operator just
  did, and going quiet answers nothing.

  This began as a switch of its own — «Приглушать остров», one number for every
  situation at once — and that switch is gone. A settings file that still has it
  becomes what it always meant: the two collapsed states, linked, at that much
  presence. One mechanism instead of two.
- **`Scripts/make-app.sh --install` puts the built bundle in `~/Applications`.**
  An application outside an Applications folder does not get its icon
  everywhere: measured, the same ad-hoc signed bundle shows the system's
  placeholder tile in Stage Manager's strip when it is run from a build
  directory and its own icon when it is run from `~/Applications` — identifier
  and contents unchanged, only the path.
- **The settings sidebar no longer has a toggle.** The button
  `NavigationSplitView` adds by default had nothing to anchor to in a window
  without a toolbar: it sat beside the title while the sidebar was open and
  jumped to the far right corner when it closed. It is removed rather than
  repositioned — its whole effect was to hide the window's only navigation and
  leave no way back to it.
- **`Scripts/make-app.sh --debug` bundles the debug build**, into
  `dist/uDeck-debug.app`. A bare `.build/debug/uDeck` is not an application as
  far as macOS is concerned — no Resources, so the generic executable tile
  wherever an icon is asked for, and only the embedded `Info.plist` to go on —
  which means the copy being developed did not behave like the copy being
  shipped. Now it does, and a released uDeck can stay installed beside it.

## [0.3.0] — 2026-09-10

A mark of its own, and the glass under it is the system's rather than a drawing
of one.

### uDeck has a mark of its own

- **`ū` — the first letter of the name and the bar the panel hangs from**, which
  happen to be the same shape. It replaces two placeholders: the SwiftPM
  executable's `exec` tile in the Dock, and the system's
  `rectangle.topthird.inset.filled` in the menu bar — accurate, and
  indistinguishable from every other rectangle up there.
- **Both are drawn, not stored.** `Scripts/icon/draw-mark.swift` is where the
  letter's geometry lives and `Scripts/make-icon.sh` turns it into the icon, so
  changing the weight of the letter is a line and a re-run rather than a round
  trip through an image editor. The menu-bar mark is drawn at whatever size
  AppKit asks for, because the menu bar's height is not a constant.
- **The warning state is the same mark with a dot**, rather than a different
  symbol. An icon that changes shape when something is wrong reads as a
  different application, and the operator has to learn two silhouettes instead
  of noticing one dot.

### The icon is glass the system draws, not a picture of glass

- **The icon is an Icon Composer document**, `Sources/uDeck/Support/uDeck.icon`
  — a JSON file and two SVGs. macOS draws the tile, its thickness, the light
  along the top edge and the shadow under the mark, and derives six appearances
  from the one document: light, dark, two clear and two tinted. A painted icon
  can only ever be one of those six.
- **Written as text, not in a window.** Icon Composer is a GUI application, but
  it ships `ictool`, which renders any appearance from the command line, and
  `actool` compiles the document into what a bundle carries. Nothing about the
  icon has to be opened in an editor to be changed or reviewed.
- **A painted tile was paying for a border twice.** Measured: macOS composites
  its own tile behind any `.icns`, scales the artwork to 80.5% of the canvas and
  masks it with its own corner radius — so the tile and lit edge we drew sat
  just inside the system's own. A fully transparent source comes back on that
  same tile, which is why "no tile at all" was never available.
- **The mark is an outlined path rather than a stroke.** As an SVG stroke, the
  letter's counter filled in when the system derived the dark appearance and ū
  became a blob. `draw-mark.swift` states the geometry once and converts the pen
  stroke into an outline, which every appearance reads the same way.
- **The tile is `#1A2A3E`, and the number is load-bearing.** The dark appearance
  repaints a white mark, and how it repaints it depends on how light the tile is:
  above roughly `#223650` the letter takes the tile's own colour and goes muddy
  against near-black, below it the letter stays white. The blue is the deepest
  one that keeps a white ū in the dark.
- **Two files are committed, both built by `Scripts/make-icon.sh`.**
  `Assets.car` is what macOS 26 and later read; `uDeck.icns` is the same icon
  flattened, for macOS 14 through 25. An ordinary build needs neither Xcode nor
  a rendering step.

## [0.2.1] — 2026-09-10

The first update anybody can install, and the screen it is installed from.

There is no 0.2.0. Its tag was pushed against a commit whose `Info.plist` still
said 0.1.0 — the version bump had been written and then lost to a failed script
— and the release refused to build, which is the whole reason that check is the
first step. The number is skipped rather than the tag moved: a tag that has
been pushed means one commit forever, even when nothing consumed it.

- **No window.** Sparkle's standard driver answers a check with a modal alert,
  and the commonest answer is "you are up to date" — an interruption to deliver
  the least interesting thing the check could have found, in a window uDeck did
  not draw and cannot translate. A custom `SPUUserDriver` writes what happened
  into the settings screen instead: installed version, latest version, and one
  sentence beside the button. Two numbers rather than a claim — "up to date"
  asks to be believed, "installed 0.1.0, latest 0.2.0" can be checked.
- **The settings window is in the ⌘-Tab switcher** while it is open. uDeck is an
  accessory application, which is right for a panel at the edge of the screen
  and wrong for a window somebody is working in: a window you cannot switch back
  to is a window you have to close and reopen. The policy is `.regular` for
  exactly as long as the window is open, Dock icon and all.
- **Relative times follow the panel's language, not the system's.** Without the
  locale the sentence came out half-translated — "Проверено 35 seconds ago" —
  and a check that has just finished says so in words, because the formatter
  rounds the zero and picks the future tense for it.

## [0.1.0] — 2026-09-10

The first working version: the shell, the plugin runtime, and one plugin.

### The application

- **The panel.** A non-activating `NSPanel` at the top centre of whichever
  screen the cursor is on, growing out of an island. On the built-in display
  that island is the notch itself and the panel hangs below it; on a screen with
  no notch uDeck draws its own — the same size as a real one, welded to the top
  edge — because an island that stops one menu bar short of the corner reads as
  a window near the corner. Four states: the island, a peek, a working panel and
  fullscreen. It retracts when another application is activated, and a panel
  that was being worked in comes back as it was.
- **The pointer gesture.** Two ways in: keep pushing after the cursor has
  stopped at the top edge, or rest there for a moment. Suppressed while a button
  is down, while a system menu is open, over fullscreen applications, just after
  a menu-bar click, and just after the panel closed.
- **A keyboard shortcut**, `⌃⌥U` by default and configurable. It opens the
  panel ready to type in rather than as a glance, and closes it again. Carbon's
  `RegisterEventHotKey` rather than a global event monitor, so uDeck still asks
  macOS for no permissions: one registered combination is handed to the
  application, which is not the same thing as watching the keyboard.
- **Tabs and a 12-column grid.** Windows are dragged by their title bar and
  resized from a corner, in whole cells; neighbours make room and everything
  settles upward. The arrangement is a file, so it survives a restart and can be
  copied between machines.
- **Card rendering** for all seven row types, in three densities, in the glass
  look — with staleness drawn rather than described.
- **The empty state**, which is what an install with no plugins shows: a plugin
  picker that also lists the folders that failed to load, and why.
- **A settings window**: how the panel opens, density, and — the largest part —
  what is installed, what each plugin asked for, and the settings each plugin
  declared, rendered by the host so no plugin has to ship a settings screen.
- **A menu-bar item**, which is the only way to quit an application with no Dock
  icon, and a second way to open the panel.

### The plugin runtime

- **Discovery** from `~/.udeck/plugins/`, relocatable with `UDECK_HOME`. A
  folder that fails to load is shown with its reason rather than skipped.
- **`poll` producers** run under a deadline the host enforces, because a stock
  macOS has neither `timeout` nor `gtimeout` and a shell producer cannot police
  itself. Killing one kills what it started.
- **An output cap**, so a producer stuck in a printing loop is stopped.
- **A legible failure for every way a producer can fail** — timed out, crashed,
  printed nothing, printed something that is not a card, printed too much, could
  not be started, was never permitted.
- **Staleness**: a card past its `ttl` is dimmed and dated; past a multiple of
  it, its values are hidden. "The source is quiet" looks like neither "fine" nor
  "broken".
- **Permissions** declared by the manifest, decided by the operator, and honest
  about which of them the host can genuinely hold.
- **`resident` plugins are described by the manifest format** and not
  implemented, so that adding them later cannot break plugins written today.

### The examples are one shape

- **Every example has a manifest, a translation beside it, a README saying what
  it demonstrates and what you should see, and an executable producer** — and CI
  checks all four, because otherwise the shape is a convention and a convention
  is whatever the last person to add an example happened to do.
- **[examples/README.md](examples/README.md)** says which example answers which
  question, so the four stop being a pile to read in order.

### Writing a plugin

- **A walkthrough**, [docs/writing-a-plugin.md](docs/writing-a-plugin.md): an
  empty folder to something on the panel, then a card, a source, settings,
  permissions, buttons, two languages, what the host does when a producer
  misbehaves, and a checklist to run before shipping. The contract stays what it
  was and is now named as the reference rather than the starting point.
- **`Scripts/new-plugin.sh`** writes a plugin that already works into the folder
  uDeck watches. The point is not saving twenty lines of manifest: it is that a
  first plugin should *run* before it is edited, so that when it stops working
  its author knows which of their own changes did it.

### A plugin that will not run says so where you are looking

- **The menu-bar item carries it.** A plugin's problems were already written
  down — in the settings screen and next to the plugin in the picker — and both
  of those need somebody to go and look. The menu-bar item is the only part of
  uDeck on screen without being asked for, so the icon takes a warning badge and
  the first row of the menu says how many will not run and opens the screen that
  says why. It clears itself when the plugin is fixed or removed, because the
  folder is watched.

### uDeck updates itself

- **Sparkle**, and it is the project's first dependency. The parts of updating
  an application that look easy — checking a feed, downloading, replacing a
  bundle that is currently running, relaunching — are the parts that fail
  quietly, on the machine of somebody who is not watching.
- **Automatic checks are off until switched on.** uDeck otherwise makes no
  network connection at all and asks macOS for no permissions, so the first
  outbound connection this application ever makes is one the operator chose.
  The switch says what it will start doing rather than just "check".
- **A tag is the whole release.** `.github/workflows/release.yml` builds on
  `v*`, refuses a tag that disagrees with `CFBundleShortVersionString`, runs the
  tests, assembles the bundle, archives it with `ditto` (which keeps the
  symlinks a signed bundle is made of), signs the archive with an EdDSA key from
  the repository's secrets, and publishes the archive and the appcast as release
  assets. The feed is `releases/latest/download/appcast.xml` — a stable URL that
  needs no hosting.
- **`Scripts/adhoc.entitlements`** exists because of one rule: the hardened
  runtime turns on library validation, which requires every loaded library to be
  signed by the same team as the application — and ad-hoc signing expresses no
  team, so an ad-hoc app and an ad-hoc framework are not the same team but two
  things with no team. dyld refuses the framework and the application does not
  start. Scoped to ad-hoc, so a Developer ID build keeps library validation.

### The plugins folder is watched

- **Adding or removing a plugin no longer needs telling.** The list used to be
  whatever was on disk when uDeck started: a plugin copied in did nothing until
  the operator found the "Look again" button, and one taken out stayed in the
  picker offering to add something that was not there. FSEvents rather than a
  directory source, because half of what matters happens *inside* a plugin's
  folder — a manifest edited in place, a translation dropped beside it, a
  producer made executable. Coalesced twice, so expanding an archive is one
  re-read rather than one per file.

### uDeck is a platform a plugin cannot break

An audit of what a plugin could still do to the host, and what it found:

- **Two traps a manifest could reach.** `"interval": 1e308` is correctly
  rejected and the settings row for the plugin it rejected still formatted it —
  `Int(someDouble)` traps outside `Int`'s range. A setting declaring only
  `"min": 9223372036854775807` overflowed computing its editing range. A trap
  cannot be caught; both took the process.
- **Three ways to freeze the panel that the card limits did not cover.**
  `actions` were unbounded in count, label and argv; `canvas` and `unsupported`
  rows walked past the trimming, so a 900 KB row *name* was a 900 KB string to
  shape; and the output cap bounded what was noticed rather than what was kept,
  so a fast producer could make a 1 MiB limit retain hundreds of megabytes.
- **Consent that outlived what it was given for.** A grant is decided against a
  version; an action consulted only the stored grant, so a new version that
  asks for nothing still ran the old version's commands. And an action's
  relative path was contained lexically while a manifest's `run` was contained
  with symlinks resolved — two copies of one rule, one of them decoration.
  There is one resolver now.
- **A floor on the durations.** `"interval": 1e-12` is positive, finite and
  inside the ceiling, and truncates to a zero-length sleep.
- **Backoff for a failing poll plugin**, doubling to a minute, reset by the
  first card. Manual refresh ignores it.
- **A refresh no longer queues behind its slowest producer**, four at a time.
- **A window hint taller than the grid draws is refused** rather than silently
  clamped.
- **Every run gets a process group of its own.** Foundation's `Process` cannot
  ask for one, so the producer is spawned by hand. What it buys: the old cleanup
  had to enumerate the process tree *before* signalling — once the direct child
  dies its children belong to `launchd` — and it only ever ran on a deadline or
  an output overrun, so a producer that started something detached and exited
  *successfully* left it behind on every poll. Ending a group has no such
  window. The escalation to `SIGKILL` no longer stops when the direct child
  exits, either: its comment said "nothing left to kill", which was true only of
  a producer that had started nothing.
- **Signal dispositions are reset in the child.** They survive `exec`, so a
  producer inherited the host's — and a shell cannot trap a signal that was
  already ignored when it started. The polite `SIGTERM` was reaching producers
  that could not act on it, and every well-behaved one cost the full grace
  period and then a `SIGKILL`.

### The bundled plugin

- **Disk space** — how much room is left, counted per disk rather than per
  mount. A `df` line is not a disk: the five APFS volumes of one container all
  report the same free pool, so listing them shows the same 657 GB five times
  and summing them claims three terabytes on a one-terabyte disk. Free space is
  taken once, used space is summed, and fullness is measured against what the
  disk can still hold rather than against a total the operator can never
  reach.

### Around the code

- **`UDeckCore`** holds every decision that can be made without AppKit, so the
  gesture can be tested against a fabricated event stream and the geometry
  against real screens. 143 tests.
- **Documentation**: the [plugin contract](docs/plugin-api.md), a README, a
  contributing guide, and a contributor licence agreement.
- **CI** on GitHub Actions: the build, the Swift tests, and the plugin's own
  Python tests.
- **`Scripts/make-app.sh`** assembles `uDeck.app` from a release build and signs
  it. Ad-hoc by default; `--sign` takes a Developer ID when there is one, and the
  hardened runtime is on from the start so notarisation is a step rather than a
  refactor.
- **Logging** through the unified logging system, so the gate that stopped a
  gesture or the reason a panel closed can be read afterwards:
  `log stream --predicate 'subsystem == "place.unicorns.udeck"' --level debug`.
- **Example plugins** in `examples/`: `hello-card` (every row type),
  `slow-plugin` (hangs on purpose) and `broken-card` (prints something that is
  not a card). They are the test fixtures as well as the documentation.

### Deliberately not here

Resident plugins and the terminal they exist for; the `canvas` row a plugin
would draw itself; a plugin registry; the application
switcher, which would need Accessibility; host-side history for sparklines; and
notarisation.
