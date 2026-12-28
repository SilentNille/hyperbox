# T-009: Actions and live updates in chats

- **Priority**: P1
- **Importance**: High
- **Complexity**: M (medium)
- **Depends on**: T-007

## Goal
Chats react to read, archive, delete and new mail without a restart.

## Tasks
- [x] Archived threads stay in the chat; deleted threads leave it.
- [x] Add Mark all as read to the chat.
- [x] New mail moves its chat up and does not move the reader's place.
- [x] A notification opens the right chat and thread.

## Done when
- [x] Tests cover each action, undo, and new mail while the person reads older mail.

## Log
- **Was there already** (T-005 to T-007, with tests): archived threads stay, deleted ones leave, new mail keeps the reader's place, a notification opens its chat and thread.
- **Sent mail** (`ChatSends.qml`): a mail from the box shows at the end of its chat when the box lets it go: Sending soon, Sending, Queued, Not sent, Sent. Undo takes it out. The server's copy replaces it in the same turn, found by the engine's match, else by subject and date when the server gave it another Message-ID.
- **Mark all as read**: a button in the chat's head while something is unread. No undo: Classic has none for the read state.
- **Fixed**: Undo of an archive in a chat no longer makes the next new mail move the cursor. Names that differ only by commas, joiners or variation selectors show their addresses.
- **Checks**: new `tst_ChatLive` (sent mail, Undo, one send, never twice; delete and Undo from another chat and of a chat's only thread; Mark all as read) and `tst_ChatSends` (another Message-ID); `tst_Format`, `names::` and `chats::` in core; 10 older chat tests. All passed. Captures in dark and light (`.agent/captures/009/`).
- **Open**: after a restart, a mail that still waits shows only in the Outbox. The chat's line in the list changes when the server's copy comes. A text sent from the full composer shows then, too. A server that keeps no copy: the mail shows until the app closes.
- **To test at the end**: a real Gmail and IMAP account (the mail shows once); a notification clicked right after the start, before the chats are read (it opens the Inbox); offline and refused mail in the chat, in both themes; Undo of an archive, then new mail; Classic compare; full runs and clippy.
- **Final test, 2026-12-28**: full Rust and QML runs show no new failure. Fixed: the toast covered the text of a mail that waits or was refused (`tst_ChatSendOffline` checks it). A notification at the start opened the right chat and thread; offline and refused looked at in both themes. Not tested: a real Gmail or IMAP account.
