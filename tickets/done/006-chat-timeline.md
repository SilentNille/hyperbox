# T-006: Chat timeline

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-005

## Goal
The middle column shows the threads of the chosen chat as chat messages, oldest at the top.

## Tasks
- [x] Let `ThreadListModel` list the threads of one chat.
- [x] Show sender, time, subject, preview, files and the number of replies for each thread.
- [x] Put your own mail on the right, and separate days.
- [x] Start at the newest message and load older ones on scroll.

## Done when
- [x] Rust tests cover the chat view of the model and its paging.
- [x] A QML test opens a chat and loads older mail.
- [x] Captures in both themes.

## Log
**What it is**
- `ChatPane` lies over the thread list and shows the chosen chat: face, name, time, subject, preview, files and "N replies" of each thread. Your own mail is on the right, a line separates the days, the newest is at the bottom.
- A click, or Enter, opens the thread in the existing reader. A right click shows the same menu as in the list. The search button opens the search over all mail, Esc comes back.
- Older mail loads one screen before its place shows. Scrolled up, a button "Newest" goes down again; it says "New mail" when some came.
- States: loading, empty, an error, and the banner of an account that cannot sync.

**Decisions**
- Your own messages have no face: the side and the color say it.
- The files of the first message are a new role (`openerFiles`). More than four show as three and "+N files". The files of the replies show only as a paper clip.
- An entry stands at the date of its newest message (docs/adr/0031). When the first message is from another day, its time says that day.
- The preview is the store's text of 200 characters. A longer one ends at a whole word.
- The demo's own mail did not change. `HYPERBOX_DEMO_LONG_CHAT=1` adds a chat of more than 100 threads and a group of four, all example.com.
- The shell's part of `patch_shell.py` is in the code, the script is deleted. "Mark all as read" waits for T-009 (`tickets/handoff/README.md`).

**Nothing moves while a person reads**
- `tst_ChatTimeline` measures each message on screen: 90 steps up through all pages and 90 down, a message under the view that is deleted and comes back, a reply that moves an old thread to the newest and is taken back, another width and another height. It allows 0.5 px.
- It found five faults, all repaired: late heights of reused entries, day lines that came late, a list that moved by 252 px when a thread went back, file names that gave a message the width of an earlier one, and a lower pane that hid the message just clicked.
- The captures found one more: the offline banner never showed in a chat. The reasons are in `docs/agents/qml.md`, "Lists".

**Checks**
- New: `tst_ChatTimeline`, `tst_ChatMessages` and the Rust test `a_chat_comes_in_pages_without_a_gap_or_a_double`. `tst_ChatList` and `tst_MailView` now click in the chat.
- Break tests: 13 places in QML and 2 in Rust, each broken once and seen to fail. Two QML breaks passed at first; the tests were made stronger.
- fmt passed. clippy on core, store, demo and `hyperbox` (all targets) passed with only T-019's `collapsible_if` allowed.
- Rust, core, store, demo and `hyperbox`: 942 run, 941 passed, 1 failed (`a_huge_file_stops_the_session`, T-019). The QML runner `qml_tests` was left out.
- QML, full run: 373 tests, 370 passed, 3 failed: the quarantined `ComposeCcBcc`, `SettingsSending` and `ThreadFold`. It covers the notification fix at the end of T-005, which came after that ticket's full run.
- Classic, `LayoutsApp` at 1440x900 against `target/chat-baseline`: 0 different pixels in dark and light.
- 24 captures, looked at (`.agent/captures/006/`, not in git): dark and light, the three styles, the reader beside and below, a medium and a narrow window, a group, an automated sender, long and missing subjects, many files, loading, empty, offline, hover and keys.
- The demo app (`hb.py run`) started with Chat on and stopped cleanly. Nobody clicked in it. The clicks are synthetic ones on the real window in `hyperbox-capture`.

**Open**
- The offline, loading, empty and error states were set by hand in the tests and captures: the demo has no chat that goes offline.
- J and K go through the list from the top, so J goes to an older message, up in the chat. T-007 decides.
- Not tested: real photos on the faces, the full view from a chat.
- `tst_ChatList` fails in about 1 of 11 runs on a warning of Qt, also before this ticket: T-025.
