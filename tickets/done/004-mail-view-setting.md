# T-004: Classic or Chat setting

- **Priority**: P0
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-002

## Goal
Settings › Appearance has Mail view: Classic (default) or Chat.

## Tasks
- [x] Add `mailView` to the appearance settings in `Main.qml` and a choice in `SettingsPages.qml`.
- [x] Give `AppShell` a `chatMode` property.
- [x] Include the setting in export, import and the agent settings, as `readingPane` is.

## Done when
- [x] The choice survives a restart and changes the window without one.
- [x] A QML test changes the setting both ways.
- [x] With Classic, captures equal the baseline.

## Log
- The setting is `appearance/mailView` (`classic`, `chat`), a group of its own in Settings › Appearance. An unknown value is Classic. Agents have it as `mail_view`. It is not in the usage data: that schema belongs to the original's server.
- **The first box stays open, for one half.** The choice survives a restart, and it reaches the open window at once (`AppShell.chatMode`). But nothing uses `chatMode` yet: with Chat, the window looks as with Classic and works. T-005 fills it and has this check in its list.
- Restart: five processes on one profile. A click on Chat, a new process starts in Chat, a click on Classic, a new process starts in Classic, Chat again. Then the demo app (`hb.py run`) opened that profile, kept `chat` in the file and showed the mail. The clicks were synthetic clicks on the real window in `hyperbox-capture`; nobody clicked in the demo app, because no tool on this Mac can.
- `tst_MailView`: both ways, the settings file, an unknown value, a thread opened in Chat, a new window. Four breaks of the code each made it fail. The Rust tests of import and of the agent settings hold the new key; those two were not broken on purpose.
- Captures of Settings in dark and light, 1440 and 720 wide, looked at. Classic, `LayoutsApp` at 1440x900 against `target/chat-baseline`: 0 different pixels in dark and light.
- fmt passed. clippy on `hyperbox` and `hyperbox-mcp` stops at T-019's `collapsible_if` in `hyperbox-desktop`; with only that lint allowed, lib, bins and tests pass (examples and benches not checked).
- Rust, `hyperbox` and `hyperbox-mcp`: 720 run, 719 passed, 1 failed (`a_huge_file_stops_the_session`, T-019). `qml_tests` was left out.
- QML, full run: 370 tests, 365 passed, 5 failed. Three are the quarantined ones. `tst_Updates` failed once under load and passed 6 of 6 alone. `tst_ReaderWindow` is flaky on `main` too (3 of 12 failed there, 1 of 12 on this branch): T-024.
- The T-004 part is out of `patch_shell.py`; the rest still applies in a dry run on a copy (not compiled).
- T-005 closed the first box: `tst_ChatList` changes Mail view in Settings and sees the open window change, both ways.
