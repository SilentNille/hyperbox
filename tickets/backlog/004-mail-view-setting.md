# T-004: Classic or Chat setting

- **Priority**: P0
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-002

## Goal
Settings › Appearance has Mail view: Classic (default) or Chat.

## Tasks
- [ ] Add `mailView` to the appearance settings in `Main.qml` and a choice in `SettingsPages.qml`.
- [ ] Give `AppShell` a `chatMode` property.
- [ ] Include the setting in export, import and the agent settings, as `readingPane` is.

## Done when
- [ ] The choice survives a restart and changes the window without one.
- [ ] A QML test changes the setting both ways.
- [ ] With Classic, captures equal the baseline.

## Log
