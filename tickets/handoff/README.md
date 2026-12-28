# Handoff, 2026-12-27

What the first session knew and had not merged. Read only the part for your ticket. Delete a part once it is in the code; delete the folder with the last part. The design is docs/adr/0031.

## State
- Done, merged, pushed: T-001 to T-007, T-017, T-018.
- T-008: finished on the branch `ticket/008-send-from-chat`, not merged. It waits for a review of one question: can mail go to the wrong people?
- T-009 to T-016: not started.

## Running things on this Mac
- Try the app in Chat, with the demo's mail and no real account (in the project folder; quit with Cmd+Q, a closed window keeps it running):
  `mkdir -p ~/.hyperbox-chat-demo && printf '[appearance]\nmailView=chat\n' > ~/.hyperbox-chat-demo/settings.conf && HYPERBOX_HOME=~/.hyperbox-chat-demo QMAKE=~/Qt/6.12.0/macos/bin/qmake python3 tools/hb.py run`
- `export QMAKE=$HOME/Qt/6.12.0/macos/bin/qmake CARGO_BUILD_JOBS=6` before `hb.py`. Do not set `HYPERBOX_CAPTURE_PLATFORM`: the tests then open real windows and fail (`docs/agents/macos.md`, "QML tests"). No `timeout` command. zsh fails on an unmatched glob.
- A Rust change in the app crate costs a rebuild of `hyperbox-capture` (`cargo build -p hyperbox --bin hyperbox-capture`) before a QML test sees it; the first full build took 3.5 min. A QML change needs no build. New QML files go in `qml_files` and new bridge files in the Rust list of `crates/app/build.rs`.
- Do not edit sources while a build runs.
- `hb.py` in an exported copy of `main` still loads the QML of the folder the binary was built in, so it is no baseline for QML.
- Classic baseline captures from unchanged QML: `target/chat-baseline/thread-{dark,light}-classic-right-1440x900.png` (gitignored). A capture opens at the window size of the one before it (shared home): run it with its own `TMPDIR`. Same command: `python3 tools/hb.py capture crates/app/tests/capture/LayoutsApp.qml <dir>/thread-dark-classic-right-1440x900.png 1440 900 dark`.
- `hb.py run` starts `target/debug/Hyperbox Devel.app/Contents/MacOS/hyperbox --demo`; set `HYPERBOX_HOME` to a scratch folder and stop it by that path.
- The Rust gate does not pass cleanly on this Mac: see T-019. QML tests: the list of what remains is in T-018.
- Known flake under load: `hyperbox-store` `a_week_query_over_10_000_items_takes_under_5_ms` (passed 3 of 3 alone).
- `cargo-nextest`, `sccache`, `icu4c` and Qt 6.12.0 are installed.

## What T-006 made for the next tickets
- `ChatPane.qml` lies over `ListPane`, whose model, cursor (`list.currentIndex`) and geometry go on working. In `AppShell`: `chatActive` (the messages show; false in a search), `chatPane`, `focusList(reason)`, `focusSearch()`, `revealRow(row)`.
- `showNewest()` goes to the newest message. A message in `sendRows` shows its state in the place of the last reply's time.
- `hold()` and `release()` keep the messages in place when rows change: a new part that changes the height of an entry needs `hold()` first.
- `ChatPane` marks the chosen message (`current`).
- T-009: "Mark all as read" has no button yet. `for (const id of JSON.parse(root.chatList.book.unreadIn(root.chatKey))) MailService.setUnread(id, false)` does it. The refresh button of the list is not in the chat's head.
- `HYPERBOX_DEMO_LONG_CHAT=1`: the demo's chat with Lina has more than 100 threads, and there is a group of four (`// env:` in a QML test).

## What T-005 made for the next tickets
- `AppShell`: `chatsShown`, `chatKey`, `chat` (the chosen chat or null, at once after a click), `chatAccount`, `chatList` (`nameOf(chat)`), `openChat(key, thread)`, `showChat(key)`, `showFolders(shown)`. With no chat chosen the model gets the key `none`, or it would show the Inbox.
- `applyChats` keeps Classic's pane and sidebar in `windowSettings.classicLook` and gives them back.
- `tst_ChatList` walks through all of it; `crates/app/tests/capture/ChatsApp.qml` takes its states by file name.

## What T-003 made for the next tickets
- `ChatBook` (QML): `json` with the three sections, `setView(account, filter, limit)`, `setCurrent(key)` and `currentJson`, `chatOf(thread)`, `loading`, `error`. It reads nothing before the first one is made.
- `ThreadListModel.setChat(key)`: the list shows the chat's threads, with the roles `openerFrom/Email/Date/Text/Own` (the first message). An empty key gives the mailbox back. An archived thread stays in its chat.
- `tst_ChatBook.qml` shows both in use.

## What T-007 made for the next tickets
- Pages of a narrow window: 0 chats, 1 chat, 2 thread. In a medium window (`chatNarrow`) the chat and its thread take turns.
- `closePane()` and `openReader()` keep the messages in place. In a chat they run with no pane motion (it would draw list rows).
- `next()` and `previous()` go down and up on the screen; `stepNewer()` and `stepOlder()` go in time.
- `paneOpens` is false while no message is chosen in a chat: nothing then opens an empty pane.
- `tst_ChatThread` has helpers to measure places (`note`, `still`, `openedStill`).

## What T-008 made for the next tickets
- `ChatBox.qml` (the box, in `ChatPane.footer`) shows what `ChatDrafts.qml` holds: one composition for each chat key, `compose.chats.states`. `AppShell.chatBox` is the box, null without a chat.
- `Chat.to` and `Chat.from` (`crates/core/src/chats.rs`) are who a new mail goes to and is from. `closed` (`chat_book.rs`) is why the box is off.
- A sent mail shows in the chat when the server's copy is there. Until then the pill and the Outbox show it (T-009 can add it to the messages).
- Toasts sit over the messages of a chat, above the box.

## Later tickets
- T-009: ids of threads being sent are filtered by the book (`sending_ids`), so a new one shows only after the book reads it.
- T-010: a search found no code that sends or asks for read receipts. Incoming `multipart/report` mail is marked automated in `crates/mime/src/automated.rs`; the store keeps no content type, so knowing a read receipt needs the attachment list or the parser.
- T-016: a release build is now the profile `Chat` (own app ID and data, no usage analytics). Velopack's download folder is named after the pack ID `Hyperbox`: a package of this fork needs its own ID. The fork's CI `gate` job wants the original's own runner. Google and Microsoft sign-in need own OAuth client keys, else an app password.
- Issues are turned off on the fork on GitHub, so "Report a problem" opens a page that does not exist until the owner turns them on.
