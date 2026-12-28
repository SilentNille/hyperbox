# T-012: Extra chat settings

- **Priority**: P2
- **Importance**: Medium
- **Complexity**: M (medium)
- **Depends on**: T-008, T-010

## Goal
The person can adapt Chat in Settings › Appearance.

## Tasks
- [x] Bubbles or flat rows.
- [x] Compact or comfortable spacing.
- [x] Thread panel beside the chat or in full width.
- [x] Show or hide Automated.
- [x] Enter sends, or Enter adds a line.

## Done when
- [x] Each setting works at once, survives a restart and has a test.

## Log
- **Built**: five rows under Mail view, only while it is Chat: Messages (`chatStyle`), Spacing (`chatSpacing`, chats and messages), Thread (`chatThread`), Show Automated (`chatAutomated`), Enter key (`chatEnter`), all in `[appearance]`. The defaults are the look and keys from before. Import and the agents' settings have them too.
- **Enter**: a keymap action `compose.sendWithEnter`, read by the box. It is not a row in Settings › Keyboard, so that Classic's page stays as it is. Not while an input method composes, not for a held key; in the subject it goes to the text. Shift Enter adds a line and Ctrl/Cmd Enter always sends. After a send the keyboard stays in the box, or the next letters would archive or delete mail; Undo is then the button, not Z. Replies in the thread keep Ctrl/Cmd Enter: their editor uses Enter for lists.
- **Automated hidden**: only the section goes. Find a chat, a search and a notification still open such a chat. One that is open when it is turned off closes ("Choose a chat").
- **Badge**: the count of new mail never had automated mail in it (`mailboxes.rs`, `new_since`). The Dock's other choice, all unread mail, still counts it: the person chose to count the whole inbox, and the folders show that mail.
- **Full width**: chats only; the folders keep their layout. Full view is not offered there. With Layout Bottom, "Beside" means below the chat.
- **Checks**: `tst_ChatSettings` (new), `tst_ChatSend`, `tst_ChatTimeline`, `tst_MailView` passed; all tests of the keymap and mcp crates passed; fmt clean. Captures looked at: the settings in light, the flat compact chat in dark. Not run: clippy, the app crate's Rust tests (the import table), the full QML set, Classic compare.
- **To test at the end**: a real input method (Japanese or Chinese: Enter picks the word and does not send; the test only calls the guard); flat rows with own mail, mail on its way, a group, files and a chosen message, in both themes; full width from the chats to Folders and back, in a narrow and a medium window; only automated mail in the store while it is hidden; Classic compare.
- **Final test, 2026-12-28**: flat rows looked at in both themes, also with own mail, a mail on its way and a chosen message (not a group). Small, not fixed: the face of own mail has "Y" (You), that of a mail on its way the first letter of the account's name. Full width from chats to Folders and back passed at 1440, 1000 and 700. Only automated mail while it is hidden: the list says so. Not tested: a real input method.
