# T-013: Merge contacts

- **Priority**: P2
- **Importance**: Medium
- **Complexity**: M (medium)
- **Depends on**: T-009

## Goal
Several addresses of one person can share one chat, in one account.

## Tasks
- [x] Add Merge with… and Separate to the chat's menu.
- [x] Keep the merge in the settings; never change mail.
- [x] Ask which address to write to, starting with the last one used.

## Done when
- [x] Tests cover merge, separate, restart and sending from a merged chat.

## Log
- **Built**: a menu (⋯) in the head of a chat with one person: Merge with… (the palette of Move to folder, with the address before the name) and Separate. `core/merges.rs` keeps the sets in `appearance/chatMerges` by account id and address; the book gives a set one key, so the list, the unread count, Mark all as read, live updates and the partial read of T-015 are the same code. No mail, store or contract change.
- **Sending**: exactly one address, by default the one of the newest thread. The box always shows it and has a menu to change it. It stays while the keyboard is in the box or a text is there. A text and its draft carry the key of their address, so they stay with it after Separate, a restart and another merge.
- **Decisions**: "the last one used" goes by the first mail of the newest thread, as chats do; a reply from her other address in that thread does not change it. Before the first letter, From is the account's address that this contact knows; a later change of the address leaves From as shown. Two texts in one merged chat: the older one shows, the other waits in Drafts until the chat opens again. Separate takes all addresses of the chat apart at once.
- **Not there before, so not here**: chats have no mute and no archive for a whole chat; archive works for each thread of the merged chat, as before.
- **Checks**: core 19 of 19 (merge, separate, chain, loop, broken value, partial read = full read). `tst_ChatMerge` passed: merge, new mail while writing, choice of the address, a reply, restart, Separate, two texts; four sent mails read back from the demo server's copy, each to the one right address. The 8 other tests of the chat's sends, drafts, replies and list passed. `chat_book` and settings tests of the app: 21 of 21. Capture looked at in dark (`.agent/captures/013/`, not in git).
- **To test at the end**: the full Rust and QML runs, clippy, Classic compare; the light theme and the narrow window; the picker with a very long address (its middle is cut, its end shows); a merge on a store file (the demo reads everything again each time); archive and Mark all as read in a merged chat by hand.
- **Open**: a Hyperbox file does not carry merges to another computer.
- **Final test, 2026-12-28**: fixed: with two saved texts for one address, the second came into the box right after a send and could go out by mistake; it stays in Drafts now (`tst_ChatTwoTexts`). On a store file passed: merge, archive with Undo, Mark all as read, draft, restart, Separate. A very long address shows in full in the box and the head, and is cut in the middle in the picker.
