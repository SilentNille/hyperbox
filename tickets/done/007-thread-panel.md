# T-007: Thread panel

- **Priority**: P0
- **Importance**: High
- **Complexity**: M (medium)
- **Depends on**: T-006

## Goal
A click on a chat message opens its replies in the existing thread pane.

## Tasks
- [x] Drive the thread pane from the timeline's current entry.
- [x] Mark the open entry in the timeline.
- [x] Keep Close, Full view, arrow keys and narrow windows working.

## Done when
- [x] A QML test opens, changes and closes a thread, also in a narrow window.

## Log
**What was missing**
Most of it worked since T-006: a click opens the thread, the open message has a ring, and the pages of a medium and a narrow window. New in this ticket:
- J, K and the two arrows of the thread page go down and up on the screen.
- Esc closes the thread beside or under the messages, also from inside the thread.
- The messages go back to their place when the thread under them closes. Before, the chat stayed scrolled (495 px in the test).
- F8, the palette and a layout chosen in Settings open no empty pane while no message is chosen. A pane closes when the last thread of its chat is deleted.
- The way back says "Back to chat". In a narrow window the next one says "Chats".
- Back to an earlier chat shows the message of its open thread, not only the newest ones.
- Full view used in Chat does not change Classic: Classic gets its own full view back.
- Full view in a chat has no pane motion. That motion draws list rows (the decision of T-005 for the pane).

**Decisions**
- **J is down, K is up, on the screen**, in a chat too: J goes to a newer message, as the Down key does. In a chat the newest is at the bottom, so this is the other way in time than in Classic. The Classic keys did not change. The first J or K takes the newest message.
- **Esc closes the thread in a chat.** In Classic it does not, because the pane there is a fixed part of the window. In a chat a message opens it, so Esc goes back, as it does on the thread page.
- **A deleted thread that was open**: the next older one opens in its place, as in Classic, and its message gets the ring. In a medium or narrow window it goes back to the messages. An archived or moved thread stays in the chat and stays open; spam leaves it, as a delete does.
- The ring stays on the message after its thread closes: Enter and F8 open it again.
- Settings has two layouts, Right and Bottom. "Off" is the closed pane (F8) and Full view.

**A fault in shared code**
- A step past the last loaded row went 50 rows too far, because the cursor moved before the list had its new rows. J on the last loaded row in Classic uses the same code. Repaired there.

**Checks**
- New: `tst_ChatThread`, with the clicks and keys on the real window: right, bottom, full view, medium, narrow, a deleted thread, the last thread of a chat, another chat and Back, a step past the loaded messages, Classic and Chat with a thread open. It measures the place of the messages and allows 0.5 px.
- Break tests: 16 rules, each broken once and seen to fail. Two were not seen at first: one test was made stronger, and one line of code was not needed and is gone.
- An archived thread, one moved to another folder and one marked as spam are in the same test.
- fmt passed. clippy on `hyperbox` and `hyperbox-ui` (all targets) passed with only T-019's `collapsible_if` allowed. No Rust code changed.
- Rust, `hyperbox` and `hyperbox-ui`: 679 run, 678 passed, 1 failed (`a_huge_file_stops_the_session`, T-019). The QML runner `qml_tests` was left out.
- QML, full run: 374 tests, 371 passed, 3 failed: the quarantined `ComposeCcBcc`, `SettingsSending` and `ThreadFold`. `tst_ChatThread` then passed 8 of 8 alone.
- Classic, `LayoutsApp` at 1440x900 against `target/chat-baseline`: the files are equal, dark and light.
- 11 captures, looked at (`.agent/captures/007/`, not in git): beside, below and full view, a medium and a narrow window in dark and light, and Islands in dark.
- The demo app (`hb.py run`) started with Chat on, kept Classic's look in its settings and stopped cleanly. Nobody clicked in it. The clicks are synthetic ones on the real window in `hyperbox-capture`.

**Open**
- With another width the lines wrap again, so only the open message keeps its exact place while the pane is beside the messages. When it closes, all are back.
- The warning of T-025 also came when a chat's last thread was deleted after a long chat. The trace is in that ticket. `tst_ChatThread` tests that case first, before the long chat.
