# T-005: Chat list

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-003, T-004

## Goal
In Chat, the left column lists the chats of the chosen account, newest first.

## Tasks
- [x] Show face, name, last line, time and unread count for each chat.
- [x] Show the sections People, Groups and Automated; Automated starts closed.
- [x] Filter by name or address.
- [x] Mark the account of each chat when all accounts show.
- [x] Keep a way to the normal folders (Drafts, Outbox, Trash).
- [x] States: loading, no mail, no match. Keys: arrows, Home, End, Enter.

## Done when
- [x] A QML test clicks a chat, filters, opens a section and goes to the folders.
- [x] Captures in both themes.
- [x] A change of Mail view in Settings changes what the open window shows, both ways (left open by T-004).

## Log
**What it is**
- `ChatList` takes the sidebar's place, with the sections, a filter ("Find a chat") and all states. A click shows the chat's threads in the normal thread list until T-006 brings the timeline. No thread opens by itself.
- At the foot of the column: "Folders" (in the folders: "Chats"), and the Outbox while it holds mail. Drafts, Trash and the other folders show as in Classic. A key or a notification that goes to another mailbox does the same.
- The last chat opens again after a restart. Without one the window says "Choose a chat".

**Decisions**
- **An unsent reply draft changes nothing in the chat list** (the open point of T-003). Line and time are those of the newest message that was sent or received. A chat that jumps up with "You: …" would say that something was sent. The same holds for a deleted message. The draft stays in its thread and in Drafts. It is in docs/adr/0031.
- Each section shows its newest 20 chats, then "Show more": so Groups and Automated stay near. A filter opens every section.
- A group shows first names, the tooltip shows the full names. The account's dot stands beside the time and not on the face, where it looks like an online sign. It shows only while all accounts show.
- In chat mode the column has its own width (300 px at first, 240 or more). A medium window keeps the chats, and a chat and its thread take turns. A narrow window starts at the chats.
- The pane and the sidebar of Classic are kept while Chat is on, and come back with the folders and with Classic.

**Checks**
- `tst_ChatList` (new) uses the real window in the demo: Classic to Chat to Classic in the open window, sections, filter, no match, no mail, loading, keys, folders, one account, Back, medium and narrow windows. `tst_MailView` opens a chat and a new window in Chat. New Rust tests: `a_chat_names_its_unread_threads`, `an_unsent_answer_and_a_deleted_mail_are_not_the_last_word`.
- Break tests: 16 rules in QML and 4 in Rust, each broken once and seen to fail. Two checks passed at first and were too weak. The stronger one found a real fault: a pane that was closed in Classic came back open. The test of a notification found another one: it opened the chat without its thread. Both are repaired.
- Captures of 16 states, looked at in dark and light (`.agent/captures/005/`, not in git).
- Classic, `LayoutsApp` at 1440x900 against `target/chat-baseline`: 0 different pixels in dark and light.
- fmt passed. clippy on core, store and `hyperbox` (lib, bins, tests) passed with only T-019's `collapsible_if` allowed.
- Rust, core, store, `hyperbox` and keymap: 990 run, 989 passed, 1 failed (`a_huge_file_stops_the_session`, T-019). The QML runner `qml_tests` was left out.
- QML, full run: 371 tests, 368 passed, 3 failed: the quarantined `ComposeCcBcc`, `SettingsSending` and `ThreadFold`. After it only `openChat` changed (the notification, chat mode only): `tst_ChatList` and `tst_MailView` passed again, the full run was not repeated.
- The demo app (`hb.py run`) started with Chat on, kept Classic's look in its settings and stopped cleanly. Nobody clicked in it: no tool on this Mac can. The clicks are synthetic ones on the real window in `hyperbox-capture`.

**Open**
- Not tested: real photos on the faces.
- `patch_shell.py` holds only T-006 and T-007 now. It applies on a copy and both files parse; it was not shown.
