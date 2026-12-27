# T-021: Keyboard focus in the app on macOS

- **Priority**: P2
- **Importance**: Medium
- **Complexity**: M (medium)
- **Depends on**: T-018

## Goal
A person on a Mac reaches everything with the keyboard, also with Keyboard navigation off in System Settings (the default).

## What was seen
Found in T-018. The QML tests run offscreen now, where Tab reaches every control, so they do not show this. With `HYPERBOX_CAPTURE_PLATFORM=cocoa` on this Mac:
- Tab reaches text fields only: `tst_ComposeQuote` (Tab from the text to "•••"), `tst_Inputs`, `tst_Keyboard`, `tst_Overlays` (Tab in a dialog), `tst_Feedback`, `tst_WorkspaceNavigation`.
- A popover opened by its key puts the focus on no control, as the app asks Qt for the next Tab stop (`nextItemInFocusChain` in `ViewOptions.qml`, `Popover.qml`, `NavStack.qml`): `tst_ViewOptions` (Shift V).
- A click on a button leaves the focus in the text field. Where the screen then hides the field, it keeps every key. Fixed in T-018 for the calendar's app password; other screens were not searched.

## Tasks
- [ ] Decide what the app does: follow the system setting as native apps do, or let Tab reach every control (`QStyleHints::setTabFocusBehavior`).
- [ ] Give a popover opened by a key a focused control in both cases.
- [ ] Search the screens that hide a focused text field.

## Done when
- [ ] The tests above pass with `HYPERBOX_CAPTURE_PLATFORM=cocoa`, or each has a written reason.

## Log
