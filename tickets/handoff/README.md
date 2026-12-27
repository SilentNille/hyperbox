# Handoff, 2026-12-27

What the first session knew and had not merged. Read only the part for your ticket. Delete a part once it is in the code; delete the folder with the last part. The design is docs/adr/0031.

## State
- Done, merged, pushed: T-001, T-002, T-003, T-004, T-017, T-018.
- T-005 to T-007: `ChatList.qml` and `ChatPane.qml` are drafts, compiled into the app but never shown. Their wiring is `patch_shell.py`, never run in the app. Until it is in, Chat shows the same window as Classic.
- T-008 to T-016: not started.

## Running things on this Mac
- `export QMAKE=$HOME/Qt/6.12.0/macos/bin/qmake CARGO_BUILD_JOBS=6` before `hb.py`. Do not set `HYPERBOX_CAPTURE_PLATFORM`: the tests then open real windows and fail (`docs/agents/macos.md`, "QML tests"). No `timeout` command. zsh fails on an unmatched glob.
- A Rust change in the app crate costs a rebuild of `hyperbox-capture` (`cargo build -p hyperbox --bin hyperbox-capture`) before a QML test sees it; the first full build took 3.5 min. A QML change needs no build. New QML files go in `qml_files` and new bridge files in the Rust list of `crates/app/build.rs`.
- Do not edit sources while a build runs.
- `hb.py` in an exported copy of `main` still loads the QML of the folder the binary was built in, so it is no baseline for QML.
- Classic baseline captures from unchanged QML: `target/chat-baseline/thread-{dark,light}-classic-right-1440x900.png` (gitignored). A capture opens at the window size of the one before it (shared home): run it with its own `TMPDIR`. Same command: `python3 tools/hb.py capture crates/app/tests/capture/LayoutsApp.qml <dir>/thread-dark-classic-right-1440x900.png 1440 900 dark`.
- `hb.py run` starts `target/debug/Hyperbox Devel.app/Contents/MacOS/hyperbox --demo`; set `HYPERBOX_HOME` to a scratch folder and stop it by that path.
- The Rust gate does not pass cleanly on this Mac: see T-019. QML tests: the list of what remains is in T-018.
- Known flake under load: `hyperbox-store` `a_week_query_over_10_000_items_takes_under_5_ms` (passed 3 of 3 alone).
- `cargo-nextest`, `sccache`, `icu4c` and Qt 6.12.0 are installed.

## The patch script
`patch_shell.py` (T-005 to T-007) runs from the repo root, changes files by exact text and stops if a text is not there exactly once. A dry run on the tree of T-004 applied it; **the result was never compiled**.
- The setting is in the code (T-004): `AppShell.chatMode` follows it. The patch adds the rest of the AppShell wiring, and fixes in ChatList, ChatPane and `chat_book.rs` (`unreadIn`). It calls `Book::unread(key) -> Vec<ThreadId>` (the chat's unread threads), which **still has to be written** in `crates/core/src/chats.rs`.
- It holds several tickets at once: split the result into the ticket commits, or take T-005 to T-007 on one build, and say so in the Logs.

## What T-003 made for the next tickets
- `ChatBook` (QML): `json` with the three sections, `setView(account, filter, limit)`, `setCurrent(key)` and `currentJson`, `chatOf(thread)`, `loading`, `error`. It reads nothing before the first one is made.
- `ThreadListModel.setChat(key)`: the list shows the chat's threads, with the roles `openerFrom/Email/Date/Text/Own` (the first message). An empty key gives the mailbox back. An archived thread stays in its chat.
- `tst_ChatBook.qml` shows both in use.

## T-005 to T-007, decisions in the patch
- `ChatList` takes the sidebar's place and `ChatPane` lies over `ListPane`, whose model, cursor and geometry go on working; both are in Loaders, so Classic makes neither and starts no reads.
- A medium window keeps the chats docked, and the chat and its thread take turns (`chatNarrow`). Compact pages: 0 chats, 1 chat, 2 thread.
- Opening a chat chooses no thread and closes the pane, so E or Delete never hits a thread nobody sees chosen. A click opens the pane, with no pane motion (it would draw list rows).
- A search or its focused field shows the classic list; other mailboxes switch to the folders (`chatFolders`), with a "Chats" button back. The last chat is kept in `window/lastChat`.
- To check: the ADR's read rule, history back and forward, notifications, all three window widths, islands and bottom layouts, focus with F6, leaving Chat gives Classic back.
- Classic must equal the baseline captures.

## Later tickets
- T-008: `Composer` has `newDraftId`, `saveDraft`, `send(key, json)`, `sent`/`refused`, `sendProblems`; `ComposeFlow` has `newMessageTo(address)` and `submit`. The highest risk is mail to the wrong people: test the exact From, To, Cc and subject.
- T-009: ids of threads being sent are filtered by the book (`sending_ids`), so a new one shows only after the book reads it.
- T-010: a search found no code that sends or asks for read receipts. Incoming `multipart/report` mail is marked automated in `crates/mime/src/automated.rs`; the store keeps no content type, so knowing a read receipt needs the attachment list or the parser.
- T-016: a release build is now the profile `Chat` (own app ID and data, no usage analytics). Velopack's download folder is named after the pack ID `Hyperbox`: a package of this fork needs its own ID. The fork's CI `gate` job wants the original's own runner. Google and Microsoft sign-in need own OAuth client keys, else an app password.
- Issues are turned off on the fork on GitHub, so "Report a problem" opens a page that does not exist until the owner turns them on.
