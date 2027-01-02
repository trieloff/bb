# DoubbleVision

A native bb app for Apple Vision Pro, iPhone, iPad and Mac: SwiftUI around the web
app that your bb server already serves. It is a community prototype, not the
official bb app, and ships under the bundle identifier you give it.

The official app (`apps/mobile`) is React Native and Expo, and neither supports
visionOS, so this shell is written for the system instead. It speaks the same
bridge protocol (`packages/mobile-bridge`) as `apps/mobile`, so the web app
treats both alike.

`Sources/Vision` has the windows on Apple Vision Pro, `Sources/Handheld` those on
iPhone, iPad and Mac. Both share the rest. `Sources/Tabs` is the frame: the tabs, and
who of them has the window's one web page. `ThreadScreen` there is a thread: the
app's own messages and message box, with the page behind them, unseen. It comes to
the front only for what the app has nothing of its own for, such as a plugin's form.

[The concepts of the app](docs/concepts/README.md) are on one endless page: each with a
picture of every way it shows, and what doesn't fit together yet.

## Plugins

The app works with any bb server. These plugins aren't part of bb. Install those you
want on the server, and the app finds them by itself:

| Plugin                                                   | In the app                                                                                          | Without it                                                                 |
| -------------------------------------------------------- | --------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| [Decisions](https://github.com/ai-ecoverse/bb-decisions) | The Inbox with its answers, coordinators, snooze and settle, search in all pull requests and issues | The Inbox has the threads that ask or failed, Projects has no coordinators |
| [Audio](https://github.com/ai-ecoverse/bb-audio)         | [Talking with DoubbleV](#talking-with-doubblev)                                                     | No Talk button                                                             |
| [Unfurl](https://github.com/ai-ecoverse/bb-unfurl)       | Cards for the links in a message, and Merge and Close on those of pull requests                     | Links are only in the text                                                 |
| [A2UI](https://github.com/ai-ecoverse/bb-a2ui)           | Agents answer with [surfaces](#whats-native-everywhere): cards, charts, forms                       | Agents make none, and buttons in older ones send nothing                   |
| [FMC](https://github.com/ai-ecoverse/bb-fmc)             | [Diagrams](#diagrams) of systems in messages and files, with notes on their parts                   | They're shown as code                                                      |
| [Rex](https://github.com/ai-ecoverse/bb-rex)             | A thread's terminal opens in the [Rex](https://www.superlogical.com/rex) app                        | No terminal                                                                |

```sh
bb plugin install git:github.com/ai-ecoverse/bb-decisions
bb plugin install git:github.com/ai-ecoverse/bb-audio
bb plugin install git:github.com/ai-ecoverse/bb-unfurl
bb plugin install git:github.com/ai-ecoverse/bb-a2ui
bb plugin install git:github.com/ai-ecoverse/bb-rex
bb plugin install git:github.com/ai-ecoverse/bb-fmc
```

Decisions needs bb 0.51, the others 0.52. Take Decisions and Audio from their
main branch, as above; a released version may lack what the app asks for.

These come with bb. Turn one off, and what it does is missing in the app too:

| Plugin                 | In the app                                                  |
| ---------------------- | ----------------------------------------------------------- |
| `bb--git`              | A thread's changes                                          |
| `bb--github-pr-status` | Pull requests in lists and details                          |
| `inline-vis`           | Pages in messages                                           |
| `browser-automation`   | The [browser](#an-agents-browser) an agent uses, live       |
| `side-chat`            | Side chats                                                  |
| `secrets`              | The form for keys and passwords                             |
| `automations`          | A thread's automations, and when they run next              |
| `push-notifications`   | How loud a thread is                                        |
| `ask-user-question`    | Questions an agent asks                                     |
| `provider-codex`       | Questions Codex asks while it goes on                       |
| `connect`              | Pairing, reaching bb from elsewhere, and a thread's servers |

## What's native everywhere

- **Four tabs**: Inbox has what waits for you, and its badge counts that. Work
  has the threads that work, have news or are pinned, Projects has all projects,
  and Search all threads. The badge of Projects counts the coordinators with
  something to read. On a phone each tab
  remembers the thread open in it, and choosing it again goes back to its list.
  Where the thread is beside the list, it stays when you go to another tab, with
  what you were writing. Only the Inbox shows the thread of what waits instead, or on a
  Mac its card, and you find yours again after it. On an iPad the tabs are at the bottom of the
  list's sidebar. Hide it and they go with it; the button that brings it back then
  counts what waits.
- **For another device**: some small things can only be done on one, such as an update of the
  Mac's app. They're only for you on that device, and what's for the watch or the car is so on
  the iPhone, too. Elsewhere no list or number has them. A quiet row at the end of For you says
  how many there are, and unfolds to tick them off. In its thread a card has all of them, with
  the sign of the device. Needs bb-decisions with `devices`. `Attention/Device.swift` decides
  what's for which, as the queue is read, so whatever shows or counts it agrees.
- **The sliders** over a list have bb's other pages, the servers, Reload, and the open
  source software in the app. Add what you build in to `OpenSourceView.swift`.
- **Search** starts with every thread by day, archived ones too, which load as you
  scroll. Each day says how many threads it has, once all of them are there.
  With bb-decisions you choose between all, open, snoozed (by the day they
  wake) and settled ones. Type, and it finds projects, threads, messages, pull requests and
  issues, and files, each in a section of its own. A project comes first and stands for its
  coordinator, too: it opens that, or without one a new thread, as in Projects. ⌘K finds and
  opens projects with the same code (`PlaceFinding.swift`, `AppPlaces.enter`). Filtered by a
  project, a coordinator, snoozed or settled there are none. Chips narrow it down to a
  project, a coordinator, this week or unread threads. A message opens its thread
  at that place, and a file opens beside its thread. ⌘F leads to the field,
  and so does ⌘K on an iPhone and Apple Vision Pro. Pull requests and issues need bb-decisions with `searchWork`; without it,
  you find those of your threads. Files come from the projects of your last
  threads, five at most. The last five searches stay on the device, out of its
  backups, until you clear them. The field is the app's own (`SearchBox.swift`): on an
  iPhone at the bottom, where a thread has its message box, on an iPad and an open
  iPhone Duo at the top of the list. A Mac and Apple Vision Pro have the system's.
  In the empty field you see what rises this week: up to six topics, each with its last
  14 days as a line (a Mac's menu only has their names). Choose one, and it's in the
  field like the chips, with all its threads below, settled ones too. While you type, a
  topic and up to three searches are suggested. They only change together with the
  threads found and are left out if they come later, so nothing moves under your finger
  (`Searcher.swift`). Above an iPhone's keyboard there's less room: four topics if there
  are last searches, and three suggestions with the topic among them. Topics need
  bb-decisions with `listTopics`; a server without it isn't asked again for an hour
  (`ThreadTopics.swift`).
  Ask an agent, below what was found, begins a thread that looks further: in no project,
  with the agent and model a new thread there has, the least reasoning the model offers and
  the `bb-cli` skill. New threads don't take that reasoning over (`AgentSearch.swift`,
  `packages/vision-timeline/src/agent-search.ts`).
- **The palette** opens with ⌘K (or ⇧⌘P, as in bb) on a Mac and an iPad with a keyboard,
  over whatever is in the window; ⌘K or Escape closes it, and the cursor is back where it
  was. It has the threads the window was in, the last one first and the one before
  chosen: ⌘K, Return goes to and fro between two. Type to find threads and projects, and
  after them commands, in any order of words and with small mistakes
  (`packages/vision-timeline/src/palette.ts`, with the matcher of the `@` mentions). Of
  what matches as well, threads you were in come first, then the latest, and the one in
  view last; archived ones are below the commands. A project opens its coordinator, or begins a new thread there. Commands are what the
  app's buttons, the settings menu, the thread's own menu and plugins' buttons do. The last
  two rows look for the words in Search, and have an agent look. Arrows, Tab, ⌃N and ⌃P choose, Return opens, and
  ⌘Return opens a thread in a window of its own. Its rows are ready before the server or
  bb's code is asked for anything (`Handheld/Palette.swift`).
- **Back and forward** (⌘[ and ⌘]) go through what the window has shown, on a Mac
  and an iPad with the list beside the thread. Hold a button for where it leads. A step is
  a thread, and the Inbox with what it waits for is another, a card too; so is the Inbox
  when nothing waits, and what comes to its front by itself then is no other. The tab comes
  along. A list with no thread open is no step, nor is a page in a sheet: ⌘[ closes it.
  Archived and deleted threads are passed over until that's taken back. What was ahead goes
  once something else opens (`Views/Journey.swift`).
- **Work** is a wall of tiles: what's pinned, then Unread, At work and Snoozed. A thread is only
  in the first of them that fits. A tile has the last picture in the thread (or its drawing)
  and its title; the newest unread one goes across, with what it says. A dot is news, and
  an orange or red sign means that it waits for you. At work, the more a thread did since you
  read it, the larger its tile: with lines changed, commits, calls of tools, and a bar for
  each stretch of that time, as high as it was busy. Pinned ones are small whatever they did,
  three to a row on a phone, and say all of it but the commits. The numbers need bb-decisions with
  `listSinceRead`; without it the tiles have only the time. The rows are full however many
  tiles there are (`Model/WallPlan.swift`), and none moves while you look: they're arranged
  anew when you come back to the tab or the app. Hold a tile for its menu; "Select" there turns
  the wall into rows with all their words and numbers. "Read all" asks first above ten and
  can be taken back. A thread is read once you open it, but its tile stays until you leave the
  list. Unread coordinators are in Projects only. The pictures stay on the device, small,
  and never come from another server than bb's.
- **Projects** has a row for each: its picture, its name, its repository or folder,
  and how many threads are open, the one used last first. Tap it for a new thread
  there, or hold it to see its threads. The plus button adds a project: a repository
  your agents have used, or any folder on one of bb's machines, also a new one. The
  name of a folder leads to those around it. While the list is hidden, a button for a new
  thread has its place, with the project of the thread in view.
- **Thread rows** say in words what a thread does, and have its pull request with
  GitHub's sign and colour, also for one in the merge queue: that one is still open
  and counts as such. What waits for you has the same sign as in the Inbox.
  Elsewhere, threads that belong together are one row with a count, which folds out.
- **Hold a thread** for its menu: read, snooze and settle on top, then pin, select,
  share, its pull request, rename, notifications, a window of its own and delete.
  Swipe right to read or pin it, left to snooze or settle it. All but renaming,
  notifications and deleting can be taken back.
- **Several threads at once**: choose Select in a thread's menu, or drag down the
  list with two fingers. Read, snooze, settle or reply to all of them at the
  bottom; More has pin, move under another thread, notifications and delete. With
  a keyboard, the shift key and ⌘A work as well.
- **A new thread** has the projects used last at hand, all others from A to Z in a
  menu, and its machine, branch and permissions below. It opens in a sheet, as bb's
  other pages do, so you're back where you were once you close it. The place, agent, model,
  reasoning and speed you chose last are there again in every project, also after a new start,
  on that device (`Sources/Shared/NewThreadChoices.swift`). Permissions go by project.
- **Undo**: what you did stands in the title's place for as long as it can be
  taken back, and so does why an answer didn't go out. On a Mac it's below the list.
- **Conversations**: a thread's messages are the app's own, live as the agent
  works. Links to files open beside the thread. Earlier messages load as you scroll
  up, and a link to a message (`#msg=42`) leads right to it. What you send shows at
  once.
- **Long answers** can be skimmed: what an agent says first, its headings and its bold
  words are bright, and the rest is softer, unless Increase Contrast is on. A list's
  marks stand in the margin.
- **Code** in a line has the colour of a link and a band behind it as high as the line. A tap
  copies it. Hold it, or a block of code, for a menu with Copy and Share, and with that of the
  message in it (`CodeInWords.swift`). In a table that menu is the table's, and code that
  names a thread or leads to a page is a link.
- **Tables** have columns as wide as what's in them asks for: short ones never wrap, long
  ones share what's left, and numbers stand on the right. Two or three always fit a phone.
  If there are too many, the table is pushed aside, and what its rows are about stays. That
  one, and one of more than 15 rows, has a button that opens it large. Hold a table, or
  click it on the right, to copy it: as a table for Mail and Numbers, and as Markdown.
- **What an agent did** between two things it said is a strip of little terminals
  that goes from edge to edge: commands with the end of their output in its colours,
  edits, searches and the other tools, all of one size. The sign of each tells what
  kind of program it was: git, a pull request, Python, a search, tests. Of several in
  one line it's the one that does something (`packages/vision-timeline/src/signs.ts`,
  made from what agents call most). JSON has colours wherever it stands in the output, or in
  what a tool was given, unless the program coloured it itself (`PrintedJSON.swift`).
  One that runs shows its output and its time as it goes, one that failed its exit code.
  Touch one to read, select and copy all of it, with what the agent thought before.
- **What came of it** shows instead of the output where the app can tell: the threads a
  call started, told or put away, a decision with its options or pictures and what
  you answered, a snooze with what ended it, pull requests and issues as they stand now
  or as a list, tests, checks and builds with what failed, a commit, an automation, a
  coordinator's status, what a web search found, and a page that was read or opened, as a
  link's card shows it. So do commits, changes and the working copy as git has them, the
  first lines of a file, a skill, a customer's question, a server's answer and a download.
  A secret shows its name only, here and in the whole call. A command that did several of
  these has a line for each. Touch such a card to go to the thread, the decision or the
  page. Its title line or a long press has the whole call.
- **Threads an answer names** are small cards below it, with how they stand.
- **Pictures, films and 3D models** an agent looked at, made or shows, and those you sent, are strips of
  their own, in their own proportions. One opens as large as the window, and so does
  one that a message only links to. A swipe goes on to the next of the thread, two
  taps go closer, one leaves nothing but the picture, and a flick down puts it away.
  Words in it can be selected. Pictures in the message box, beside the thread, on
  decision cards and in surfaces open the same way. One whose file is gone is left out.
  A [film or a 3D model](#films-and-3d-models) also has a tile if a message only links to it.
- **Link cards**: with the Unfurl plugin, all pages a message leads to are cards
  below it. A post on X reads like one, with its name, words and photo; the device
  takes the photo from the page X has for showing posts elsewhere. Something on
  GitHub says what it is and how it stands, and shows the lines or the comment that's
  meant. A page that names no picture shows how it looks: the device opens it out of
  sight, without cookies, and leaves the picture out if there's only a login or a
  question about cookies to see. Merge and Close on a pull request's card ask the
  thread's agent for it once you confirm.
- **Messages nobody typed**: what another thread, an automation or a pull request
  you snoozed for wrote into a thread is a card that says who it's from, and leads
  there. Several that came one after the other are a strip, each in front of the
  pages it leads to. Touch one to read all of it.
- **What you unfold** at the end of a thread comes into view, or its beginning if it's
  higher than the screen.
- **New since**: a thread with something new opens where you left off, under a
  line with the time.
- **Pages in messages**: what an agent shows with the inline-vis plugin, written
  in the message or as a file, runs right there at its own height, and large in a
  sheet. As in the web app it is kept apart: it gets neither cookies nor a way to
  the app, and only a link you tap leads out of it.
- **Surfaces**: what an agent describes in [A2UI](https://a2ui.org) for the a2ui
  plugin is drawn from the app's own views: cards, charts, tables, two pictures to
  compare, and forms. No web page is part of it, and the only script is a function that
  [calculates](#surfaces-that-calculate). A larger one lies in a
  file, and its row in the message opens it beside the thread. Only a button you tap
  sends something, and what you sent stays marked. A part that isn't right is left out,
  with a word about it, and so is a field for a secret: what's typed goes into the
  thread. `Resources/surface-catalog.json` and `Tests/Surfaces` are copies
  from the plugin's `spec` folder.
- **A message's menu**: long-press a message to reply, which quotes it, to copy it,
  take a part of its text or share it. From an answer you can also ask about it in a
  side chat, or go on from there in a new thread, and your own you can edit and send
  again. "Send to thread…" quotes it in another thread or a new one, with a link back
  and a word of yours. Each is only there where the server and the agent can do it.
- **Message box**: the app's own, in glass, with the system's keyboard,
  dictation and paste. It's one row, also while you write, and grows by a few lines
  before it scrolls. You can write at once, before bb's page is there. What you
  don't send stays with its thread, across launches too. What `@`, `/` and `#` find
  is in a list above the box: by a few letters, by words in any order, or with a
  mistake in one, and a thread also by its project and a word of its title. Archived
  threads are among them. Quotes and files are above the text, each with a
  button that takes it out. With a real keyboard, Return sends, Shift-Return starts
  a line, Command-Return steers, the up arrow in an empty box brings back what you
  sent before, and bb's shortcuts work.
- **A new thread** has its project, place, branch, agent and model in two rows of chips.
  The rest of the page is one grid: the project's open issues and your latest screenshots and
  screen recordings, the newest first, but no more than two of a kind in a row while there are
  others. Tap an issue to name it in the message and a screenshot or a recording to attach it,
  and again to take it back.
  A fork without issues of its own shows those of the repository it was forked from. The
  screenshots come once you tap their tile: a Mac asks for the folder, the others for access to
  Photos. Without access to all of them the tile stays, for you to choose more, or to get to the
  system's settings if you said no. Hold a screenshot to hide them again. Issues need bb-decisions with `listIssues`.
  The place chosen last, such as a new worktree, is there again the next time, in
  every project.
  "More in bb" has bb's own page for the rest, such as a new machine in the cloud.
- **How a message goes out**: the arrow sends it the usual way. Hold it for the
  others: while the agent works, a message can steer it or wait in the queue.
  "Send later…" offers tonight, tomorrow, Monday and any time. With nothing written,
  the button stops the agent, and with a message Stop is in the menu. A message is in
  the thread at once. If it can't be sent, it's back in the box, with the reason.
- **What plugins add** to the menus of the web app's box is in the same menus here,
  and their buttons beside it are in the plus button's.
- **The keyboard** stays after sending, and comes back once a menu or panel opened
  from the box is gone.
- **Videos** and screen recordings larger than the 35 MB bb takes are made smaller
  on the device.
- **Pictures** in any other format than PNG, JPEG, GIF, WebP or SVG are converted before
  they leave the device, as bb and most agents can't open them: to PNG if they're partly
  transparent, to JPEG otherwise. That covers HEIC from an iPhone and TIFF from a Mac, also
  where a Mac wraps the picture in an archive. They keep their size, but not where they
  were taken.
- **What agents ask**: a question, a command or edit to approve or a plan to
  review takes the message box's place until you answer it. Several questions
  are answered in one go. What else waits is a sign with its number meanwhile.
- **Secrets**: when an agent needs a key or a password, a card says what for, and
  a sheet takes it in fields that hide what you enter and can fill it in from
  Passwords. bb puts it into the file the agent named; the agent isn't shown it.
  What other plugins ask with a form of their own stays in the page.
- **One message box**: nothing else floats at the end of a thread. What goes on
  around it is in the box. The most urgent has a line at its head: what the thread
  waits for with the suggested answer, a talk, an answer to take back, that it's
  snoozed or the connection lost, or what the page says, such as that it's archived.
  The rest are signs before the arrow, with how many there are if there's room:
  background jobs, workers, messages for later, and what else would have a line.
  Touch one for the details. While you write on an iPhone they make room.
- **Workers** are whoever works for a thread: the threads it started, and the sub-agents
  inside of it. Their sign is the gear of Work.
- **Background jobs** are little terminals with the last lines each printed, read anew
  every two seconds while you look (`JobsPanel.swift`). bb doesn't pass on what a running
  command prints. But Claude Code names the file it goes to as the command begins
  (`outputs.ts` in `packages/vision-timeline`), and bb hands out files of the thread's
  machine. A job without such a file, or that prints nothing, only has its title line.
- **The title** says which thread this one belongs to, or else its project. Behind it
  is the thread's picture, or without one, its drawing: the same one as in the lists.
  The thread has its colour from there. Touch the title or pull it down for the rest:
  all its pictures, how it stands, the thread it belongs to, a button for what's next,
  such as Merge or its changes, one that settles it, and its menu. The text below
  doesn't move. Its look comes from the Decisions plugin and stays the same while you
  read; "Cover…" in the menu, or holding a picture, changes it.
- **Queued messages** are in the order they go, each with what it waits for. Touch
  the dots to send one now, edit it, send it later or first, together with those
  above it, or delete it. Swiping sends or deletes, and dragging changes the order.
  What goes as soon as it can is a pile at the end of the conversation, with your last
  one on top and the reason they wait. Its arrow sends them anyway, and a touch on it
  leads to each of them.
- **The running step** is at the end of the conversation: how far the agent's to-do
  list is, what it's at, and for how long. A running command says that itself. The
  message box has the button that stops it.
- **Details**: open decisions and what's for you, pull requests in words, the workers of a thread,
  its forks, the servers it shares, its changes and commits, the pages and pictures in it, its
  machine, model, memory and notifications, and what its parent hears of it. Merging asks first. On an iPhone they're a sheet, on an iPad a sidebar, and on Apple Vision Pro
  a column beside the thread. Beside it they stay open or closed as you left them.
- **Automations** have a row in the details of each thread that has any, with how many there are
  and when the next one runs. For a coordinator they're those that write to it or its workers and
  those of its projects, but for another coordinator's; for any other thread those that write to
  it. On their page what doesn't work comes first, then what's next, then what's paused. Swipe or
  hold one to run, pause or delete it. Open it for its message, its times and its last runs, each
  of which leads to its thread. What has stood still for a week is folded, as agents leave
  hundreds, and what had its one time isn't listed. An agent makes new ones. `Agenda.swift` asks the
  plugin for what a thread's page shows, project by project, and again once the server says that
  something changed there. Only Up next may ask for all of them. Usual schedules are in words (`Cadence.swift`), others as cron has
  them.
- **Servers** a thread shares through bb connect are in its details, each with its port and
  address. A tap opens it, and holding it copies the link. bb connect doesn't keep which
  thread shared one, so the app takes those the loaded messages link to or have a
  `bb connect expose` for (`Details/SharedServers.swift`). One is listed until it's
  unexposed, whether it still answers or not.
- **What's open beside a thread** is in its details, the same tabs as in bb's other
  windows. The app shows changes and files itself: diffs and code in colours, with
  their line numbers, Markdown laid out with its pictures, HTML as a live page with
  its own styles, scripts and pictures, and pictures and PDFs in the system's viewer.
  The details have three parts side by side: **Details**, **Files** with the open ones, the
  thread's folder and a terminal, and **Web** with the open pages and a field for an address.
  The terminal is the thread's own session in
  [Rex](https://www.superlogical.com/rex), if you have that app and bb has its
  [plugin](#plugins). A side chat and what plugins have are in the thread's menu.
  What's open has a button in the bar that gives it all of the window.
  The title of a tab leads to the others, closes it, and shows Markdown and HTML the
  way they're written; hold one in the details to put them in order. With the Unfurl
  plugin a web page has its site's icon there.
- **The plus button** opens a menu with your photos, the camera, files and ways to
  begin a message. Hold it to go straight to your photos.
- **Screenshots** is off until you switch it on in that menu, on each device. Then
  the plus button shows your latest screenshots over the messages, the newest first. Tap
  one to attach it and again to take it out, as many as you like, and write on: the tray
  goes as you do, or with a tap beside it. Meanwhile the button has three dots, which open
  the menu.
- **Model, permissions and memory** are in the menu of the plus button, each with
  what's chosen now. Memory tells how full the agent's context is, what of, what it
  cost, and compacts it.
- **Dialogs**: what bb asks in a dialog, such as a thread's new name or whether to
  delete it, the app asks with an alert or a sheet.
- **Notices**: bb's short messages, such as "Thread link copied", come in from the
  top. Swipe one up to dismiss it. What bb says above its message box, such as
  that a thread is archived, is in the app's, with its buttons. The app says there
  when the server can't be reached.
- **Toolbar**: what the page has in its header is in the system's bar instead:
  the title, which opens the thread's header, and the rest is in its details. A
  header with more in it than a bar can show, as in a diff, stays the page's.
- **bb's other pages**: the page's own sidebar and rail of icons don't show. The
  sliders have what's in them: Plugins, the pages of plugins in your order, and
  Settings. Settings keep their list of sections.
- **Menus**: the page's own "…", long-press and dropdown menus open as system menus too, submenus
  included. What needs more words than a menu has room for, or a search field,
  opens as a list of the app's: permission modes, projects, environments, and
  the model with its reasoning and speed.

With the [Decisions](#plugins) plugin on the server:

- **Shelves**: the list in Search has the plugin's sections: Pinned, with open questions
  on top, Coordinators, Next Action, Waiting, Snoozed and, for a day, Settled.
  They group by project if the plugin's setting says so, each project under a
  heading of its own. Sections and projects fold.
- **Families**: the threads a thread started are under it. A folded family shows
  the most urgent state in it, and folds are the same on every device.
- **Settle and snooze**: from a thread's menu or with a swipe, both with undo. Snoozing lasts longer each time a thread comes back with
  nothing new. Settling the open thread goes on to the next one.
- **Coordinators** come first in Projects. On top is all that's open, as water: every issue,
  pull request and worker thread of the last week is a line from when it was opened to when it
  was finished, the oldest at the bottom, so it's as high as there was work. A line is light if
  it took hours and dark as wine if it took weeks. The last day has a third of the width, what's
  open goes on past now, and below hang the pull requests that landed. As the list goes up, a
  strip of it stays and fills with the water of the rows gone by: "103 of 148". Below it they
  are in groups by who's next (`CoordinatorGroups`). **For you** has a row for each that asks
  for something, with what that is in two lines and its sign. **At work** has one line of what it
  says itself, and a gear with the number of its workers. **Waiting** and **Quiet** are only
  names (`CoordinatorChips`), as nothing is up to anyone there: what waits has what fails, the
  open pull requests and the issues beside its name, with GitHub's signs. While you select
  several, each name has a row to tick. What many names begin
  with is paler than the rest of them. In a group they come hardest first: what waits, in the
  order of the Inbox, then by the plugin's measure of backlog and pace. Sort, in the menu on
  top, has their name, last activity or open pull requests instead. A
  thread's menu makes it a coordinator, or no longer one. The projects without one
  are below, and those whose repository is archived on GitHub are folded at the end
  (`listProjectStates`, which also says when archived threads were last used). The water needs a
  bb-decisions with `listWork`; with an older one the page is the same without it.
- **A project's picture** is what its repository shows on GitHub, or else the first
  picture of its README, or its owner's icon, in the project's own colour where
  several share it. The Decisions plugin finds them
  (`listProjectPictures`), and `ProjectPictures` keeps small ones on the device.
  Without one, or with an older plugin, a project has its letters.
- **Pinned coordinators** are cards above the others, two a row, each in the
  colour its thread has, on the thread's picture in its texture, or the texture's own drawing.
  At the foot is its water, with the name riding on that. The water is in
  the card's colour too, light where work is new and deep where it's old (`WaterTint.own`), and so
  it is below a coordinator's picture. On the right are an amber sign for what it asks, a red one
  if it stands still, a white dot for news, and a green one where the water is now while it works.
  Hold a row or a name to pin it, and once there are cards, drag
  it up to them. Dragging changes their order, as does a card's menu, and it's the same in bb.
  `Sources/Views/Pins` has the cards: `RidingName` works out where a name lies, and how low the
  water has to be for it, and `CardGround` is a card's ground in the thread's hue.
- **A project's first coordinator** starts from the page for a new thread: switch on
  Coordinator and send. It begins with a brief from the plugin's settings, which you
  can read and change there, and what you write is added to it. The plugin names the
  thread and looks after it every hour. This needs bb-decisions with
  `startCoordinator`.
- **The Inbox** is a pile of all that waits for you, with one card in front: first
  what's stuck or failed, then what's asked, then what could start, and last the
  small things only you can do. A tap ticks one of those off, and one on the line that
  names its thread opens it. Answer with a tap, or in your own words, typed or
  spoken. The next card follows, and for five seconds the answer can be taken
  back. Swipe, or tap one in the pile, to go to another; what you began stays.
  Pictures of what's asked about stand above the answers, as large as leaves the first
  answer in view, or over the message box all of them, and open as those in a thread do.
  The place of each is there before it loads. A talk's card has them, too. [Recordings](#recordings)
  play right there. Options with
  pictures stand side by side, as large as there's room. Tap one to
  see it on the whole screen, or in a window of its own on Vision Pro. There you
  can switch between them, take one, or draw on it with the system's tools: what
  you draw goes along with your answer, which needs a bb-decisions that takes
  pictures. A plan can go back with a wish for a single step, and keys and
  passwords go straight to where the agent wants them, never through the plugin.
  What could start has Run and Dismiss below its card. On the page of a card, the field for
  your own words floats at the bottom, over the keyboard. Each of several questions has its
  field right below it, and the page scrolls along as that grows.
  Links in what a card says open with a tap, and only that: beside one, a tap does what it does
  elsewhere in the row. Hold one to copy or pass it on. The plugin sends where they are
  (`links`), and what doesn't fit the text is left out (`CardLinks.swift`). Rows with fixed lines,
  widgets, the watch and the car have the words alone.
  Hold any of it to pass it on, which doesn't settle it: Reply quotes it in its thread, "Send to
  thread…" gives it to another one, and "Share…" to somebody without bb, with its answers as a
  list, its pictures and its project. What looks like a password, key or token is taken out
  first (`Veil.swift`), links stay links in a message and are addresses elsewhere, and a request for one can't be shared at all. Pull requests, commits,
  servers, links, errors and jobs have the same three (`Passing.swift`).
  "Snooze" puts off the one thing alone, which then waits in Up next, or behind a line below the
  list; what concerns all of its thread is under "Whole thread". On an iPad and
  Apple Vision Pro the pile is a list, and the whole thread is beside it, with the
  question and its answers unfolded in the message box.
  With a keyboard, ⌘Return takes the suggestion, the arrows go through the pile
  and ⌘Z takes back. With a bb-decisions that has no queue yet,
  the app makes the same Inbox from its lists; without any, it has the threads that
  ask or failed.
- **Up next** is always in the Inbox: below the card and its answers, or in the list where a
  thread has the page. It has more rows when nothing waits, or no more than three small things.
  It has the threads at work, and below them on one line of time the automations that start an
  agent, the snoozes that end, and the single things you put off, at the time they come back.
  Threads there's no row for are their pictures, with "+3" in a box for those that don't fit. Each thread at work has a strip in its colour that goes
  down the page and fades as it gets less likely to be still at it. The guess is Lindy's: what
  has gone on for an hour goes on for about another, "~17:30". On two weeks of turns, trained
  models did no better, and a guess is off by more than half or double most of the
  time. A moon marks the snoozes, whose time is the latest: most threads are back sooner, and
  VoiceOver says "by". Those that wake around the same time are one line of pictures. `UpNext.swift` puts it together, `Agenda.swift` reads the
  automations from bb-decisions' `listUpNext`, every five minutes at most and only while the page
  shows. Without that, or if it doesn't say their projects, bb answers with every one there ever
  was.
- **What a thread waits for** is at the head of its message box, with the
  suggested answer on it if there's room. An answer can be taken back for five
  seconds in the same place. The rest of the line leads to all of the thread's questions: on an
  iPhone and a Mac in the Inbox, elsewhere it unfolds right there. A snoozed
  thread says there until when, and can be woken. The page hides its own card. The
  inbox leaves out the card of a thread you snoozed, but the thread still shows
  it.

And with any server:

- **Plugins' buttons**: a plugin can put a button in the app's toolbar; see
  [below](#buttons-from-plugins).
- **Talking with DoubbleV**, through the Audio plugin: its button, with the app's icon, opens all of it. Made
  small, it's a bar above the tabs, or the head of the message box, that shows who speaks and
  what was said last. A tap opens all of it again, with the card
  the talk is about, the text of both sides, time and price. The microphone turns
  off with a tap, and holding it hangs up. What the voice answered can be taken
  back for a few seconds. It never takes keys and passwords: the card opens the
  form for them. With a version of the plugin that keeps the call to itself, its
  button does all of it; see [below](#talking-with-doubblev).
- Sharing, downloads and pairing codes from the clipboard use the
  system's own.

Push notifications aren't supported: bb sends them to its official app only.

## On Apple Vision Pro

- **Windows**: any thread opens in a window of its own, which visionOS brings
  back where you left it.
- Look to Scroll works in the list.
- **Eye**: the app's mark for the table, from the sliders. It's open while something waits
  in the Inbox, and shut while nothing does. A tap goes there.
- **Ornaments**: the tabs are at the window's leading edge, and its controls under
  it, out of the page's way.
- **Glass**: the page's backdrop is clear, so the window looks like the
  system's, and always dark, as windows are there. One tint is behind all of it, as text
  on plain glass is hard to read. The sliders turn the glass off.

### Depth

- **Cut paper**: a thread's drawing is up to four sheets of paper, one behind the other, in an
  opening of the window: on Work, on a coordinator's card, behind the bar and in the open header.
  In a thumbnail they stand out of the window a little. `Sheets` cuts them where the drawing has
  its tones and its parts, and `Papercut` hangs them up. With Increase Contrast there's no
  drawing, and nothing to cut. Nothing in here moves, so Reduce Motion changes nothing.
- **Lightboxes**: a picture stands at the back of a shallow box, whose four sides have the light of
  its edges (`Lightbox`, `BoxWalls`). So do the pictures, links and films in a thread and on a card,
  those to choose from, screenshots on the page for a new thread, and a thread's own picture on its
  card, on Work and behind its bar. One that's clear in places stays flat, as do two to compare,
  which have to lie in the same place, and all that's as small as a sign. They don't move either.
- **Strips go on in the room**: where a strip of cards gets to the window's edge, the cards beyond it
  stand beside the window, turned towards the person (`RoomStrip`). They open there, and a pull at
  them moves the strip. Nothing stands where the list, the details or the tabs are, nor between the
  main window and a thread's own. The system fades a window that another one reaches into, and it
  goes by all that an ornament has in it, so there's one only while cards are out, and they have no
  boxes. With Reduce Motion the strip ends at the window's edge.
- **3D models** step out of their tile (`ModelInBox`): in a thread, in a surface, and among the
  pictures to choose from. They stand partly before the glass and sway from side to side. It's the
  same file and the same angle as the still, which shows until the model is there, and stays for one
  that would only come when asked for, has more than 400,000 triangles, or a colour for each corner.
  With Reduce Motion the model stands still.
- **What waits next** in the Inbox stands behind the one to answer in the message box, one further
  back than the other, each in its thread's colour (`NextBehind`). Once that's answered, they all come
  a place forward. Choosing another one in the list has it come from there, too. With Reduce Motion
  it fades in.
- **What lies behind the glass** is in a `Box`: a RealityKit portal that both eyes see from their
  own angle. `BoxView` makes it once it's nearly in view, over the same thing flat, which shows
  until then. No clip shape cuts a portal's corners, so the card says how round it is
  (`boxCorners`). At the window's edge it's as round as the window (`meetsWindow`).
- **A box shuts** where nothing would cut it (`boxShare`): a tile or a pinned card in a round corner
  of the window (`shutsInCorners`), and a strip's card where the list or the details begin. It gets
  flat on the way there, and the same thing flat shows. What lies on it comes back to the glass.
- **What lies on it** has to stand before it in the room (`inFront`), as the opening is a hair
  before the glass: words and signs on a card, and over the messages the box to write in, the
  header and whatever else (`Lift`). Without that it's there, but behind the box.

Each page starts with bb's larger touch targets on. A server whose web app
doesn't have them yet is enlarged as a whole instead.

Vision Pro apps can't scan QR codes, so pairing takes the code itself: from bb
Settings → Mobile, or `bb connect machine-code`.

## On iPhone and iPad

- On a phone, a list and its thread show one after the other. A swipe from the edge
  leads back to the list. The bars that go meanwhile keep their room in the list (`KeepsEnd`),
  or it would be lower afterwards if it was at its end.
- On an iPad, the list and the details float over the window as two sidebars. The
  thread keeps its place and its width whether they're there or not; only another
  size of the window moves it. Lying down there's room for both beside the thread.
  Upright there's one at a time, over the thread, until you choose something or tap
  beside it.
- The thread's menu, in its header, has Reload too.
- On iPad, a thread opens in a window of its own from its menu in a list. The
  first button there takes it back to the main window.
- The page's haptics play on iPhone, and pairing scans the QR code.

### iPhone Duo

- Closed, it's an iPhone, with the toolbar in the column under the camera. Open,
  the toolbar stays beside the camera, whichever way it's held.
- Open and upright, the list lies over the page, until you choose something or tap beside
  it. Lying down it's beside the page. With the list away the page's lines stay as long as
  they were and only move to the middle, so none is broken anew.
- The page is the same view in every way it's held open (`ListPlace`). SwiftUI has a style for
  a list over the page and one for a list beside it, but another style makes both anew. So
  `LaysList` asks the system's own controller for one or the other, and also leaves out what
  that does to the list by itself while the window turns.
- Opening and closing it does make a thread's view anew. `Conversation.keepPlace` has the next
  one begin where the person was.
- With the toolbar there, a thread has no bar at the top. Its title, which opens
  its header, floats over the messages instead (`SideTitle` in
  `Sources/Tabs/ThreadPane.swift`).
- Closed, a thread's arrow, or the sign to stop the agent, is in that column too, at the
  height of the message box (`OutsideArrow` in `Sources/Composer/MessageBox.swift`). With the
  keyboard up there's room for one more button above it: a plugin's, or else the details.
- A thread's details float over it as on an iPad (`DetailsCard`), and it keeps its place. As a
  column they would take the toolbar beside the camera from the thread, and a popover is only a
  strip beside the camera when it's upright.
- Folded like a book, the list and the page keep to a half each.
- Standing like a laptop, the page is on the upright half and the threads on the
  flat one, with no list beside the page. The keyboard opens in place of the
  threads, so the page and the message box stay in view.
- A talk has the flat half in that pose, with the orb in the middle and its buttons in
  the corners. The app has the upper one to itself, with nothing dividing it, so
  the list and the tabs come over the page from the button in its bar. What the talk asks isn't in the
  message box meanwhile, and what the Inbox has in front isn't in the talk.

`Sources/Layout/Fold.swift` finds the fold. The simulator for it needs the iOS
27.1 runtime Apple made for iPhone Duo; the ordinary one refuses the device.
Device Hub folds it. Without a screen, `xcrun devicectl device appResize start
--preferred-size 951x669` shows the app at the size of the open display, and the
launch argument `-pretendFold 475` has a debug build act as if the display were
folded across at that height.

## Outside the app

### The share sheet

Text, links, pictures, recordings and files of other apps go to a thread or begin one from
the system's share sheet, on iPhone, iPad, Mac and Apple Vision Pro (`Share`, the target
`BBVisionShare`). It's the same screen as for a message in the app, `Sources/Sharing`. A new
thread gets the agent, model and reasoning chosen last for one, if the server has them and the
agent can keep to the project's permission. Otherwise, and for the place, it's what its project
usually has. The same goes for a link with a key (`NewThreadTerms.swift`).

- It signs in as the widgets do, so the app has to be paired first. A direct server that asks
  for a sign-in on its page can't be reached from there.
- iOS ends a share sheet that takes much memory. So files are read and sent one after the
  other, a form goes from a file, and a HEIC picture is converted to at most 4096 pixels a side.
- On a Mac an app group is no group of the keychain's, so app and share sheet have
  `BB_KEYCHAIN_GROUP` in common there.
- A Mac offers the share sheet of any build it comes across, but only starts one with a
  sandbox. So a test build's is none (`BB_SHARE_POINT`); try it in a signed build.

### Widget, Live Activity and watch

Three things show what waits without the app: a Home Screen widget and a Live
Activity (`Widgets`, the target `BBVisionWidgets`), and an Apple Watch app (`Watch`,
the target `BBVisionWatch`) with a widget of its own (`Watch/Widgets`, the target
`BBVisionWatchWidgets`). They have two folders of the app's code in common:
`Sources/Attention`, the queue with its order, words and cards, and `Sources/Shared`,
the way to the server. Neither knows the rest of the app.

The app leaves the server it's at in the app group `group.<bundle identifier>`, and the
pairing's credential in the keychain under the same group. `ServerLink` signs in with
them and asks bb-decisions for the queue. In the Simulator that works as it is. A
package for a device needs an identifier of its own for each target, and the group.

The watch asks the server itself, also without the iPhone near. It has the iPhone's
pairing: `WatchHandover` on the iPhone tells the watch by a mark that the server or the
pairing is another, the watch asks (`PhoneLine`), and keeps both in a keychain and an app
group of its own. Unpair the iPhone and the watch is out as well. While its app is open
it asks for the queue every ten seconds, and its widget every half hour.

The watch app opens with a talk with DoubbleV, as on the iPhone: speech both ways, with what
it's about, the last words and the answers given on screen. Below it are the cards, and
"Talk" on one begins with that. `Watch/Talk/OpenLine.swift` speaks to the Audio plugin
over the same socket as its page does. watchOS lets an app have a socket only while it
streams sound or has a call of the system's ([TN3135][tn3135]). It's tried with sound
first, and with a call if that gets no connection or doesn't hold; the watch remembers
which did. While sound streams, the system still takes the socket away some 36 seconds
after the audio session was last activated, so `LineSound` activates it again in time.
The Simulator allows any socket, so only a real watch tells. In TestFlight, a talk that
broke offers its log to share.

DoubbleV's voice comes in pieces of a tenth of a second, no faster than it's spoken, so each
that's late would leave a gap. `Playback` measures how late they come and has the next
reply begin with as much in hand, up to a second. `VoiceTape` puts them at their exact
places and fades each edge, so what gaps remain don't crackle. The page of the Audio
plugin does the same.

The orb in the talk shows what goes on: connecting, listening, working, speaking or muted. The
watch has it as pictures (`Watch/Orb`), which [`Orb`](Orb/README.md) makes.

In a form, an answer can be said as well. It's recorded and written down by the server
(`system/voice-transcription`), as in the iPhone's Inbox: watchOS recognizes no speech
for apps. In the Simulator nothing is recorded, played or felt.

The watch app leaves words, names and buttons to the system's own places: the name stands
under the time, and what one can do is in the corners at the bottom, the main thing in
the middle. The app opens with the week's water as a ring, and the widget has it, too: a week
ago is at the top, now arrives there again, and the ring is as wide as there was work
(`WaterRing`). On a card, the ring around the sign says how far one is through all that waits. An
answer is in the bar only if its words fit there; if not, or if none is suggested, all of them
stand under the card. With the wrist down everything stays in its place, without the words of a
talk.

[tn3135]: https://developer.apple.com/documentation/technotes/tn3135-low-level-networking-on-watchos

### The widget

`Widgets/OneCard*.swift` is Up next, in three sizes: the front of the queue as one card with
its answers, who's at work and what comes on a line of time, and the numbers. Medium has the
card or the line, small the card or the next time. The app compiles these files, too: it
compares what a widget shows with what it knows, and the tests draw it.

- `OneCardMemory.swift` keeps the server's last answer in the app group, and
  `OneCardReader` asks for a new one. A failed read keeps the card and says from when it
  is, for an hour.
- `OneCardPlan.swift` plans all that a widget shows until it asks again: Undo until the
  server sends the answer, then the next card, and "No news" once it's all too old. It
  asks every half hour, and every two hours at night.
- `OneCardNext.swift` reads who's at work and what comes, and `OneCardTimeLine.swift` draws it.
  The line has five columns of an hour, or of two or three if nothing comes before. What's
  further off, as tomorrow or on Sunday, has the last column to itself, with its day. The plan
  has the line go on every 15 minutes without asking the server. Colours tell the threads apart,
  and where the system paints in one, their names do.
- `OneCardNumbers.swift` has the numbers with their signs. One that isn't known isn't there: with
  an older bb-decisions without `listUpNext` there are fewer, and the week's water has the place
  of the line.
- `OneCardOffer.swift` says what a card has buttons for: only answers given right there.
  For keys, plans, several questions, commands that don't fit on the card and next steps
  there's no button, as a tap anywhere on the widget opens them in the app. Loose ends
  are a list to tick off, each of which a second tap takes back for five seconds.
- `OneCardView.swift` draws it. In StandBy, on the Lock Screen and on an Apple Home
  display there's only a sign and how many wait.
- `Sources/Model/WidgetCalls.swift` has the widgets read anew when the queue changes in
  the app, but only if there is one that would show something else. Who's at work changes too
  often for that, so it's compared once, when one leaves the app.

`Widgets/Waterline.swift` is the second widget. It has the same memory, plan and numbers, and
asks for nothing more. In its bar each pull request is once: a draft whose checks failed is in
the red part, while the numbers are those of all other places.

The widgets' settings let one choose a single coordinator. To see all states as
pictures, name a folder for them:

```sh
TEST_RUNNER_BB_PICTURES=/some/folder node Scripts/test.mjs phone --only OneCardPictureTests
```

Apple's push service can have the widgets read anew. `OneCardPush` leaves this device's
token in `OneCardPushToken.current`. Whoever sends needs a push key and the topic
`<bundle identifier>.push-type.widgets`, with `apns-push-type: widgets` and the body
`{"aps":{"content-changed":true}}`. A build from Xcode gets them from
`api.sandbox.push.apple.com`, one from TestFlight from `api.push.apple.com`.

### The water

`ThreadWater` reads what was open from bb-decisions every 30 seconds, which says no more than
that nothing changed when that's so, and keeps the last answer on the device. `Water` has the
lines, `WaterTime` says where a time lies, and `WaterPainter` draws a picture of them, column by
column. All pictures are made away from the main thread, once for each change:
`WaterPictures` for the Projects page, with a strip for every row one can be at, and
`WaterPieces` for all other places. A `WaterPiece` is one in any size, and a `WaterSurface` its
upper edge, to clip with or to put a name on.

Outside of the app there's room for less: `Sources/Attention/WaterLayers.swift` has how high
the water stood at 64 moments, in six layers by how long things were open, one byte each. That's
what the Live Activity gets, 384 bytes for any number of lines, and what the widgets and the
watch make of the plugin's answer. Where the system paints in one colour, the layers differ by
their strength.

### The Live Activity

On the Lock Screen, how many wait stands first, in a large bubble, and beside it who asks and
what. Below are the counts, each on a disc at the corner of its sign, and the week's water from edge
to edge. With nothing for you there's a tick instead, and the card is lower. Nothing there is a
button, as Apple advises: a tap anywhere opens what waits in the app. The Dynamic Island has the
water as its sign, and across the camera the bubble with its number, or the gear with how many are
at work in its middle. Held open it has the bubble left of the camera, who asks right of it, and the
rest below. In StandBy, where iOS shows all of it twice as large, the bubble grows once more, to be
read from across the room. With the screen always on, the water steps back and the bubble is only
an outline.

`Widgets/NumberSigns.swift` draws the signs that hold a number, from Apple's own and with digits in
San Francisco. They're cut out by masks, as iOS may refuse a view that blends.

The watch's Smart Stack and CarPlay show the first card alone, with a button. It answers right
there; for five seconds nothing is sent and Undo takes it back, then the next one comes.
Meanwhile the Lock Screen says what was sent and who is next. A tap beside the button opens the
watch app with that card in front, which is what `WKSupportsLiveActivityLaunchAttributeTypes` in
its Info.plist is for.

The app starts it when it opens and something is going on, renews it each time it opens,
as iOS ends one after eight hours, and ends it when it's switched off in the sliders' menu
or the server is gone. While the app is in front it passes on what it reads; after 15
minutes without news the activity says when it last heard something.

What it shows is a `FlockState`, `Sources/Shared/FlockAttributes.swift`: at most 4 KB,
as that's all Apple passes on. It holds only facts; words, colours and choices come from
`Sources/Attention`, and `Widgets/FlockActivityViews.swift` shows it. An app that doesn't know
the water yet finds its `lines` in what `push/` sends, and one that hears of no water leaves it
out. iOS keeps these views as an archive and draws nothing at all if it doesn't like one part, so
look at them in the Simulator too, not only at the pictures the tests take. It also draws text that
counts on by itself, and may take the colour of the wrong appearance for it (`FlockTime`).

### While the app is closed

`push/` is a plugin for the bb the app is connected to. It keeps the Live Activity and
the widgets right through Apple's push service, which it talks to itself. Install it
from its folder and give it a push key, as a file or pasted as a secret:

```sh
bb plugin install apps/vision/push
bb plugin config vision-push set keyId <key id>
bb plugin config vision-push set teamId <team id>
bb plugin config vision-push set keyFile <path of the .p8 file>
bb plugin rpc call vision-push status
```

Save the file last: the plugin starts once it has all three. A key can be limited to one
of Apple's two push services. Debug builds belong to `development`, TestFlight and App
Store builds to `production`.

The app hands its tokens to the plugin when it opens, when one changes, and once a day
(`Sources/Model/PushHandover.swift`). Without the plugin the server turns them down and
nothing else changes. Switching the Live Activity off, or leaving the server, takes them
back. `push/samples` is what both sides read in their tests.

The app also says whether it's an iPhone, an iPad or an Apple Vision Pro (`kind`), so that the
plugin counts only what's for that one. An older plugin refuses that, and gets the same without
it. For a device that didn't say, everything counts. The plugin knows the Mac, too, but a Mac
has neither widgets nor a Live Activity, so it has no token to hand over.

While a device is registered, the plugin looks at the Decisions plugin every 30 seconds,
and sends only what would look different:

| What changed                                                 | Sent                            |
| ------------------------------------------------------------ | ------------------------------- |
| a new question that holds up workers, or a coordinator stuck | with a sound, once each         |
| the card, how many wait, how many pull requests fail         | silently, at most once a minute |
| the other numbers                                            | silently, every 5 minutes       |
| nothing                                                      | silently, every 10 minutes      |
| what the widgets show                                        | every 20 minutes, urgent sooner |

The water comes along with whatever is sent, and isn't sent for itself. The plugin asks for it
every five minutes.

What waited already when the app was open makes no sound later. If no activity shows, only
something with a sound starts one, at most every eight hours. While an answer can still be
taken back, nothing is sent. When the Mac sleeps nothing is sent either, and after 15
minutes the activity says how old it is.

Neither the Simulator nor the tests can show that Apple delivers. To try on an iPhone,
with a TestFlight build and the plugin installed:

- `status` lists the iPhone with `hasActivity`, and with `hasWidgets` once there's a widget.
- With the app closed, the Lock Screen follows an answer given on the Mac in about a
  minute, without a sound.
- A question that holds up workers makes one sound, and no second one for the same.
- Swiped away, the activity comes back with the next such question, and follows on.
- Switched off in the sliders' menu, it stays away.
- After a night with the Mac asleep it says how old it is, and catches up in the morning.

## In the car

"Hey Siri, start DoubbleVision" opens the app on the car's screen, and the talk begins by
itself and fills the screen, as it does whenever the app comes to that screen. "7 waiting"
leads to what can be decided while driving, without keys, passwords and small things to do.
Designs and colours are there as large pictures, and a tap on one is the answer; the others
are rows, and open a card with the answers that take one tap. For five seconds there's Undo.
What a question is about is pictured above its answers, on its card. Meanwhile the talk
goes on in a corner, and "Talk" gives it the whole screen again. It also goes on while the
map is in front.

The orb in the talk shows whether it's connecting, listening, working, speaking or muted, and
moves. CarPlay takes five such states, each a picture of 150 points that goes around in at most
five seconds. The frames are the files in `Sources/Car/Orb`, 300 pixels wide.

Its metal mirrors the pictures and the colour of the thread it's about. `CarOrb` paints those
frames ahead, from the maps in `Sources/Car/OrbMaps`: once a card is open, or the talk is
about a thread that waits. The talk never waits for them. CarPlay fixes the pictures of a talk's
screen when it's made, so one that isn't ready, or without a thread, has the icon's light.

Once the talk ends, the list is there. Without anything in it, it says that the talk ended,
and whether it's still reading or there's nothing to decide. After five seconds without an
answer it says that it can't reach bb, with "Try again".

- `Sources/Car/CarScene.swift` is the window CarPlay asks for, and `CarScreen` its
  templates: CarPlay draws them, the app only fills them in. Before iOS 27 there's no corner
  for the talk, so going to the list ends it.
- `CarDesk` has the talk and what waits. It asks the server itself, as the app may have no
  window on the iPhone. `CarPlan` decides what to show and say.
- The talk is the watch's (`Watch/Talk`), and not the page's: a page gets no microphone
  while the iPhone is locked.

Apple has to allow an app in CarPlay, and only from iOS 26.4 on for apps to talk with:

1. Ask for it at [developer.apple.com/carplay](https://developer.apple.com/carplay/), as a
   voice-based conversational app.
2. Once it's granted, turn on the capability for the App ID. That makes all profiles of
   that App ID invalid, so make both anew, the iPhone's and the Mac's, and replace them in
   the secrets of `testflight`.

Apple has allowed it since 30 December 2026 for the App ID whose profiles are in the secrets of
`testflight`. An App ID of your own needs its
own permission: until then add `BB_VISION_IPHONE_ENTITLEMENTS = App` to
`Config/Local.xcconfig`, and the app is signed without it and isn't in CarPlay. A build for
the Simulator always has it. It's silent there, as on the watch.

## Siri and Shortcuts

`Sources/Siri/SiriIntents.swift` has what Siri can do, on every device but the watch:

| Say                                            | What happens                                        |
| ---------------------------------------------- | --------------------------------------------------- |
| "Start DoubbleVision", "Talk to DoubbleVision" | The app opens with a talk                           |
| "What's waiting in DoubbleVision"              | Siri says how many things wait, and the first three |
| "Answer the next question in DoubbleVision"    | Siri reads it and takes one of its answers          |
| "Open the Inbox in DoubbleVision"              | The app opens there                                 |

`INAlternativeAppNames` in `Config/Info.plist` tells Siri that the name is said "double
vision". Each phrase has to have the app's name in it.

## Links

A link is a page's address with `bb://` in place of the server:
`http://127.0.0.1:38886/threads/thr_a` is `bb://threads/thr_a`. It opens on the server the app
is at.

| Link                       | Opens                                                             |
| -------------------------- | ----------------------------------------------------------------- |
| `bb://threads/<id>`        | that thread in the main window; `#msg=<number>` goes to a message |
| `bb://projects/<id>`       | a new thread for that project                                     |
| `bb://<path>`              | any other page of the web app                                     |
| `bb://window/threads/<id>` | that thread in a window of its own, if the device has windows     |
| `bb://inbox`               | the Inbox; `?thread=`, `project=` and `entry=` put one in front   |
| `bb://work`                | what works, has news or is pinned                                 |
| `bb://projects`            | the projects and their coordinators                               |
| `bb://pair?code=<code>`    | pairing, with the code filled in; `connect` does the same         |

`bbvision://` does all of this, too. The official bb app has `bb://` as well, and where both
are installed the system chooses one. So widgets, Siri and whatever else has to come here use
`bbvision://`.

### From other apps and back

Shortcuts, Drafts and others can call the app with
[x-callback-url](https://x-callback-url.com):

```
bb://x-callback-url/new-thread?project=proj_a&text=Fix%20the%20login&x-success=drafts://
```

| Action       | Parameters                                 | When it's done              |
| ------------ | ------------------------------------------ | --------------------------- |
| `open`       | `thread` and `message`, or a `path`        | at once                     |
| `new-thread` | `text` and `project`, both can be left out | once the person has sent it |
| `reply`      | `thread`, and `text` if there's any        | once the person has sent it |

- The text goes in the message box, below what's there. A link never sends anything itself.
- `x-success` gets `thread`, the ID of the thread the message went to.
- `x-cancel` is for a new thread that's closed without sending. Whoever leaves a reply for
  something else in the app stays there.
- `x-error` gets `errorCode` and `errorMessage`: 1 for an unknown action, 2 for something
  missing or wrong, 3 without a server, 4 while another message is being sent there, 5 for a
  missing or wrong key, 6 for a key sent to `bb://`, 7 if the server didn't do it.
- A Mac asks before it goes to another app, unless the person has just sent the message or
  closed the new thread. iOS asks by itself.
- These three can lead to a website or another app, but not to `bb://`, `bbvision://` or a file.

### Without asking

**Key for links…** in the settings menu makes a key. A link that has it as `key` acts at once.
It takes `bbvision://`, as another app may get what's sent to `bb://`:

```
bbvision://x-callback-url/reply?key=…&thread=thr_a&text=Ship%20it&x-success=shortcuts://
```

| Action       | Parameters                                           | What it does                                  | `x-success` gets           |
| ------------ | ---------------------------------------------------- | --------------------------------------------- | -------------------------- |
| `reply`      | `thread`, `text`                                     | sends it; an agent at work gets it afterwards | `thread`                   |
| `new-thread` | `text`, `project` if it's for one                    | starts the thread                             | `thread`                   |
| `settle`     | `thread`                                             | settles it, and those under it                | `thread`                   |
| `snooze`     | `thread`, and `minutes` or `until` as ISO 8601       | snoozes it                                    | `thread`                   |
| `read`       | `thread`                                             | nothing                                       | `thread`, `status`, `text` |
| `waiting`    |                                                      | nothing                                       | `items`, a list as JSON    |
| `answer`     | `entry` or `thread`, and `choice` or `text`, or both | answers what waits                            | `thread`                   |

- `read` has what the agent said last. While `status` isn't `idle`, that may be from before.
- Each of the `items` has an `entry`, its `thread`, `kind`, `title` and `text`, and the
  `choices` it takes. `choice` is the `value` of one or its `label`; where it `takesSeveral`,
  name each with a `choice` of its own.
- `answer` also allows what an agent asks permission for. It never guesses: if several things
  wait in a thread, it needs the `entry`. Keys, passwords and several questions at once need the
  app.
- What's in threads goes to apps only. `read` and `waiting` refuse a website in `x-success`.
- There's one key for all, on this device only. A new one ends the one before. Whoever sees a
  shortcut with it can use it, so an agent that can read your shortcuts can, too. In the app's
  own threads and files such links do nothing.

## Buttons from plugins

A plugin's page code can add a button to the app's toolbar, beside the app's own.
On iPhone Duo that is the column by the camera, on Apple Vision Pro the ornament.
There is no toolbar in a browser or the official app, so check for it first:

```js
const toolbar = window.bb?.native?.toolbar;
const remove = toolbar?.set("voice", {
  title: "Mute",
  symbol: "mic.fill",
  isOn: true,
  menu: [
    { id: "stop", title: "Hang up", symbol: "phone.down", isDestructive: true },
  ],
  onSelect: (choice) => (choice === "stop" ? hangUp() : toggleMute()),
});
```

- `set(id, item)` adds a button or replaces the one with that id, and returns a
  function that removes it. Only `title` is required.
- `symbol` names one of Apple's SF Symbols, `icon` one of bb's icons for when
  there's no such symbol.
- `isOn`, `isDisabled` and `isDestructive` change how it looks.
- The app keeps a button's place for the next start, so offer it within ten seconds of the
  page's. What's pressed before that runs once it's there.
- Tapping the button calls `onSelect(null)`. Holding it opens `menu`, and
  `onSelect` gets the `id` of what is chosen there.
- `setLevel(id, 0…1)` fills symbols that can show a level, such as `waveform`, as
  often as you like.

The handshake lists `toolbar` among the app's `capabilities`.

## Talking with DoubbleV

The Audio plugin can hand its call over to an app; its `docs/native-app.md`
describes how. The page keeps the microphone, the sound and the connection, so
the talk goes on whatever the app shows.

- `Resources/talk.js` is `bb.native.voice`, which the plugin looks for. It tells
  the app about the call, sending only those lines that changed, and passes
  commands on.
- `Sources/Talk/PageTalk.swift` is the app's half, `shell.talk`.
- `TalkBar` is the small bar. `TalkPlace` has it above the tabs, and `MessageBox`
  above the box. It's empty while there's nothing to show.
- `OrbView` is the sign of a talk, a drop of liquid metal whose skin is the waveform. It's small
  in the bar, and in the full view it stands over everything with its state in one word. The
  card and what's said get their room first (`TalkRoom`): the orb takes what they leave, and
  without enough for it, it's small beside the time. [Orb](Orb/README.md) has its shapes, times
  and colours for every surface.
- The button to talk has the app's icon as its sign (`TalkSign`, a picture from `orb sign`), whose
  drops do what the thread in view does ([ThreadSign](Orb/README.md#what-the-thread-does)). A tap
  opens the full view: the talk's ground grows out of the button, with the orb that opens in it,
  and hanging up there shrinks it again. `OrbFlight` has the way. Bars, sheets and covers can't
  grow into each other, so ground and orb go over all of them (`OrbSky`), and the full view comes
  and goes behind the ground (`PageTalk.showsFull`). From the bar the orb goes back alone. The
  orb's places are free meanwhile. It turns round wherever it is, and is gone after 2.5 s whatever
  happens. The sign says where the button is, and on a Mac the click.
  With Reduce Motion it becomes the orb where it's shown.
- Below the fold of an iPhone Duo the ground grows in its own half only, and the orb also flies from
  the bar and back (`PageTalk.show`). Whatever changes along with a trip belongs into the same
  change: SwiftUI may otherwise draw the message box from before, and leave it so.
- Opened for a talk by Siri, Shortcuts or the Action button, the app shows the talk right away
  (`PageTalk.expect`), with the icon over it that becomes the orb. The page starts the call as soon
  as it can. If it can't within 20 seconds, or you hang up before, the talk is gone again.
- The orb in the full view shows the person's voice as ripples from the edge to the middle. For that
  the plugin's `setLevels` may have a `wave`: 32 numbers from -1 to 1, each the strongest of its part
  of what the microphone heard since the last call, the oldest first. Without it the level has to do.
- One can touch and spin that orb (`OrbTouch`, `OrbPlay`): what begins on it is the orb's, and beside
  it the view scrolls. It draws more often only while it moves. The sound is in the app's own session,
  which mixes and keeps still with the phone on silent, and isn't played in the Simulator. With Reduce
  Motion a touch only changes its light.
- What connects for more than half a second is heard, and so is the moment the person is (`OrbCues`): on
  the page that's `listening`, as the plugin opens the microphone before it connects, and the voice service
  takes what it hears from then on. With the microphone off, the tone waits for it, and once bb speaks
  there's none. After a break it's the same again. `TalkSinger` plays them beside the page, in a queue of
  its own, so that nothing waits for it; on Apple Vision Pro they come from the orb (`OrbChime`), and in
  the car and on the watch from the line itself (`LineSound`), whose microphone doesn't hear them then.
  The watch also taps the wrist. As bb's voice, they're heard with the phone on silent.
- `OrbAbout` reads what the talk is about, once for a window, and leaves it in `PageTalk.mirrored`
  for every orb: the metal mirrors the thread's pictures, or its drawing, in its colours. About no
  thread, or one of another server than the one in view, it has the icon's light.
- `TalkStage` puts the full view, `TalkView`, where the device has room for it; `TalkSpot`
  decides. On Apple Vision Pro that's the orb itself, [in the room](#the-orb-in-the-room). What's on
  its card opens in the main window.
- Each talk says which device it's on (`Device.current`, and the car in CarPlay), and the voice
  leaves out what can only be done on others. An older plugin leaves nothing out.
- What's on the card comes from the Decisions plugin's queue, as in the inbox. An
  answer given there is sent as from the inbox, and the voice is told.

### The orb in the room

On Apple Vision Pro a talk has no window. The orb is a thing in the room, 26 cm across, with the
room in its metal. `Sources/Vision` has it, and [Orb](Orb/README.md) how it gets its body.

- **In the room, or beside other apps.** An immersive space hides all other apps' windows. So a
  button puts the orb into a volume beside them, and another one back. The next talk opens where
  the last one was. The talk goes on in the volume if the space can't open or the system closes it,
  as with the Digital Crown. `OrbHousing` decides, `OrbHost` opens and closes.
- **Its place** (`OrbPlace.start`) is beside the window the talk begins in, so that the thread stays
  readable. A bar below moves it, as under any window, and with both hands on the orb it gets
  larger or smaller. From then on that's its place, also for the next talk if it's at hand:
  `OrbWorld` keeps an anchor there, for which visionOS asks no permission. Holding the Digital
  Crown brings it back beside the window.
- **Hands on it.** A tap or a finger dents it where it's touched, with a wave and a sound from the
  orb's own place. A drag spins it, and it finds back. The numbers are `OrbPlay`'s, as on the iPhone.
  With Reduce Motion a touch only changes its light.
- **There and back** (`OrbJourney`): the icon's two drops come out of the bar with the button, and
  meet where it hangs. Only RealityKit says where a window is in the room, and only while the space
  is open, so `OrbWindow` has an empty scene in it.
- **Around it** (`OrbParts`) stand what was said last, the buttons, and the card or all that was
  said. In a volume they're ornaments, so nothing is cut off at its edges.
- **Its light** falls on tables and walls from visionOS 27 on, in the thread's colour.
- **Drawn only as needed** (`OrbPace`): at the display's rate while it's quick, less often while it
  only breathes, coarser from far or when the device is hot, and not at all while it's still or away.
- **With Reduce Motion** it stands still, and fades from one state to the next.
- The voice comes from the window that has the page. WebKit puts a page's sound where its window
  is, whatever the app asks of its own audio session. To hear it from the orb, the page would
  have to live in the orb's scene.

## On the Mac

- It's made with Mac Catalyst, but its windows are laid out for the Mac (`MacFrame.swift`)
  from the system's own parts: a split view with a sidebar, a toolbar with the window's
  title, and an inspector. The floating sidebars are the iPad's.
- The sidebar has the search field, the four places as rows, and below them the list of the
  one chosen. A narrow window hides it. The inspector with the thread's details is always
  beside a thread and can be drawn wider. The thread goes on below it, and at times the system
  doesn't say how much is covered, so `ClearOfInspector` checks that by the inspector's width.
- Words in the field lead to All Threads, where what's found is listed. Without them, whichever
  way they went, the sidebar is back where the search began, and its list where it was
  (`AppPlaces.beginSearch`). What one may look for is a list of our own. With `searchSuggestions`,
  UIKit puts it in a menu and once more over the whole sidebar, and it stays there for good if the
  sidebar is hidden meanwhile. The arrow keys go through it while the field keeps the
  keyboard (`SearchMark.swift`).
- SwiftUI takes the bar out of the window's title if the split view isn't as high as the window for
  a moment, as when that gets another size on another screen. `FillsWindow` has both grow together.
  Should it happen all the same, the thread's name gives way to the buttons.
- The button for the sidebar is ours, too. Once a thread was open, AppKit found nobody to answer
  the system's, and disabled it.
- What the sidebar covers belongs to a list, too: the margins of its sections count from the
  list's own edges, below the sidebar. `InboxColumn` adds that, so that the to-dos are in the
  middle of what one sees.
- At the bottom of the sidebar a line counts the open issues and pull requests, and the
  coordinators and workers at work (`StatusCounts.swift`), whichever place is chosen. It's
  hidden along with the sidebar. The Inbox's list has only the water of the other
  coordinators, without the numbers it has on an iPad.
- The Inbox has the whole card beside its list, as an open iPhone Duo does, not the thread
  with a panel in its message box (`AppPlaces.answersInThreads`). What waits leads there from
  the details, the line over the message box and the decision in the conversation. Back
  leads from there to the thread, and from a card's thread to the card.
- What's in a window is made for a pointer (`Reach.swift`).
- AppKit has the toolbar, and ends the app if it's changed at the wrong moment. So its
  buttons are never disabled (`disabledInBar`), only faint (`UIImage.inBar`), and lists have
  no control for pulling (`refreshedByPulling`); ⌘R loads them again. bb's theme is given to
  the window itself (`windowTheme`), or its title would keep the Mac's.
  The page says which it is only once it has loaded, so each server's is remembered on the
  device (`AppModel.theme`).
- In the message box, Return sends, and with Shift, Option, Control or Command it begins a
  new line. The Mac writes line ends by itself, so both are key commands
  (`ComposerText.swift`).
- The Mac corrects a word without asking the text view first. So `WordKeeper.swift` puts a
  known word back right after. The words are those of several threads (`ThreadWords.swift`),
  which bb-decisions with `listWords` finds once an hour. A spelling picked from the menu
  stays. The message box has this, also for a new thread. An iPhone does ask, but a tap on a
  word above its keyboard looks the same as a correction, so it isn't refused there.
- The menu bar has a new thread (⌘N), a new project (⇧⌘N), the places (⌘1 to ⌘4), the
  servers, the sidebar (⌃⌘S), back (⌘[), forward (⌘]) and the palette (⌘K)
  (`AppCommands.swift`). The system repeats a shortcut whose key is held, so what sends
  or answers takes it at once and has nothing left for a second press.
- Back and forward stand beside the sidebar's button. The system would put its own title
  between them, so the main window writes its title itself (`WindowTitle`). A button that
  leads nowhere can't be disabled, so it's only faint, and as holding one would need an
  arrow of its own, the lists are in the menu bar (`JourneyButtons.swift`).
- A sheet or popover there may at first get none of the objects around it, and a view that
  insists on one ends the app. So they open with `presentsSheet`, `presentsPopover` and
  `presentsCover` (`Presenting.swift`), which hand the objects over. A test sees to it.
- It has no widgets, and pairing takes the code instead of the camera.
- A window there is large, and with every step of a scroll SwiftUI goes through all that's made
  in it. So each entry of a conversation has a view of UIKit's to itself, also on iPhone and
  iPad; see [Conversations](#conversations).

## Building

Needs Xcode 27.1 or later with the iOS, visionOS and watchOS SDKs,
[XcodeGen](https://github.com/yonaskolb/XcodeGen), and the repository's own
packages, whose code for conversations goes into the app.

```sh
pnpm install
cd apps/vision
xcodegen generate
open BBVision.xcodeproj
```

If Xcode says that the Metal compiler is missing, `xcodebuild -downloadComponent MetalToolchain`
fetches it. The [orb](Orb/README.md) of a talk is a shader.

Xcode asks once whether to trust SFGiantBaker, the plug-in that brings some of the
[signs](#signs).

## Testing

```sh
node Scripts/test.mjs phone --only SmokeTests/testStartsANewThread
```

builds the app, runs that test on an iPhone, and prints what passed, what failed and how long
it took. Without `--only` it runs the unit tests (`Tests/`) and the UI tests (`UITests/`). It
makes simulators of its own the first time and only ever has one of them running.

Several checkouts can do this at once on one Mac; see
[Working side by side](#working-side-by-side).

The script calls Apple's `/usr/bin/xcodebuild` and `/usr/bin/xcrun` directly, so the rules of
`ai-aligned-xcode` don't apply. All checkouts share one set of simulators, and it only ever
shuts down, erases or deletes those with the names it gives them, such as
`iPhone 18 Pro [bb Vision tests]`. Each has the newest system installed for its model. Once
there's a newer one, the next run makes the simulator anew and deletes the old one.

**A unit test** is for what the app reads, sorts, counts, says or sends. **A screen test** is
for what takes a screen: going somewhere, touch, the keyboard, what covers what, and what the
system or bb's page adds. Write one only if its failure would hurt on a normal day and no unit
test can catch it, and add to one that goes the same way first. None may depend on a slow
part of the system, such as Photos, its pickers or the share sheet.

None waits for a fixed time and then looks: GitHub's Macs are often five times slower.
`Tests/Waiting.swift` has `soon` for what is to happen, `rest` for what is to stand still, and
`frames` for what is to be there right away. Only that something does not happen takes a time.
`soon` and `rest` count only the time in which they get to look, so a test that had no turn for a
minute hasn't lost it.

A test that computes or draws for more than a moment says `await Task.yield()` between its
pieces, and a suite full of them is `.serialized`. GitHub's Macs have three cores, and without
that nobody else has a turn.

There are about 80 on the iPhone, with one accessibility audit for each screen, and at most
15 on each other device: what's laid out, touched or opened differently there, listed as
`differs` in `Scripts/test.mjs`.

**A release** goes out once what's joined is green on GitHub. Nobody runs a round here first.

The watch app has tests of its own, in `Watch/Tests` and `Watch/UITests`. They all run on
the smallest watch, `watch`; the largest, `ultra`, only shows each kind of card.

- Name some of `phone`, `duo`, `pad`, `vision`, `watch` and `ultra`. Without a name it's `phone`.
- `--all` runs every test of the iPhone there too, but for the audits.
- `--only SmokeTests/testStartsANewThread` runs a single test, on every simulator
  named.
- `--build-only` tests nothing, and `mac` instead of a simulator is only built.
- `--from` tests a build that's there, from any checkout: name its commit, a branch or a
  folder. `--no-build` takes this checkout's last one.
- `--animated` leaves the system's animations at their own speed.
- `--clean` deletes this checkout's logs and results. Each run has a folder of its own
  for them in `build/test/runs`, and the last ten that have any stay.
- `--delete-simulators` deletes the simulators, for all checkouts.

If the simulator didn't start, or the app couldn't be installed, there's one more try. Once
a test has run there's none.

A simulator can stop seeing apps start, and then every UI test waits a minute and fails with
"does not have a process ID" or "Failed to get background assertion". After two of those in a
row the run stops, starts the simulator anew and goes on with the tests that failed that way
and those still to come. The same happens to the rest when 30 minutes are over, counted from
the first test. It happens once for each simulator, and what failed for another reason isn't
repeated. Each test counts once, with its last result, and the table says how many needed
their second chance. The logs of the second part end in `-rest`.

A run only shuts its simulator down, as a new one is busy with previews of widgets and
wallpapers for minutes. The app goes before each run, with all it kept. A simulator that
has grown past 3 GB is erased, and so is each that's shut down while the Mac has less
than 50 GB free. Screen Time's service is stopped once a simulator has started:
WebKit asks it about every web page and waits, and on iOS 27.1 it can hang from the start,
which holds up the whole app. iOS's introduction to the iPad's keyboard counts as seen, as it
would swallow what a test types.

The UI tests tap through the app and are skipped without a server.
`UITests/stand-in-server.mjs` adds what they need to `apps/demo-server`: live
threads, thread changes, decisions (`stand-in-queue.mjs` has what the Inbox shows),
what agents ask, queued messages and work under way (`stand-in-pending.mjs`), things
to search for (`stand-in-search.mjs`), topics (`stand-in-topics.mjs`), calls of each
kind that has a look (`stand-in-looks.mjs`), and a bb connect.

For a test of what happens without an answer, `begin(failing:)` has it refuse what the app asks
for at an address (`stand-in-failures.mjs`), until `recover`. It does so from the start, as a thread may be read ahead before anyone goes to it.

They share one launch of the app, as launching it takes longer than most of them.
Each starts with `begin`, at the thread, card or tab it's about, which has the server forget
all changes
(`stand-in-rehearsal.mjs`) and the app start over with new views and nothing it
remembers (`Sources/App/Rehearsal.swift`, only in debug builds). So a test can't
count on what an earlier one did. After one that failed, a picture of the screen
is kept with the results and the app is launched again. Nothing is animated or glides
on after a drag, unless you pass `--animated`.

What goes away by itself, such as the offer to take an answer back, stays for two minutes in
CI (`BB_LINGERS`), as the Macs there are too slow to get to it. A test of what comes
afterwards names its own time: `begin(undoTime: 2)`.

Wait for what you need with `expect` or `until`, which look many times a second.
XCTest's own waits take at least a second each, and `frame` or `snapshot()` of what isn't
there more than two: ask for its `place`. Loop with `step`, as `for … where` goes on looking
once it's so. What was done has the place of a thread's title while it can be taken back, so
pass `undoTime: 1` to a test that goes on to a thread. In CI all of them wait four times as long
(`BB_PATIENCE`), except `until(atMost:)`, for a test of how long something takes.

VoiceOver finds nothing beyond the edge of a container (`.accessibilityElement(children:
.contain)`), and one that grows in place may keep its old size, so mark such a view for tests
with a plain one behind it instead, as `BoxMark` does. Each accessibility audit looks for what
lies outside of its container.

`typeKey(.return, modifierFlags: [])` never reaches the app while the on-screen keyboard is
up. `typeText("\n")` does arrive, as the on-screen Return. And once an app was quit, an iPad's
simulator sends the first keys for the next one to its Home Screen instead, whichever app it is.

To run them from Xcode, start the servers yourself and name them in the scheme's
environment:

```sh
(cd ../demo-server && pnpm exec wrangler dev --local --port 8787) &
node UITests/stand-in-server.mjs 8788 8787 &
TEST_RUNNER_BB_SERVER=http://127.0.0.1:8788 TEST_RUNNER_BB_CONNECT=http://localhost:8788 \
  xcodebuild -project BBVision.xcodeproj -skipPackagePluginValidation \
  -scheme BBVision -destination 'platform=visionOS Simulator,name=Apple Vision Pro' \
  CODE_SIGN_IDENTITY=- test
```

Don't build with `CODE_SIGNING_ALLOWED=NO` for the Simulator: an unsigned app
has no keychain, so it can't pair.

The scripts have tests of their own, which need neither a build nor a simulator:

```sh
node --test Scripts/*.test.mjs
```

## Working side by side

When several people or agents work on the app on one Mac, they share what takes long.
All of it is in `~/Library/Caches/bb-vision-tests`.

**A tree of one's own**, without the 4 GB of packages:

```sh
node Scripts/tree.mjs feat/shop
```

makes a worktree for that branch, `bb-shop` beside the checkout that has the packages
installed. The tree has links to those, but its own code of the repository's packages. It
has no pnpm: run what's in `node_modules/.bin`. Run `pnpm install` only in the checkout it
links to.

**Types without a build**, in a bit more than a minute for each platform:

```sh
node Scripts/check.mjs ios
```

or `mac`, `vision` and `watch`; all of them without a name, and `widgets` for those alone. It
checks every target `project.yml` has for the platform, unit and UI tests too, so a new
target or folder needs nothing here. It takes the packages' modules, which each build puts
in `modules`, a folder for each set of versions, so branches with other packages don't get in
each other's way. A change in `Signs` is another version, too. If there are none for the
versions in `project.yml` and of Xcode, the check fails and says which build brings them. Those
not used for a week go. Two checks run at once. The others wait in line and say how many are
ahead, so give one more time than a `timeout` of a few minutes then.

**One build for all.** `test.mjs` builds from a copy of the sources, so you can go on
writing, and keeps the result in `builds` under its commit. With changes that aren't
committed, the name has a mark for them, such as `1a2b3c4d5e6f-changed-7a8b9c`. Whoever asks
for the same again gets it without a build. What's in use stays, and for a day the latest of
each checkout for each platform: two at most, and no more than 1 GB together, for which the
oldest go first. So one builds, and the others test:

```sh
node Scripts/test.mjs --build-only phone vision
node Scripts/test.mjs --from 1a2b3c4 phone --only SkyTests
```

A shared build leaves out `Config/Local.xcconfig`. Tests that read the app's files find them
with `AppFiles`, as the copy belongs to the next build by then.

**Only your own tests here.** Name them with `--only`. GitHub runs all unit tests on each
push to a pull request, so there's no need to run them on this Mac too.

**One queue** for builds and simulators, first come, first served. One has it at a time, and
a run lines up anew for each simulator, so a short one needn't wait for a long one to end.
Whoever is first in line starts once 30 % of the processor is idle and 45 GB of the disk are
free. After ten minutes it starts anyway, if there are 40 GB. A run that was killed leaves
the line by itself.

```sh
node Scripts/queue.mjs
node Scripts/queue.mjs <command>
```

The first says who has it and who waits, the second runs anything else in its turn. Older
branches wait for `simulator.lock` with `lockf`, so whoever has the turn holds that as well.
The file `one-at-a-time` has their builds wait for it, too.

## Checks on pull requests

GitHub's own Macs check each pull request that touches the app
(`.github/workflows/fork-ci.yml`), two for each. One builds it for the iPhone, and runs the
unit tests and eleven UI tests that together touch each tab, a thread, sending, the Inbox and
the details. Those are `brief` in `Scripts/test.mjs`. A UI test that fails gets a second try,
and the table says what it failed on at first. The other Mac builds for the Mac and Apple
Vision Pro, and tests the scripts. It also opens the Mac app, which no test drives: with
`-looksAtItself YES` it looks at its own window and fails if that stays empty for a minute
(`Scripts/look.mjs`, `FirstLook`).

GitHub gives five Macs at once, for all pull requests together, so `Scripts/scope.mjs` says
which a change needs:

- The second Mac runs the watch's tests as well if the change touches a file of the watch app,
  also one it shares by `project.yml`, or what runs the tests.
- A draft gets no Mac until it's ready, nor does a change to this file, `docs` or `push`.
- One to scripts that `test.mjs` doesn't load only has the scripts tested.
- After a merge it's the same two without the UI tests, and without the watch. If the pull
  request was up to date, all that is tested already, and nothing runs.

Now and then GitHub finds no Mac for a job, and the run fails without having begun.
`.github/workflows/fork-again.yml` starts it again, once.

Every test for the iPhone runs each night that `main` has changed
(`.github/workflows/fork-nightly.yml`). By hand it takes the iPhone Duo, the iPad and the
watches too. It blocks nothing, and takes at most three of the five Macs GitHub gives at once.
Apple Vision Pro isn't among them: there, GitHub's Macs need five minutes for a test that
takes 14 seconds on one's own, so its tests run here.

- `--brief` runs the unit tests and those eleven here, `--only BBVisionTests` just the unit
  tests, and `--retry` gives the second try. `--part 1/3` runs a third of a simulator's UI
  tests, the first part with the unit tests.
- With `CI` set, `Scripts/test.mjs` has the Mac to itself: it doesn't line up or erase
  simulators, and waits three times as long before it gives up on one.
- `LEFT_OUT_IN_CI` in `Scripts/test.mjs` names the tests left out there, with the reasons. Each
  run lists them.
- The logs (`log-…`) and what was on the screen when a test failed (`pictures-…`) stay with the
  run for a week. Ten minutes before a job's limit the script ends by itself and says which
  tests were the last, since GitHub keeps nothing of a job it stops.

`.github/workflows/fork-reviews.yml` has Claude review the pull request, through the pipeline
of `ai-ecoverse/slicc-shared-web`, once the repository variable `REVIEWS_CI` is `on`. It
needs the repository secret `AWS_BEARER_TOKEN_BEDROCK`, a key for Amazon Bedrock. Pull
requests from forks don't get it, and no review. A draft is reviewed once it's ready.

## TestFlight

1. In the Apple Developer portal, register an App ID of your own, and four more that
   end in `.widgets`, `.share`, `.watch` and `.watch.widgets`. Register the app group
   `group.<App ID>` and turn App Groups on for all five, with that group. Make an App
   Store profile for each and install them.
2. In App Store Connect, create the app with that bundle ID, and iOS, visionOS and
   macOS as its platforms.
3. Write `Config/Local.xcconfig`, which git ignores:

   ```
   BB_VISION_BUNDLE_ID = com.example.bbvision
   DEVELOPMENT_TEAM = ABCDE12345
   BB_VISION_PROFILE = bb Vision App Store
   BB_VISION_WIDGETS_PROFILE = bb Vision Widgets App Store
   BB_VISION_SHARE_PROFILE = bb Vision Share App Store
   BB_VISION_WATCH_PROFILE = bb Vision Watch App Store
   BB_VISION_WATCH_WIDGETS_PROFILE = bb Vision Watch Widgets App Store
   // Until Apple allows this App ID in CarPlay.
   BB_VISION_IPHONE_ENTITLEMENTS = App
   BB_VISION_MAC_PROFILE = bb Vision Mac App Store
   BB_VISION_MAC_SHARE_PROFILE = bb Vision Mac Share App Store
   ```

   The last two are of the type Mac Catalyst App Store. The Mac's package also needs a Mac
   Installer Distribution certificate.

4. Upload with an App Store Connect API key, once for each platform:

   ```sh
   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh ios
   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh visionos
   ASC_KEY_ID=… ASC_ISSUER_ID=… Scripts/testflight.sh macos
   ```

### From CI

`.github/workflows/fork-testflight.yml` does the same on GitHub for each push to `main` that
touches the app, or by hand, once the repository variable `TESTFLIGHT_CI` is `on`. It only
uploads: App Store Connect gives the build to internal groups that take every build, and
nothing goes to external testers or to Beta App Review.

All three uploads of a run have the same build number, the UTC time at which the run was
created. If one fails, run only the failed jobs again: App Store Connect takes a number once
for each platform.

GitHub gives its Macs out in no order. So the first job cancels the pull request runs none of
whose Macs has begun, and the last one starts them again, however the uploads ended
(`Scripts/aside.mjs`). It leaves out those that were pushed to, joined or closed meanwhile.
The first job also ends a nightly run that's under way, which only comes back the next night.

First make an environment `testflight` that only `main` may use, for GitHub would make one
without that limit. Its secrets, those in `_BASE64` encoded with `base64`:

| Secret                                                                                                                                                           | What it is                                                                                                     |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------- |
| `LOCAL_XCCONFIG`                                                                                                                                                 | All of `Config/Local.xcconfig`                                                                                 |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8_BASE64`                                                                                                               | The App Store Connect API key                                                                                  |
| `DISTRIBUTION_P12_BASE64`, `DISTRIBUTION_P12_PASSWORD`                                                                                                           | The Apple Distribution certificate with its key                                                                |
| `MAC_INSTALLER_KEYCHAIN_BASE64`, `MAC_INSTALLER_KEYCHAIN_PASSWORD`                                                                                               | A keychain file with only the Mac Installer Distribution certificate and its key, which `productbuild` may use |
| `BB_VISION_PROFILE_BASE64` and the same with `WIDGETS_PROFILE`, `SHARE_PROFILE`, `WATCH_PROFILE`, `WATCH_WIDGETS_PROFILE`, `MAC_PROFILE` and `MAC_SHARE_PROFILE` | The profiles `Local.xcconfig` names                                                                            |

`Scripts/signing.sh` installs them on the runner and removes them afterwards, in two steps.
First only what the archive is signed with, whose key stays in a keychain. What uploads comes
once the archive is there, as building runs the plug-ins of packages: `testflight.sh --archive`,
then `signing.sh install-upload` and `testflight.sh --finish`.

## The bridge

`Resources/bridge.js` is the page's half, adapted from
`packages/mobile-bridge/src/inject.ts`, and `Sources/Shell/BridgeMessage.swift`
and `BridgeHandshake.swift` are the app's. When `packages/mobile-bridge` changes
its version, messages or handshake, change them too.

## Conversations

The app shows a thread's messages itself but doesn't reimplement what bb does with
them. `packages/vision-timeline` bundles bb's own code for it (`@bb/thread-view`
and `@bb/client-core`) into `timeline.js`, which XcodeGen builds into the app and
`Sources/Conversation/TimelineEngine.swift` runs in JavaScriptCore. It takes the
server's answers and live changes, and says which entries changed and how they
read. `TimelineRow.swift` and `AgentRun.swift` have the same types as the package's
`src/display.ts`. Change them together.

The same package bundles [highlight.js](https://highlightjs.org) into `code.js`, for
the colours of code in files, changes and messages. `src/code.ts` tells what a file is
written in by its name, and `CodeColours.swift` has the colours, GitHub's, for the same
kinds in the same order.

Everything between two texts of the agent is one run (`src/runs.ts`), and what comes
after a picture the next, so that both stay in their order. The update has
only what the terminals' title lines say. `RunRow.swift` asks for the rest of a call
with `call` once the person comes near it, and for what the server left out of a
long output then, too. `GalleryStrip.swift` is the strip for anything that goes
from edge to edge. Its height never depends on what's in it, so nothing in a thread
moves when something arrives. A run's strip begins with its first call, or at its end
while there may be more to come or if the last call has a look (below).

With the rest of a call comes its `look` (`src/looks`), if it did one of the things
`DisplayLook` lists. The package reads that from the command, the tool's arguments and
the output, and is sure or says nothing: a name in a variable, an output that was cut
or a call that failed leaves the terminal. Only tests, checks and builds that found
something are shown although they failed. `src/looks/index.ts` reads each part of a
command by itself. If two or more say something, the look is `several`, and what's known
of the others is their name. One that says little, like git's status, only shows if there
was nothing else to see. `secrets.ts` takes a secret out of what's shown. `src/shell.ts` takes commands apart, for this
and for the signs. The title line only says that there will be a look, for the card to
be on paper from the start. `LookCard.swift` has the paper, and each kind its own
view, which adds what the app knows by now: how a thread or a pull request stands, or
the card a thread has up. `CallLook.swift` decides what became of a decision. A new kind
goes into `display.ts`, `CallLook.swift` and `UITests/stand-in-looks.mjs`.

The list of threads leaves out most that were archived. `OtherThreads.swift` reads one
of those once a card on show names it.

`LinkPreviews.swift` asks the Unfurl plugin, and keeps what it says for as long as
the app runs. Its settings come along with a thread's first messages, so the cards
have their place from the beginning. Some of it is only true for a while, so a card
that comes into view later asks again. `LinkFacts.swift` has what the plugin knows of
GitHub and X, and `LinkFaces.swift` how that looks. An older plugin tells none of it,
and its cards are those of any page.

A page that the nearest cards before already show gets no card again, whatever stands between
(`RepeatedCards.swift`). The same page is the same subject: a pull request and its files are one,
a comment in it is another. A call that shows a page as large counts as well, but never goes. That
of an open pull request doesn't count, as it has no buttons to close and merge it. It's worked out
for all entries as they change, before their heights are guessed. An entry in view keeps its cards
as they are until it's out of view.

`PageCamera.swift` takes the pictures of pages that name none, one after the other. It
leaves out private addresses, those that look as if they were only good once, and
sites the plugin knows better. `pagelook.js` tells it whether a page has settled and
is worth showing, and hides a banner that asks for consent, without an answer to it. Only
what the page itself says is kept: that it's a wall, or empty. With the app out of view no
page is drawn, so the camera waits until it's back. What failed for the network or the time is
tried again after five minutes, when its card comes into view. A page the plugin knows nothing
of has no card meanwhile, and gets its next try with the next thread that opens. A page without
a picture has its site's icon in that place. The plugin only knows that a post on X has a photo.
So the camera opens X's embed of it, without cookies and asking not to be tracked, and cuts out
what `postlook.js` finds: the photo and the picture of who wrote it.

A table is measured before any of it is laid out. `TableCells.swift` sets each cell on one
line with UIKit and finds its widest word, `TableWidths.swift` makes widths of that, and
`MessageTableView.swift` gives each cell its own. So a cell is laid out once and a row is as
high as its highest cell from the start; a `Grid` in a scroll view measured cells before
they wrapped. The fonts in `TableCells` have to be those of `TableRow`. Of code or an address
that's too long for its column, only the drawn text has signs that say where it may
break, and none where someone can select a part of it. `MessageTable.swift` has what's known
of a table once it's read, such as which columns are of numbers. While an agent writes one,
its rows come whole, and the columns stay as they are for as long as that will do. The same
view draws the tables of files, letters, decisions and surfaces.

A page an agent wrote is as large as the device's text: `agentpage.js` lays its frame out in
the width that leaves and enlarges it as a whole, as most pages have sizes in pixels. A second
part of it runs inside of the page, unseen by its scripts, and tells once that someone put
something in. The page then stays, however far away it is.

SVG pictures are drawn by WebKit (`DrawnPicture`), as the system reads none, and are PNGs from
then on. Badges are left out.

A connection to the provider that's lost and found again leaves nothing in the thread. While it
is lost, the running step says so.

bb's timeline doesn't say when a script or a plugin sent a message in the person's
name. `packages/vision-timeline/src/automated.ts` knows them by how they begin:
"Callback: …", "[watch] …", "Daily check (automated reminder …)", "Shop janitor: …", and the
two of the Decisions plugin. bb notes which plugin sent one (`originPluginId`), but only in the
thread's events, so the app asks for those of the messages it shows (`src/origins.ts`). Some
plugins pass on what the person said or tapped, such as Audio and Decisions, and theirs stay
the person's own. Of a script that runs `bb thread tell` bb notes nothing.

A thread is ready before anyone goes to it (`Shell/ThreadsAhead.swift`): the one the pointer
is on first, then those in sight that are pinned, where back and forward lead, the threads in
the details, and the rest of the list from the top. That's ten on a Mac, six on an iPad and
Apple Vision Pro, four on an iPhone, half as many on battery or an expensive network, and
only the one under the pointer with Low Power Mode, Low Data Mode or a hot device (`Model/ReadingRoom.swift`). It waits
while the thread on show loads or scrolls, and gives everything back when the system is short
of memory. What was read is read again once the board has news of the thread, one at work every
half a minute at most. It only ever reads, so a thread stays unread and its "New since" line
is where it was. Whatever leads to a thread has `readiesThread`.

As a thread opens, only the entries that show are made (`RowSight.first`); the others are as
much room as they're guessed to take until there's time to make each once and see. `RowRuler` guesses from the
words, the width of the column and the size of the text, and `RowHeights` remembers what each turned out to be.
What's learned far from view changes the length of the thread, which one sees by the system's scroll bar. So an
entry keeps the room it was given until all are known and the bar is gone, and then they settle in one step.
That bar is a view in the content: whoever moves the content by `bounds` has to have it follow
(`ScrollKeeper.move`). Even to make what shows takes longer than a press may, so on a Mac `ThreadStage` keeps the messages of the two threads left last laid out,
and lays out up to three more ahead: the one the pointer rests on, then those first in line.
They're behind the one on show, unseen, and made entry by entry while the person neither
scrolls nor types. `Conversation.waits` tells what's in them to hold back: no page of an agent's runs
there, and no link is looked up. The column has its width from
the first frame: nothing around it may animate that, or every line breaks anew with each step.
So an animation goes on what moves, not around the messages, and `ThreadScreen` takes any
other from them while the thread or the width changes. A test keeps watch over the width of
each frame (`Rehearsal.watch`).

With every step of a scroll SwiftUI goes through all that's made in the same hosting view. So each
entry has a view of UIKit's to itself (`Apart.swift`), which is out of the window while it's more
than a screen away. SwiftUI tells nothing across its edge: `RowSight` says how near it is
(`tellsNearness`), it says how high it is itself, and `panels` says what the sidebars cover. Pages,
surfaces and dividers ask more than that and stay with the rest, and on iPhone and iPad so does
what shows as a thread opens, as such a view takes longer to make. `standingApart` says which
have one: none on Apple Vision Pro, where things stand out of the window.

In a scroll SwiftUI also goes through the whole thread at once for each change it's told of. So
`RowSight` tells of all that a step makes, settles and lets go of in one (`RowSight.Step`), and
the thread moves once for all that grew above (`ScrollKeeper.followGrowth`). To make an entry takes
longer than a frame, so while nothing moves those up to eight screens away are made, with a pause
after each. Older entries are asked for six screens before the first (`RowSight.Start`).

The arrow goes to the end in 0.3 s from anywhere: at once to a screen before it, and from there with
each frame to what's left of the way (`ScrollKeeper.Run`). The end itself moves on meanwhile, as
guesses turn into heights and answers come in, and the system's own animation would have to begin
anew each time. An iPhone with 120 frames a second only gives them to it with
`CADisableMinimumFrameDurationOnPhone`. The last entries stay made for the way there, and older
pages are only let go of once the bar is gone. To measure any of this, build optimised: a debug
build is five to ten times slower.

The page stays, for what plugins add to its message box, and its right
panel shows as it is. `Resources/conversation.js` hides its messages and says
where they would be, by `data-thread-window`, `data-page-scroll-viewport` and
`data-scroll-footer`, and what lies over them.
`Sources/Shell/PageConversation.swift` is the app's half. The app's messages are in
front, and go behind the page while something of its own covers them, such as a
dialog. The holder of a button the app has taken doesn't count: `toolbar.js` sees to
it that it gets no touches. They keep clear of the strip the "Thread context"
card takes. A thread the app can't load, and one beside another in the
page, stay the page's.

A thread that couldn't be read is read again, after two seconds and then ever less often,
for as long as somebody looks at it. The box says so after a few times. Only what the app
can't make sense of goes to the page (`Conversation.Outlook`), and of a thread the server
doesn't have the app says so itself.

`Sources/Conversation/Pending.swift` has what a thread waits with: what its
agents ask and the messages queued. The package puts both into words too, in
`src/requests.ts` and `src/queue.ts`, and `AskCard.swift` and
`QueuePanel.swift` show them. The page's own stay hidden meanwhile, except
for a plugin's request, which only the page can show.

The work under way comes with the messages, in words from `src/work.ts`, and
the signs in the message box show it. `box.js` hides the page's cards
for it with the page's box.

- What kept an agent from going on has a card (`FaultRow`): what happened in a few words, and
  when it passes or what to run. The provider's own words are one touch away. `faults.ts`
  in `packages/vision-timeline` tells them from an answer, as some providers send them as
  one, and has the kinds that are known.

## Films and 3D models

mp4, m4v and mov, and glb, stl and usdz, are shown wherever a picture is: in the same strips, on
decision cards, in surfaces (`Video` and `Model`) and in the same large view. webm is one too if
the system plays it. Others, such as step, stay links. `Attention/Showing.swift` tells the three,
and a card's recordings, apart by the ending, the type or the `kind` the Decisions plugin gives.

- A tile stands still: a film's picture with a play sign and its length, a model from a little
  above and the side. `Stills` makes and keeps them, so that a thread one comes back to needn't
  load a film again. For a card, the server draws a film's (`&still=1`).
- They load as pictures do, straight into a file. Above 20 MB, or with Low Data Mode, only a tap
  gets them (`LargeFile`), and the tile has the size: the download ends once its head has said it.
- `FilmPage` has the system's player. One film plays at a time. While somebody talks with bb it
  has no sound at all, as even a muted one would take it from the talk.
- `ModelPage` turns a model that's touched in the middle. Beside it, a swipe goes on to the next
  and a flick closes, as with pictures.
- `ModelParts` reads stl and glb on its own, since the system does neither: shapes, colours,
  pictures and a figure's bones, but no animation. Every number in a file is checked first. One
  that's compressed (Draco, meshopt), or has files beside it, can't be shown. z is up in an stl.
  SceneKit draws them, off the main thread and one at a time (`ModelStudio`).

Where nothing can move, as in the car, there's a film's still or the sign of what it is.

## Recordings

A link to a wav, mp3, m4a, aac, caf, aiff or flac file that stands alone in its paragraph or list
item is a player (`Sources/Recordings`). One among other words or in a table stays a link, with its
player below the answer. A message's attachments have the same row. In surfaces it's a link.

- `RecordingPlayer` belongs to no view, so it goes on while its row is let go of. It stops when the
  person leaves the thread, the app goes to the background or somebody talks with bb.
- `SoundTurn` has the device's sound: one recording or film at a time. Whatever else is to be heard
  takes its turn there.
- They load as films do. `Wave` measures one once, off the main thread, and `Stills` keeps that.
- `RecordingRow.height` is what `RowRuler` goes by: change a row's paddings only there.
- A decision card has the same row (`CardRecording.swift`) for what the Decisions plugin calls a
  `recording`: above the answers, below any pictures, and as the answers themselves, with Take
  beside each. Playing one doesn't take it. If only some answers are recordings, they come first,
  then the pictures, then those that are only words. They stop with an answer, another card or
  the end of this one (`restsRecordings`). The call in the thread that put the card up only has
  their names and sign, as do all places that can't play: widgets, the watch and the car.
- In a simulator they play without a sound.

## Diagrams

Agents write [FMC](http://www.fmc-modeling.org) diagrams in Graphviz's language, in a code block
of the language `fmc` or a file that ends in `.fmc.dot`. The plugin lays one out (`draw`), and
says what to paint where in numbers and in names of colours. The app has the colours and the
fonts, and tells the plugin how wide each sign is that occurs, so that all words fit
(`DiagramWidths`). No web view, script or SVG is part of it.

- In a thread it's a picture, painted once off the main thread, no higher than others are.
  `DiagramStore` keeps the answers for a week and the sizes, so that a thread that opens again
  doesn't move. While the agent still writes there's only its place. If it can't be drawn, there's
  the code with the reason above it, and without the plugin only the code.
- `DiagramBoard` is the canvas that a tap opens, and that a file has beside the thread. What's in
  view is painted anew for each size once a finger rests, over a rough one of all. A
  `CATiledLayer` did that at first, but its thread commits what else has changed in the app, and
  UIKit ended the app as the keyboard came.
- It moves by itself only to bring a part that's picked into what the keyboard leaves in view.
  Once the person moves it, it stays there until another part is picked, whatever the bars, the
  window or the next diagram do (`DiagramBoard.taken`).
- A tap finds the smallest node there, else the nearest line within a finger's reach, else the
  frame around it (`Diagram.part`). What's written on it is kept until it's sent, across launches
  too (`DiagramNotes`), and goes out as one message through the plugin (`annotate`).

`Tests/Diagrams` has the plugin's answers to its own examples.

## An agent's browser

An agent that opens a browser without a window puts the line `::browser-preview{session="…"}` in
its message. In its place is a card with what the browser shows, live, and a tap opens it as large
as the window.

- `BrowserFeed` asks the plugin browser-automation (`preview`) for the next picture, which comes
  as soon as there is one. It does so only while the card is in view and the app is on the
  screen. The large one asks for sharper pictures, and the card for none meanwhile.
- The card begins as only its name, as most in a thread are of browsers long gone. With the first
  picture it gets its height and keeps that. The last picture stays, paler, once the browser is
  gone, for as long as the app has it (`BrowserFeeds`).
- On Apple Vision Pro the page stands a little before the glass, in an opening of the window. The
  last three the agent was on are behind it, each further back and darker (`BrowserTunnel`). A new
  one comes from the front while the others go back; with Reduce Motion it fades in, and they're
  there at once. Elsewhere the feed doesn't keep them.

## Surfaces that calculate

An agent can write a small JavaScript function into a surface, `js`. It runs again when what
it gets changes, such as with a slider, and the text, table or chart follows. The rules are
the a2ui plugin's, in its `spec/README.md`.

- `Engine` has the interpreter, [QuickJS-NG](https://github.com/quickjs-ng/quickjs) 0.18.0,
  the one in bb. It's the release's own single file, unchanged, as the project has no Swift
  package of its own. A test compares its checksum. For a newer one, take both files from
  `quickjs-amalgam.zip` and write their sums into `Scripts/sources.test.mjs`. Only the app has
  it, not its widgets, share sheet or watch.
- `Engine/script.c` runs one call and is all the app sees of it. Its memory is in a zone of its
  own that goes as a whole. The engine only asks between two steps of a program whether to
  stop, and one step can be without end, as `reverse` of something 2^53 long. So a second
  after its time is up a signal (`SIGURG`) takes the thread out of it, but never while it's in
  one of the system's functions that others may wait for.
- `SurfaceScript` gives each call a thread, an engine and 5 seconds. Two run at once in the app.
- `SurfaceCalls` has a surface's values. A2UI's code leaves a part empty while a function
  isn't done. So `SurfaceModel` renames `js` where something is drawn, to one that answers at
  once with the value there is, and has the part resolved again when there's a new one. In an
  action it stays `js`, and the action waits.
- Nothing is calculated for a surface that's far away, closed, or in a thread laid out ahead.

## The header

`Sources/Sky` has what a thread looks like.

- A `Cover` is what the Decisions plugin keeps of a thread: a hue and up to six pictures. A
  thread has its hue from its creation on, and only the person changes it: pictures, a new name
  or how the thread stands don't. `ThreadCovers` reads them all every 15 minutes, one when its
  thread opens, and those of new and settled threads once they're on show. They and their pictures stay in the caches folder, so
  a thread is drawn with the last ones at once. Without the plugin there's the hue of the
  name, which is worked out the same way in both.
- A picture of the open header leads on to all others in the thread. `PictureSearch.swift`
  finds them in its timeline and leaves out those of the cover, which it knows by their looks:
  the plugin doesn't say where its copies are from.
- `ThreadCovers` is the one source of a thread's pictures. The first of its own is its
  thumbnail (`ThreadTile`) and lies behind its bar. Its project's doesn't count, as it would be
  the same in all its threads. When a thread has answered, its cover is read again 12 and 72
  seconds later, for the plugin copies a picture only then. A server without covers has the app look
  for the last picture itself (`PictureFinder`).
- A thread without a picture of its own has a drawing (`ThreadDrawing`), by what it's written in.
  Each of up to three languages has as much of it as its share, along one of 14 outlines
  (`Outline`). A language has a pattern that only it has, such as feathers for Swift
  (`Language.pattern`), and some have textures that suit it besides. The thread's ID says which it
  is, the outline, and where the pieces lie. bb-decisions counts the languages: those of the
  files the thread changed, or its project's until it changed five. An older one says none, and
  then the ID picks one of nine textures: of the first three in threads from before 31 December 2026.
- The thumbnail is the same drawing, made for its size (`TextureArt.tile`). As threads of one
  project have neighbouring colours and the same languages, it's the outline that tells them
  apart, so the outlines are few and unlike each other. Letters are only there if it can't be
  drawn, which the log has under "thumbnails".
- `SkyLook` keeps the look a thread opened with. News of it shows the next time.
- `SkyColours` makes all colours from the hue, for the widgets and the watch as well.
  Lightness and strength are fixed, and `Tests/SkyTests.swift` measures the contrast for all
  360 hues. With Increase Contrast the ground stays neutral, and links and buttons get stronger.
- What one can act on in a thread is in the colour across from the thread's: links,
  mentions, code in a line, the arrow that sends, and the buttons in its details. Red,
  amber and green mean something here, so an opposite between them is turned on to cyan or
  rose (`SkyColours.across`). `colours(of:)` hands them down to the thread and to what
  stands beside it, and `Shade.link`, `.linkGround`, `.inWords` and `.suggestion` are the
  thread's there and the app's blue elsewhere. A colour that says how something stands
  stays the same everywhere.
- Where threads come together, `ThreadTile` stands for each: in the lists, ⌘K, suggestions,
  letters, the Inbox, Up next, the details and the box. What goes on in it is a sign in a
  circle at its corner, amber or red if the person has to act.
- The shape says what something is. A rounded rectangle is a thread, coordinators included. A
  circle is a project (`ProjectDisc`), a trigger or an event (`EventDisc`). In Projects a row
  stands for the project, and a pinned card for the coordinator. All of them are in
  `TileAndDisc.swift`. Rings are for progress alone (`ProgressRing`).
- No line in a thread's colour stands at the edge of anything, neither of its screen nor of a row
  or a card. Its picture says which thread it is, and on its own screen and paper the ground does.
- The suggested answer to a question is in the colours of the thread that asks, everywhere it
  can be given (`Entry.asker`).
- Widgets, the Lock Screen, the watch and CarPlay know nothing of the app's covers. The queue
  has the hue, the thumbnail, the languages and the creation date of each thread in it,
  `ThreadLook`, and `LookTile` draws that. `Thumbnails` keeps small copies where the app and its widgets find
  them, as a widget can't load one while it's drawn. They're loaded side by side, and nothing
  waits for them longer than three seconds: what comes later shows the next time. For the Lock
  Screen the app or the widget brings it. Without one, or with an older bb-decisions, they have
  the drawing.
- What another thread wrote is on paper in the colours of that thread, and so are the links
  and names on it (`Stationery`).
- A drawing's largest texture is also at the edge of the thread's pictures and, ever weaker, in
  the first 150 points behind the messages (`ThreadGround`). Ask `ThreadBoard.drawing(of:)`, or
  `ThreadLook.drawing` outside of the app. `TextureArt` draws each once at whole pixels, off the
  main thread, and `Textured` shows it; until then there's the plain colour. `DrawingLine` has at
  most four drawn at a time, what's in view first. They aren't kept over a restart: all of a start
  take a quarter of a second of one core. A debug build needs 40 times as long, so UI tests have
  them coarser, unless you pass `--animated`. Nothing is drawn again while one scrolls. All but the
  first three leave a picture as it is and only make its lower edge, as in pieces it couldn't be
  told any more.
- A pattern is a function from a place to its colour (`Paint`). `Brush` has what they're painted
  with, `PatternsOfPieces.swift`, `PatternsOfTiles.swift` and `PatternsOfLines.swift` have the
  patterns, and `Mixture.swift` puts them together. Take the tones from the brush, also the
  light ones: they stay dark enough for white signs. `Tests/TextureTests.swift` measures that.
- A picture is darker behind the bar only where it's light, so that white is legible on it
  (`TextureArt.most`). Print has it in the thread's colour, light in the light, so the signs
  on it are dark there. With Increase Contrast there's no texture, with Reduce Transparency
  none behind the messages.
- `SkyBand` lies over the messages, and `ThreadHeader` over that, so neither moves them.
- The bar's signs are white over a picture and as dark or light as words elsewhere. Whoever
  puts one there gives it `Color.signs`: left to itself, the system keeps some of them white
  once the picture is gone or the device turns light.
- A coordinator's water (`WaterPiece`) is the lower edge of its band, and the end of its open
  header. `RoomForSky` keeps the first message clear of it.
- Between an iPad's floating sidebars, the open header is a card.
- Nothing shows through a Mac's toolbar. So the band is a strip below it there, and a
  button (`SkyBand.strip`).
- A Mac's sidebar is glass over what the window has below it. A thread's ground has more of
  its colour there (`BelowSidebar`), or the glass would be grey.
- `UITests/stand-in-covers.mjs` draws the pictures for the tests.

## The message box

`Sources/Composer/MessageBox.swift` lays itself out in the width it's given, and
`Composer.swift` is its model, one for each thread and one for a new one. It asks
the server itself, through `PromptServer.swift`. What bb's own code decides, the
app has it decide: which model, effort and permission mode a message goes out with,
what the request looks like, what `@`, `/` and `#` find, and which places a project
can run at. That's in `prompt.ts`, `suggestions.ts` and `places.ts` of
`packages/vision-timeline`. `PromptRules.swift` has the same types, so change both
together.

`finding.ts` says what a word finds, the same for all there is to mention and for
commands. The best is first, as Return takes it: the whole name, its beginning, the
beginning of a word, several words in any order, the middle of a word, letters in
order, and last a word with one mistake. Capitals, accents, spaces and hyphens don't
count. Letters in order go on within a word or at the start of the next. A word needs
four letters for a mistake, the first one right or swapped with the second, and with
fewer than six it's compared with whole words. Mistakes only count if nothing is found
without one, in any list: a wrong guess is worse than none. Among equals, what's
closest to the thread is first, then the latest. An archived thread comes below all
that's live, however well it matches, unless that's only a guess, and it's the first to
go when there are too many.

Threads, projects and sections are in the app, so each letter finds them at once.
Archived threads, files and what plugins have come from the server a moment later, and go
below all that's already there, if need be under a second heading of the same name. The list
stands on the box, so for the same word it also stays as high as it was
(`SuggestionRoom`), and nothing moves under a finger. Until all is in, guesses wait, and
Return waits for the word as it is now. The server finds a file only by letters in order, and GitHub's plugin only by
words as they stand. So for several words, or a mistake, the app asks again for less
(`askLooser`) and looks through the answers itself. `test/suggestions.test.ts` has a
table of what has to be found and what mustn't.

`BoxNews.swift` puts all that goes on around a thread in one order, and gives the first
that may have it the line at the head of the box; `BoxSigns.swift` has the rest. Whatever
is new belongs there, not beside the box.

The box stands in a `safeAreaBar`, which gets no touches beyond its own edge. So the
suggestions hang over the messages, by `SuggestionPlace` at the view that has the bar.
The box stays from one thread to the next, so `HoldsSuggestions` tells each composer anew where it is.
Coordinators are a list of their own there, above the threads that match no better, and
three at most, so that threads stay in view. A thread says whom it works for. The letters found are bold, not coloured: colour is for
what's mentioned already.

`DraftStore` keeps what isn't sent, in the way the web app stores its drafts. The
page's own box has the same draft: `box.js` writes it to the page's storage, under
`bb.promptbox.contents-…`, and tells the app when something in the page changes it,
such as a plugin that improves a prompt. What was last written in the app counts.

The page still has its box, unseen, for its plugins only. `box.js` lists what they
add to its menus and beside it, and chooses or presses that. What only the page
can show stays visible at its place, between the app's box and its edge: the form
with which a plugin asks something, or a plugin's card or popup.

### Screenshots

`Sources/Composer/Shots` is the tray behind the plus button. While its switch is off, nothing
in there runs. Besides the page for a new thread, it's the app's only look at pictures nobody
handed it, and it goes no further than this:

- **iPhone, iPad and Apple Vision Pro**: `ShotPicker` is the system's own picker in one row,
  with only screenshots and recordings of the screen. It runs outside the app, so the app asks
  for no permission, sees nothing of it, and is given only what's chosen. The system says so
  itself in a card with an OK, each time until the first screenshot was chosen, and never
  again. It cuts the thumbnails square. The app can't tell whether there are any, so without one the system's "No Photos" is
  in the tray. A new one is there when the person comes back from another app. While the tray
  stays in front, the simulator's picker may take half a minute to show it.
- **Mac**: `ShotFolder` reads the folder where the Mac puts them. The person chooses it in the
  system's panel when they switch the tray on, and a bookmark that only allows reading
  remembers it. The app is in the sandbox and can't get at it any other way, nor learn which
  folder it is, so the panel begins with the desktop. The files are told by the marks macOS
  gives them (`kMDItemIsScreenCapture`, and `kMDItemIsScreenRecording` for recordings), not by
  their names. Without access, or with none
  there, the menu is as it was and its entry says so. Switch it on again to choose another
  folder.
- A recording is made small enough for bb the same way as one from Photos (`SharedMovie`).
  Taken out again meanwhile, it stops, as the next one waits for it.
- The app watches the folder only while the tray is open, and keeps no thumbnails.
- A screenshot that only went to the clipboard is pasted, as ever. Those of an iPhone in a
  Mac's Photos are under Photos in the menu.

The page for a new thread (`ThreadWall`) has them among issues, where the system's picker can't
be. So `WallShots` reads Photos itself, for which the system asks, once the person tapped the
tile that offers it. It looks for screenshots and recordings of the screen only, the latest 24
together, while the page is open. Of a recording that was trimmed, it sends what's left. On a Mac
it has the tray's folder.

The tray hangs over the messages as the suggestions do, so nothing moves. For the same reason
the box shows a first attachment only once the tray is gone. It hangs above bb's page, too
(`ShotPlace`): the page may lie over the messages with nothing to be seen, and lets touches
through to the app, but never to the system's picker, which is a process of its own.

## Transitions

What one touches grows into what it opens only where both are the same thing, once small and
once large. The rest is the system's, and what's done all day has none.

| What opens                                                           | How                                                                               |
| -------------------------------------------------------------------- | --------------------------------------------------------------------------------- |
| A picture                                                            | `grows(_:)` in what `opensPictures` (`PictureScreen`)                             |
| Something of a thread in large: output, a page, a table, a letter    | `grows(_:isOpen:in:)` and `grown(from:in:)` (`Growing`)                           |
| A pinned coordinator's thread, on a phone                            | Grows out of its card (`growsToThread`, `grownFromCard`)                          |
| A thread from a list, a step in the details                          | Slides, as in Reminders                                                           |
| A sheet from a button in the bar over a list, on a phone             | Grows out of it (`isSpot`, `grownFromBar`); from below if anything else opened it |
| A sheet with something to do, or half as high as the screen          | From below                                                                        |
| A menu, popover or alert                                             | The system's, out of its button                                                   |
| The next card in the Inbox, on a phone                               | From its side of the pile (`Arrives`); the arrow keys have it there at once       |
| The screenshots over the message box, what's attached or asked in it | Come in where they belong (`ComesIn`), as the box grows                           |
| What the person sent                                                 | The end of the thread glides up with it (`ScrollKeeper.glide`)                    |
| A thread beside its list, the palette, back and forward              | At once                                                                           |

What moves in place takes one of four times, by what it does (`Tempo.swift`). Name one of them instead
of a number or one of SwiftUI's own:

| Name       | Takes  | For                                                                                |
| ---------- | ------ | ---------------------------------------------------------------------------------- |
| `quick`    | 0.15 s | What leaves, a button let go, a small picture that has come                        |
| `swap`     | 0.2 s  | One thing in the place of another: signs, words, colours, all that only fades      |
| `place`    | 0.25 s | What comes in, folds, grows or takes another place; `unlessStill()` without a name |
| `large`    | 0.35 s | A panel, a column, a header, a list that goes to another place by itself           |
| `patience` | 0.3 s  | How long anything takes before it says so                                          |

- What follows a finger, the orb and its talk, the water, and what's the system's have times of their own.
- A button of our own gives way with `givesWay`: at once, and back in `quick`.
- What takes its time by itself has `PatientProgress`, which only shows after `patience`. What someone
  tapped answers there instead.
- The arrow beside what opens in place turns (`Turns`). In a thread only the arrow does: what opens is
  there at once.
- What grew goes back to where the small one is by then, or fades if that's out of sight.
- What comes in place of something else (`ComesIn`) is there for a finger from the start, and only
  drawn on its way. What it replaces is gone at once, so nothing hangs on an animation's end.
- The one exception is what the agent asks: it takes no tap for 0.4 s, until the box has grown for
  it (`TapsOnceSettled`). A tap for one choice could land on another, and can't be taken back.
- Animations of our own go through `.unlessStill`. The system's zoom fades by itself with
  Reduce Motion.
- A thread only glides for a message just sent, and not far: the system's blur at its edges goes
  along. It's in its new place at once and only drawn on its way, so no line is broken anew.
- A Mac and Apple Vision Pro keep their own ways: there `grows` and `grown` do nothing.
- A page that grew closes when it's pulled down at its top, also by a flick that ends there. What's
  read by pulling needs `StaysWhenPulled`, as a thread has. The swipe back and the button stay.
- A sheet that's always dark says so with `colorScheme` for what's in it and
  `toolbarColorScheme` for its bar. `preferredColorScheme` would darken the app behind it.

## Fonts

Everything is in San Francisco, pages in the app too. Code, commands, paths and what's in a
terminal are in Fira Code with the signs of [Nerd Fonts](https://www.nerdfonts.com):
`.font(.code(.footnote))`, or `var(--font-mono)` in a page. `Sources/Shared/CodeFont.swift`
says which files that takes and where their names have to be. They're `FiraCodeNerdFont` of
release 3.5.1; its other weights aren't in the app. Web pages get small ones of their own,
which `Scripts/page-fonts.sh` makes. Tests print a widget, the Live Activity and a watch
face and read which fonts are in them (`Tests/PrintedFonts.swift`).

## Sizes and distances

Inbox, Work, Projects, Talk and the question in a thread keep to these. What changes elsewhere can
follow, but nothing is changed for that alone.

- **Distances**: 4, 8, 12, 16, 24 and 32 points. 4 and 8 within what belongs together, 12 and 16
  around it, 24 and 32 between groups. A screen has a margin of 16, a thread 20 for the marks of its
  lists. One to three points more or less are corrections by eye.
- **Text**: the system's Large Title for a tab's name, Title for the one thing that's asked, Title 3
  for the headings of groups, Headline and Body for names and what's read, Subheadline for second
  lines, and Footnote for figures. Regular and bold, nothing between.

## Words

As few as will do. What a sign, a colour or a place says needs no word on the screen,
but VoiceOver still says it in full.

1. Beside a drawing stands one number, or none. The drawing shows the trend.
2. A time stands alone, without since, at, until or next. There are two ways to tell it, both
   in `Time.swift`: how long for what goes on now ("48 min", "3 h", "2 days"), and when for
   what's over or to come ("17:03", "Yesterday", "Sun", "Tomorrow 09:00"). Rows have short
   days, headings whole ones. Seconds only tick for a single command. Widgets, the Live
   Activity and the watch's face have the system's own counting text (`HowLong`), as they
   aren't drawn anew every minute.
3. A sign shows the state. It gets a word only when you must act: Needs you, Failed.
4. A card's title is one verb. What it's about is right below.
5. A name on the screen isn't said again.
6. A button and its receipt are one word, if that's clear. No "it", no "this one".
7. A state has one word everywhere. One thread is Working, several are At work, news is
   Unread, and small things only the person can do are For you, with their number beside it
   (`Word.swift`). Pull requests have those of `PullRequest.swift`.
8. Where there's nothing, say so in two or three words, once per screen, or not at all.
9. A setting has a title. A line below is only for cost, privacy, or what can't be undone.
10. An error is one short clause: the reason, and the way out if there is one.
11. No open, recent, last or background where everything in the list is that.
12. A thread that's done with is Settled, with a tick. Without the Decisions plugin it's
    Archived, with a box, as in bb (`Ending.swift`).
13. Whoever works for a thread is a worker, with the gear: threads it started and sub-agents.
    Jobs are commands and workflows.
14. DoubbleV is the app, and the voice one talks with. bb is only the server. DoubbleVision is
    the full name, for the App Store, Siri and the car.
15. The buttons of a question are the same in the Inbox, in its thread and outside the app
    (`AnswerWords` in `AttentionAnswer.swift`).

[The concepts](docs/concepts/README.md) show which words and signs each thing has now.

Second lines, times and all other words that stand back are in `Shade.softWords`, or its
`inRow` in a list one can choose from. It has 6.4:1 or more on every ground and is stronger with
Increase Contrast. The system's `.secondary` and `.tertiary` are for signs alone: in light they
have 3.4:1 and 1.7:1 on white. `Scripts/sources.test.mjs` finds them on a `Text`.

## Signs

They're Apple's SF Symbols, and one means one thing: a gear is work, sliders are
settings, a question mark is a question, a moon is a snooze. Use names of iOS 26, not
the older ones Apple renamed; a test looks for each name in the code. Lists and bars
have outlines, and a tab bar fills its own.

How a pull request or an issue stands has GitHub's signs, from
[Octicons](https://github.com/primer/octicons). `GitHubSign` has the sign, the colour
and the words of each, and `Image(sign:)` draws one by its name, or one of Apple's. They
are symbols, so they follow the text's size and weight. Red on one means closed, and nothing
else: how its checks went is a second sign beside it, from `ChecksSign`, and conflicts or a
missing review are words.

What waits has its sign, colour and spoken word from `Attention.Entry.Kind`. A question is dark
on yellow everywhere. That yellow is a ground and no colour for words, so a sign gets its colour
with `signed(in:)`, and words beside it have `inWriting`. Checks that run have a darker orange,
`checksRunning`, and breathe.

What moves on and on is an animation of its layer, never one of SwiftUI's: that takes along all that's laid
out anew inside of it, and a ring slid to its place. `Pulsing` has what breathes.

A ring is a progress bar and nothing else: checks, test results and snoozes, from
`ProgressSign`. `NewsSign` is the one dot for news, blue on plain ground and white on a colour.
The to-do sign is for what only you can do, the moon for what was snoozed, and the clock for
a time one picks.

How a thread stands is one answer wherever it's named, `ThreadBoard.standing(of:)`: first what
waits for you, as in the Inbox, and then its own state.

To take newer signs of GitHub's:

```
npm pack @primer/octicons && tar xf primer-octicons-*.tgz
node Scripts/octicons.mjs package
```

What neither has comes from [SF Giant](https://sfgiant.app/docs/): GitHub's own mark, those of
Claude, OpenAI and Slack, a broom for formatters and linters, and a cargo ship for
containers. `Image(sign:)` draws these too, in the app; the widgets and the watch don't have
them. They're in a package of their own, `Signs`: SF Giant's plug-in reads its code on each
build and puts only the signs named there into the app. To add one, give `GiantSign` a case
and name it in `drawn`. SF Giant's
[licence](https://github.com/edwardsanchez/sf-giant/blob/main/LICENSE.md) lets an app ship
the signs, but nobody pass the drawings on, so never commit those.

The plug-in is a program of others in the build that's signed. Xcode keeps it from the network
and the keychain, but it may read any file. So in CI the archive is made before the key for App
Store Connect is there ([From CI](#from-ci)). For a newer SF Giant, change the revision in
`Signs/Package.swift`, and read what its plug-in does first.

## Page menus

`Resources/menus.js` watches for the menus the web app opens (Radix's
`[role=menu]`, and on a phone the sheets it shows instead), hides them, and describes them to
`Sources/Shell/PageMenu.swift`, which shows a `UIMenu` in their place and clicks
the page's item for the one chosen. A menu with long descriptions, and a popover
or sheet with a `cmdk` list, goes to `Sources/Views/ChoicesPanel.swift` instead,
where the page still does the searching. The page's choice of a model goes there
too, level by level. The script relies on ARIA roles,
`cmdk-…` attributes and `data-icon` names only; what it can't read stays as the
page drew it.

## The rest of the page

These scripts rely on what the web app has in its page, and leave a part to the
page when they don't recognise it. When the web app changes, look here first.

- `Resources/page.js` sends the page's sidebar button to the native list and
  tells the app the page's theme, by `[data-sidebar="trigger"]`,
  `data-no-sidebar-swipe` and the stored `bb.theme`.
- `Resources/toolbar.js` has `bb.native.toolbar`, and reads the header by
  `[data-testid="app-page-header-content-row"]` and the labels "Thread actions"
  and "Show/Hide right panel". `Sources/Shell/PageToolbar.swift` is the app's
  half.
- `Resources/box.js` finds the page's message box by the `data-promptbox-…`
  attributes, its cards by their labels, and what opens over the page by Radix's
  attributes. `Sources/Shell/PageBox.swift` is the app's half.
- The page's "Thread context" card, `data-thread-context-card`, and its button don't
  show: the app has the details of a thread in its own place. What plugins add to
  the card is under `+`, Info.
- `Sources/Side` is the page's right panel. It keeps the thread's tabs at
  `threads/:id/tabs`, with the names bb's `fixed-panel-tabs-state.ts` gives them. A
  tab the app can't show itself, such as a plugin's, has a web view of its own on the
  thread's page. That is narrower than 768 points, where bb lays the panel,
  `[data-testid="secondary-panel-shelf"]`, over all the rest. `Resources/side.js`
  opens it, hides the tabs above it and has the page begin with the right one, by what
  the page keeps under `bb.thread.fixedPanelTabsState-…`. Up to four such pages stay
  for five minutes after they were last seen, and as long as somebody talks with one.
  If the window's own page opens its panel, the app closes that and shows the same tab
  in its place.
- `Sources/Side/Rex.swift` leads to Rex. A plugin with the id `rex` answers
  `plugins/rex/rpc/open` with a `link` to the thread's session, which it makes in the
  thread's folder the first time. Without the plugin, or the app on the device, the
  menu has no terminal. The app leaves out the terminals of bb's other windows.
- An HTML file runs in the frame that pages in messages have, without cookies or a way
  to the app. `Sources/Conversation/PageFiles.swift` hands it the files beside it at
  `bb-file://`. It can show them all, but its scripts can only read what pages are made
  of, scripts, styles and fonts, from its own folder. The page itself is at an address there
  too, or its scripts could `import()` nothing, and films go to it in parts. `filePage` in
  `packages/vision-timeline` leaves a page's looks alone, unless it's a part of one or
  uses the colours of bb's theme.
- `Resources/dialogs.js` reads the page's dialogs: their title, words, fields,
  switches, choices, lists and buttons. `Sources/Shell/PageDialog.swift` and
  `Sources/Views/DialogViews.swift` are the app's half. A dialog with anything
  else in it, such as a tab or a picture, stays the page's.
- `Resources/notices.js` reads the page's short messages by
  `[data-sonner-toast]`, and the cards above its message box, the first thing in
  `[data-promptbox-shell]`. `Sources/Shell/PageNotices.swift` and
  `Sources/Views/NoticeViews.swift` are the app's half. The page still decides
  how long a message stays. A card with anything but words, rows and buttons in it
  stays the page's.
- `Resources/pictures.js` wraps the page's `fetch` and has
  `Sources/Shell/PictureRelay.swift` convert the HEIC pictures in what it uploads:
  a form's files, or a file sent by itself, whose name and type may be in the
  address.
- `Resources/home.js` hides what bb-decisions adds below the message box for a new
  thread, `[data-testid="plugin-homepage-sections"]`, as the app has an Inbox for
  it. Where another plugin has something there too, all of it stays.

Coordinators and snoozed threads come from the decisions plugin's
`listCoordinators` and `listLifecycle`, in `Sources/Model/Coordinator.swift`.
Without the plugin there are none. A new thread asks it for `coordinatorSetup`, and
once the thread is there, `startCoordinator` makes it one. What waits comes from its `listQueue`, and a
thread's card from its `listDecisions`. For a thread on show whose card isn't in
there, `ThreadBoard` reads the plugin's metadata of that thread, where the plugin
keeps it.

WebKit pauses a page that isn't in sight, as behind the list on an iPhone, and
its cookies with it. `Sources/Model/PageCookies.swift` keeps the list working
meanwhile.
