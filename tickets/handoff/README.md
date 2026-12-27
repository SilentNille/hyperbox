# Handoff, 2026-12-27

What the first session knew and had not merged. Read only the part for your ticket. Delete a part once it is in the code; delete the folder with the last part. The design is docs/adr/0031.

## State
- Done, merged, pushed: T-001, T-002, T-017.
- T-003: code on `ticket/003-group-mail-into-chats` (branched from the T-017 branch before it was finished: merge `main` into it), commit "WIP". Core and store parts are tested, the app part never compiled.
- T-004 to T-007: `ChatList.qml` and `ChatPane.qml` are drafts in the same WIP commit, never run. Their wiring is `patch_shell.py`, never run in the app.
- T-008 to T-016: not started.

## Running things on this Mac
- `export QMAKE=$HOME/Qt/6.12.0/macos/bin/qmake CARGO_BUILD_JOBS=6 HYPERBOX_CAPTURE_PLATFORM=cocoa` before `hb.py`. No `timeout` command. zsh fails on an unmatched glob.
- A Rust change in the app crate costs a rebuild of `hyperbox-capture` (`cargo build -p hyperbox --bin hyperbox-capture`) before a QML test sees it; the first full build took 3.5 min. A QML change needs no build. New QML files go in `qml_files` and new bridge files in the Rust list of `crates/app/build.rs`.
- Do not edit sources while a build runs.
- **QML tests open real windows here and share one keyboard focus.** Run them one at a time. A test that waits for focus can fail when another window takes it: run it again alone before you believe it, and say so in the Log.
- `hb.py` in an exported copy of `main` still loads the QML of the folder the binary was built in, so it is no baseline for QML.
- Classic baseline captures from unchanged QML: `target/chat-baseline/thread-{dark,light}-classic-right-1440x900.png` (gitignored). Same command: `python3 tools/hb.py capture crates/app/tests/capture/LayoutsApp.qml <dir>/thread-dark-classic-right-1440x900.png 1440 900 dark`.
- `hb.py run` starts `target/debug/Hyperbox Devel.app/Contents/MacOS/hyperbox --demo`; set `HYPERBOX_HOME` to a scratch folder and stop it by that path.
- QML tests and the Rust gate do not pass cleanly on this Mac: see T-018 (known list) and T-019.
- Known flake under load: `hyperbox-store` `a_week_query_over_10_000_items_takes_under_5_ms` (passed 3 of 3 alone).
- `cargo-nextest`, `sccache`, `icu4c` and Qt 6.12.0 are installed.

## The two patch scripts
Run from the repo root. They change files by exact text and stop if a text is not there exactly once. A dry run on a copy of the WIP tree (model first, then shell) applied both. **Neither result has been compiled.**
- `patch_model.py` (T-003, T-006): registers `chat_book.rs` and the two QML files, adds `Opener` and `SqliteStore::openers`, gives `ThreadListModel` a chat view (`setChat`, roles `openerFrom/Email/Date/Text/Own` at the end), and keeps an archived thread in its chat (`act_in_place`).
- `patch_shell.py` (T-004 to T-007): the `mailView` setting (Main, SettingsPages, migrate, mcp) and all of the AppShell wiring; also fixes in ChatList, ChatPane and `chat_book.rs` (`unreadIn`). It calls `Book::unread(key) -> Vec<ThreadId>` (the chat's unread threads), which **still has to be written** in `crates/core/src/chats.rs`.
- The scripts hold several tickets at once. Split the result into the ticket commits, or take T-003 with the whole of `patch_model.py` and T-004 to T-007 on one build, and say so in the Logs.

## T-003
- Chat key: `<account>/p/<sorted emails>` or `<account>/a/<sender>` for automated mail. Mail to oneself is a chat with no people.
- **Bcc is left out on purpose**: a new mail to the group would show hidden recipients. ADR 0031 still says "From, To, Cc, Bcc": correct it.
- The engine's `ThreadsChanged` names only the account, so the book reads one account again, not only changed threads. Correct the ADR ("reads only changed threads again") and the ticket. Add: the timeline is ordered by a thread's newest activity.
- The demo's store is in memory (`service.store_read` gives `None`): fall back to `engine.read`.
- Last results: core `chats` 8 passed, store `chats` 3 passed, after the per-account rewrite.

## T-004 to T-007, decisions in the patch
- `ChatList` takes the sidebar's place and `ChatPane` lies over `ListPane`, whose model, cursor and geometry go on working; both are in Loaders, so Classic makes neither and starts no reads.
- A medium window keeps the chats docked, and the chat and its thread take turns (`chatNarrow`). Compact pages: 0 chats, 1 chat, 2 thread.
- Opening a chat chooses no thread and closes the pane, so E or Delete never hits a thread nobody sees chosen. A click opens the pane, with no pane motion (it would draw list rows).
- A search or its focused field shows the classic list; other mailboxes switch to the folders (`chatFolders`), with a "Chats" button back. The last chat is kept in `window/lastChat`.
- To check: the ADR's read rule, history back and forward, notifications, all three window widths, islands and bottom layouts, focus with F6, leaving Chat gives Classic back.
- Classic must equal the baseline captures.

## Later tickets
- T-008: `Composer` has `newDraftId`, `saveDraft`, `send(key, json)`, `sent`/`refused`, `sendProblems`; `ComposeFlow` has `newMessageTo(address)` and `submit`. The highest risk is mail to the wrong people: test the exact From, To, Cc and subject.
- T-009: ids of threads being sent are filtered by the book in `patch_model.py`, so a new one shows only after the book reads it.
- T-010: a search found no code that sends or asks for read receipts. Incoming `multipart/report` mail is marked automated in `crates/mime/src/automated.rs`; the store keeps no content type, so knowing a read receipt needs the attachment list or the parser.
- T-016: a release build is now the profile `Chat` (own app ID and data, no usage analytics). Velopack's download folder is named after the pack ID `Hyperbox`: a package of this fork needs its own ID. The fork's CI `gate` job wants the original's own runner. Google and Microsoft sign-in need own OAuth client keys, else an app password.
- Issues are turned off on the fork on GitHub, so "Report a problem" opens a page that does not exist until the owner turns them on.
