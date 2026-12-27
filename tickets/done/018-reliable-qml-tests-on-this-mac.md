# T-018: Reliable QML tests on this Mac

- **Priority**: P0
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-002

## Goal
A failed QML test on this Mac means a real fault.

## Tasks
- [x] Ignore the macOS line `TSMSendMessageToUIServer: CFMessagePortSendRequest FAILED(-1)` (`NOT_FAILURES` in `tools/hb.py`). The test itself reports nothing: in the T-017 run of 232 tests, 18 of the 52 failed tests printed only this line in their first try (hb.py does not print the retries).
- [x] Look at the other groups: keyboard focus (tests open real windows that share one focus), no tray or background permission, window size and title bar, killed after 90 s, step timeouts.
- [x] Fix each test, or mark it `// quarantine: <why>`.

## Done when
- [x] The tests below pass on this Mac or are marked with a reason.

## Known failures that remain
Only the three tests that the original had quarantined before the fork (on Linux too). They fail no run. No test was quarantined in this ticket.

| Test | First error |
| --- | --- |
| `tst_ComposeCcBcc` | step 6 (Z takes it back): timed out |
| `tst_SettingsSending` | step 13 (Make a signature opens the window for the alias): timed out |
| `tst_ThreadFold` | step 15: never became ready |

The list before this ticket (37 failing or flaky tests on `main`) is in this file's git history.

## Log
- 2026-12-27, causes and what was done:
  - The macOS line `TSMSendMessageToUIServer` counted as a failure: ignored by its exact words, in `tools/hb.py` and `crates/app/tests/qml.rs`.
  - Tests opened real windows that share one desktop focus, and Tab skips buttons while the Mac's Keyboard navigation is off. Now `hyperbox-capture` runs tests offscreen on a Mac. Nothing changes on Linux.
  - Seven tests need the GPU, or crash in Qt's software renderer. They have the new mark `// mac-window: <why>` and run in a real window, one at a time: `WindowEdge`, `SendEdge`, `DiscCenterScaled125`, `DiscCenterScaled150`, `SettingsNavigation`, `SentCard`, `SentCardRevisit`. The test host keeps their focus, and keeps them drawing when another window covers them (macOS stops the frames: "the layout never settled"; with an opaque window on top `SentCard` failed before the change and passes after it).
  - Qt's collector drops properties of live objects (QTBUG-152364). It is a fault of the app too. The test host on a Mac collects in one go, so **the tests here do not show it**: T-020.
  - Tests that assumed Linux: key names, no menu bar item, the title bar, a click that gives a button the focus.
  - Tests with a race that a fast Mac shows: `CalendarQuickCreate`, `SendButton`, `GmailSignInOff`, `ReaderWindow`, `RowSwipe`, `ComposeIdentities`.
- Faults of the app, fixed: the swipe back in Settings did nothing in a narrow window (`NavStack`); the calendar's password field kept the focus after it was hidden (`CalendarSetup`); Tab in the booking hours lost its place when the row was locked (`BookingWeek`).
- Faults of the app, not fixed: T-020 (Qt's collector), T-021 (Tab on macOS), T-022 (crash in software drawing).
- Not covered any more by a test here: the system's own file dialog (offscreen, Qt's own dialog opens, as on Linux).
- Checks can fail: a real warning still fails a test, offscreen and in a real window, also a Cocoa warning and another TSM line; the fixes in `BookingWeek`, `CalendarSetup`, `RowSwipe` and `SendButton` were put back once, and their tests failed.
- QML, full run at the end: 368 tests, 365 passed, 3 failed (the quarantined ones above), 304 s.
- QML, five rounds: stopped early because the owner wants the features first. Until then 189 test runs, 0 failed.
- Rust: `fmt` passed. clippy on the app crate passed with `collapsible_if` allowed (T-019). App crate: 676 tests, 675 passed, 1 failed: `a_huge_file_stops_the_session` (T-019). `an_editor_that_hands_off_still_reports_saves_until_stop` failed once in `cargo test` and passed in two runs with nextest.
- Captures: not done. The next UI ticket compares Classic with `target/chat-baseline`.
