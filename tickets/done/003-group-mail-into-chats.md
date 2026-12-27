# T-003: Group mail into chats

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-002

## Goal
Hyperbox can list the chats of each account and the threads of each chat.

## Tasks
- [x] Read the first message, state and newest message of each thread in `crates/store/src/chats.rs`, outside the `Store` contract, as `contacts.rs` does.
- [x] Make the chat key from the account and the people on the thread's first message, without the account's own addresses and aliases.
- [x] Sort each chat into People, Groups or Automated.
- [x] Leave out threads that are only in Trash or Spam, and threads that hold only drafts.
- [x] Read only the accounts with changed mail again after a sync (the engine's event names no thread).

## Done when
- [x] Tests cover: one person, a group, own alias, mail to oneself, no recipient, a reply that adds a person, automated mail, Trash and Spam, two accounts with the same contact.
- [x] The demo store and a store file give the same chats.

## Log
- 2026-12-27, decisions:
  - Bcc is not part of a chat's people: a new mail to the chat would show a hidden recipient. ADR 0031 corrected.
  - The task said "only changed threads": the engine's `ThreadsChanged` names only the account, so the book reads that account again, at most once in 230 ms.
  - A chat's line comes from its newest thread; the thread's id breaks a tie.
  - A deleted mail with an unsent draft of an answer is in no chat. The demo's way to read showed it, the store file's did not: fixed, with a test.
  - The model part of T-006 came along, because it gives "the threads of each chat": `ThreadListModel.setChat` and the roles of the first message. An archived thread stays in its chat.
  - `ChatList.qml` and `ChatPane.qml` are compiled into the app, but nothing shows them yet. Classic makes no `ChatBook`, so it reads nothing more.
- Open, for T-005 and T-009: an unsent draft of an answer that is a thread's newest message gives the chat its line and time, as in the classic list. T-005 decided it: the draft changes neither.
- Tests, last run on the final code (after it only a comment changed):
  - `fmt` passed. clippy of core, store and app: stops at `collapsible_if` in `crates/desktop` (T-019), passes with that lint allowed.
  - Rust, core, store and app: 920 tests, 918 passed, 1 failed (`a_huge_file_stops_the_session`, T-019), 1 timed out: `qml_tests`, which runs every QML test and hit nextest's limit of 120 s. The QML run below takes its place.
  - QML, full run: 369 tests, 366 passed, 3 failed: the quarantined `ComposeCcBcc`, `SettingsSending`, `ThreadFold`. `BookingResumeFlow` failed once in the `qml_tests` that was cut off, and passed in the full run (T-019).
  - New: `tst_ChatBook`, 2 Rust tests in the app, 4 in the store, 8 in core. The code was broken on purpose for the rules they check (own addresses, people, account, section, names, Trash, Spam, drafts, order, limit, new reads, first message): a test failed each time.
- Classic captures, `LayoutsApp` at 1440x900 against `target/chat-baseline`: dark and light have 0 different pixels. The baseline shows the mail view only. The three places that T-018 changed (Settings' `NavStack`, `CalendarSetup`, `BookingWeek`) are not in it, so they have **no compared capture**; their QML tests pass.
- Not done: the app was not started by hand. Nothing of this ticket is visible before T-004 and T-005.
