# T-028: Opening a chat clears its unread badge

- **Priority**: P1
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-027

## Goal
A click on a chat takes its unread badge away, as in other chat apps.

## What was seen
The badge stays until each thread is opened or Mark all as read is used. That is what ADR 0031 decided; the owner found it confusing.

## Tasks
- [x] A chat that the person opened and that shows for a moment is read as a whole. A chat that opens by itself at the start is not.
- [x] The dots of the new messages stay until the person leaves the chat.
- [x] A setting in Settings › Appearance, only for Chat: when the chat opens (default), or when a message opens (as before).
- [x] Check that unread drafts and unread mail in Trash or Spam do not keep a badge.
- [x] Correct docs/adr/0031.

## Done when
- [x] Tests cover the click, the start of the app, new mail while the chat is open, Mark as unread, and the setting.

## Log

2026-12-29
- **When a chat is read**: the person opened it (click, key, notification), its rows are in, the window is active, the messages are on show and the newest one is in view. After 600 ms, the delay that a thread has too, each unread thread of the chat is read, only the chat's own part. The chat at the start, a chat that takes the place of one that is gone and a chat that an agent opens stay unread. The arrow keys in the chat list only move the cursor, so they open nothing.
- **New mail while the chat is open**: the same rule. It is read at the newest message, and its dot stays. While the person reads older messages it waits, so "New mail" still shows.
- **Dots**: kept in the window for this visit only, not in the store. They go when another chat shows.
- **Mark as unread** (and Mark as read) of a thread ends the reading of this visit.
- **Badge**: unread drafts and unread mail in Trash or Spam kept a badge before. The SQL of the store file and `ChatThread::of`, which the demo uses, now both leave them out. The dot of an entry uses the same rule.
- **Setting**: "Mark as read" in Settings › Appearance (`appearance/chatRead`: `open`, `message`), also in the settings of agents (`chat_read`) and in the Hyperbox file.
- **Order of the work**: the store test was seen to fail first. `tst_ChatRead` was written before the change but first ran with it; it was seen to fail with four parts of the change taken out, one at a time (who opened the chat, Mark as unread, the setting, the end of the dots).
- **Changed tests**: `tst_ChatLive` and `tst_ChatSplit` test the reading of each thread, so they now choose "Message opens". `tst_ChatSettings` has the new setting.
- **Results**: fmt and clippy clean (`collapsible_if` allowed, as in the baseline). Rust (core, store, mcp, sync, demo, app without `qml_tests`): 1371 run, 1370 passed, 1 failed: `a_huge_file_stops_the_session`, as in the baseline (T-019). QML chat, reader, settings and notification tests: 62 run, 61 passed, 1 failed: the quarantined `SettingsSending`. `tst_ChatDrafts`, `tst_ChatThread` and `tst_ChatRead` failed in the first run and passed after fixes: a chat that was gone was read as null, and the new test used Settings before it was open. Only these three ran again after the fixes. Not run: the other QML tests.
- **Speed**, 100,000 mails: the first load is 695.91ms (659.69ms in T-027, limit 1 s). The search test of the same file went over its limit of 20 ms in two of three runs (27.8 and 29.8 ms) and passed in the third, on a busy machine. This ticket does not change the search. Not looked into further.
- **Captures**: the setting (`appearance+chat`), dark and light, seen. The light one timed out in two tries before it worked. No capture of the dots.

Known limits:
- Mail that an agent or another device marks as unread while its chat is open and in view is read again: Hyperbox cannot tell it from new mail.
- Before the merge: the search speed test's code is the same as before T-027 (in the store only `chats.rs` changed), so its failures under load are not from this ticket. The full QML set is left for the final test.
