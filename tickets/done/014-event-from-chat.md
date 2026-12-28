# T-014: Calendar event from a chat

- **Priority**: P2
- **Importance**: Medium
- **Complexity**: S (small)
- **Depends on**: T-007

## Goal
A button in the chat starts a calendar event with the chat's people as guests.

## Tasks
- [x] Open the existing event editor with the guests and the chat's account filled in.
- [x] Explain when that account has no calendar.

## Done when
- [x] A QML test checks the guests and the account. Nothing is sent before Save.

## Log
- **Built**: a calendar button in the head of a chat ("New event with this chat"). It opens Calendar's own form for a new event, the same path as "New event" in the command palette: today, 9 to 10, with the chat's people as guests and the main writable calendar of the chat's account. QML only, no key.
- **Guests**: the people that a new mail to the chat goes to (no own address of any account, no doubles); in a merged chat the one address that the box shows. The chips show the address, because a sender writes their own name. No button for Automated, for a chat with oneself and for no-reply addresses.
- **No calendar**: a toast in the chat, with Open Calendar: not connected, not loaded yet, or none that the person can change. No other account's calendar is taken. When Calendar is not ready yet, it opens first and says it there.
- **Decision**: a half-written event from before opens first, with a toast that says to save or close it; the chat's event does not replace it.
- **Checks**: `tst_ChatEvent` passed (group, another account, merged chat, half-written event, Save, Automated, missing calendar); it failed when a merged chat gave its first address in place of the chosen one. `tst_CalendarQuickCreate` passed. Capture looked at in dark, in a small window (`.agent/captures/014/`, not in git). No Rust changed, so nothing was built.
- **To test at the end**: the full QML and Rust runs (`qml_literals` too), clippy, Classic compare; the light theme and the head of a chat in a narrow window with all its buttons; the toasts "not connected" and "not loaded yet"; the button in the first seconds after the start; a real invitation with a test account, which the demo cannot send.
- **Open**: when Hyperbox cannot keep an open draft and the person chooses Keep editing, the next visit to Calendar still opens the event of the chat. Nothing is sent. "New event" of the palette does the same.
- **Final test, 2026-12-28**: fixed: messages moved by one line when a thread page closed in a window that got narrower, because the head has more buttons (`tst_ChatThread` found it). The toast "not connected" and the button right after the start passed. Not tested: the toast "not loaded yet", a real invitation.
