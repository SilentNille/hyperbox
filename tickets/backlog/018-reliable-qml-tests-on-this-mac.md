# T-018: Reliable QML tests on this Mac

- **Priority**: P0
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-002

## Goal
A failed QML test on this Mac means a real fault.

## Tasks
- [ ] Ignore the macOS line `TSMSendMessageToUIServer: CFMessagePortSendRequest FAILED(-1)` (`NOT_FAILURES` in `tools/hb.py`). The test itself reports nothing: in the T-017 run of 232 tests, 18 of the 52 failed tests printed only this line in their first try (hb.py does not print the retries).
- [ ] Look at the other groups: keyboard focus (tests open real windows that share one focus), no tray or background permission, window size and title bar, killed after 90 s, step timeouts.
- [ ] Fix each test, or mark it `// quarantine: <why>`.

## Done when
- [ ] The tests below pass on this Mac or are marked with a reason.

## Known failures of `main`
Measured 2026-12-27 on unchanged `main` (e37c7cb3 not merged), one test at a time, with `--retry`. Later tickets compare with this list. Only the failures of the branch's run were tried on `main`, so the list can miss some. First error of each:

| Test | First error |
| --- | --- |
| `tst_CalendarPartial` | step 16 (G 3 picks the Work onboarding (the off rows come after the groups)): timed out |
| `tst_CalendarQuickCreate` | step 11 (view keys, scopes and search): Month follows November focus with scoped busy marks across the entire  |
| `tst_CloseQuits` | TSM-only |
| `tst_ComposeQuote` | Tab goes from the text to "•••" |
| `tst_ComposeReplyModes` | TSM-only |
| `tst_ComposeWindowBackground` | TSM-only |
| `tst_ComposeWindowLast` | the test runs with no tray and no background permission |
| `tst_ComposeWindowQuit` | TSM-only |
| `tst_ComposeWindows` | TSM-only |
| `tst_DesktopNotifications` | TSM-only |
| `tst_ExternalDraftDelete` | TSM-only |
| `tst_GmailConnect` | Hide steps keeps the focus |
| `tst_ReaderWindow` | killed: still running after 90 s |
| `tst_ReaderWindowLast` | the test runs with no tray and no background permission |
| `tst_ReaderWindowReply` | step 2 (its window, and the main window on another thread): timed out |
| `tst_ReplyInPane` | step 5 (the caret at the start): timed out |
| `tst_ResponsiveWindow` | page 1 fills the window (524) |
| `tst_RestoreWindow` | restore the position on the test desktop |
| `tst_RowSwipe` | a vertical scroll closes the actions and scrolls the list |
| `tst_SendComposeWindow` | step 22 (nothing shows): timed out |
| `tst_SendWindowReply` | TSM-only |
| `tst_SentView` | step 5 (View opens Sent of its account with a skeleton row on top): timed out |
| `tst_ViewOptions` | step 7 (Shift V opens the popover with the focus on Density): timed out |
| `tst_WindowChrome` | the desktop draws the title bar here: no buttons room |
| `tst_WorkspaceNavigation` | step 9 (reopen Settings by keyboard): Tab navigation did not return keyboard focus to Settings |
| `tst_Settings` | `Classic is the default style`, `Right is the default layout`, with `SearchField.qml:333 QML Kbd: Cannot find member data` (14 of 20 runs) |
| `tst_SignatureWindow` | TSM only; once killed after 90 s; once step 23 timed out |
| `tst_UsageDataSettings` | step 4 (What Hyperbox sends opens the list): timed out |
| `tst_OriginalWindow` | TSM only |
| `tst_SearchOnServerSettings` | TSM only (passed 1 of 2) |

Flaky on `main` (failed, then passed alone): `tst_AiBackendSettings`, `tst_CalendarProductJourney`, `tst_FixFastmail`, `tst_ForwardSlowBody`, `tst_MainMailtoLaunch`, `tst_OriginalWindow`, `tst_SettingsNavigation`, `tst_ThemedMail`.
