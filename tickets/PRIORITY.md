# Ticket priority

Work from top to bottom. The status is the folder a ticket is in, so it is not repeated here.

- **Priority**: P0 is needed for a first usable chat mode, P1 for daily use, P2 is comfort.
- **Complexity**: S is a small change in a few places, M touches several parts, L is a new part or carries risk.

| # | Ticket | Title | Priority | Importance | Complexity | Depends on | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | T-001 | Ticket folders and agent rules | P0 | High | S | - | Everything else is tracked with it. |
| 2 | T-002 | Build and run the demo on this Mac | P0 | High | M | T-001 | No other ticket can be checked without it. |
| 3 | T-017 | No updates from the original | P0 | High | S | T-002 | An update from the original would remove chat mode. |
| 4 | T-018 | Reliable QML tests on this Mac | P0 | High | S | T-002 | Without it a failed test says nothing. |
| 5 | T-003 | Group mail into chats | P0 | High | L | T-002 | The core of chat mode; mistakes here show everywhere. |
| 6 | T-004 | Classic or Chat setting | P0 | High | S | T-002 | Lets everyone go back to the current app at any time. |
| 7 | T-005 | Chat list | P0 | High | L | T-003, T-004 | First visible part of chat mode. |
| 8 | T-006 | Chat timeline | P0 | High | L | T-005 | The main screen of chat mode. |
| 9 | T-007 | Thread panel | P0 | High | M | T-006 | Completes the Discord-like flow. |
| 10 | T-008 | Send from chat | P0 | High | L | T-007 | Risk: mail to the wrong people. Needs the most careful tests. |
| 11 | T-009 | Actions and live updates in chats | P1 | High | M | T-007 | Needed for daily use. |
| 12 | T-010 | Automated chats and read receipts | P1 | High | M | T-005 | A direct complaint of the friend. |
| 13 | T-011 | HTML mail quality | P1 | High | L | T-006 | A direct complaint of the friend. Can grow: fix the worst cases only. |
| 14 | T-015 | Speed with a large mailbox | P1 | Medium | M | T-009 | The original is fast; chat mode must stay so. |
| 15 | T-016 | Linux build for the friend | P1 | High | L | T-010, T-017 | Without it the friend cannot try it. |
| 16 | T-012 | Extra chat settings | P2 | Medium | M | T-008, T-010 | We do not know the friend's taste, so the main choices are settings. |
| 17 | T-013 | Merge contacts | P2 | Medium | M | T-009 | Fixes grouping when one person has several addresses. |
| 18 | T-014 | Calendar event from a chat | P2 | Medium | S | T-007 | The calendar exists; this joins it to the chat. |
| 19 | T-027 | Mail of unrelated people never shares a chat | P0 | High | L | T-009, T-013 | Seen with real mail. Mail could go to the wrong person. |
| 20 | T-028 | Opening a chat clears its unread badge | P1 | High | S | T-027 | The owner found the badge confusing. |
| 21 | T-026 | A draft that another device sent can be sent again | P1 | High | M | T-008 | The people get the mail twice. In Classic too. |
| 22 | T-020 | Qt's collector drops state of live controls | P1 | High | S | T-018 | A real fault in the app: a setting shows no value. Needs a decision of the owner. |
| 23 | T-029 | Pin, rename and own sections | P1 | High | M | T-027 | Grouping matters most to the friend. |
| 24 | T-030 | Advanced grouping | P2 | Medium | L | T-029 | Out of the way for everyone else. |
| 25 | T-019 | The Rust gate passes on this Mac | P1 | Medium | S | T-002 | Found while T-017 was checked. |
| 26 | T-021 | Keyboard focus on macOS | P2 | Medium | M | T-018 | Tab skips buttons with the Mac's default setting. |
| 27 | T-022 | Crash in software drawing | P2 | Low | S | T-018 | Only where the graphics do not start. |
| 28 | T-023 | Settings choices follow a change from elsewhere | P2 | Low | S | T-004 | Found while T-004 was tested. |
| 29 | T-024 | Three flaky QML tests | P2 | Low | S | T-018 | Found while T-004 was checked. |
| 30 | T-025 | Flaky warning in tst_ChatList | P2 | Low | S | T-005 | Found while T-006 was checked. |
