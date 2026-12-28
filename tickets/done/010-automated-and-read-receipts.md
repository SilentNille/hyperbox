# T-010: Automated chats and read receipts

- **Priority**: P1
- **Importance**: High
- **Complexity**: M (medium)
- **Depends on**: T-005

## Goal
Machine mail stays apart, and read receipts never bother anyone.

## Tasks
- [x] Give each automated sender one chat in the Automated section.
- [x] Leave incoming read receipts out of chats; they stay in the normal folders.
- [x] Add a test that fails if Hyperbox writes a read-receipt request or answer.

## Done when
- [x] Tests cover a receipt, a delivery failure (must stay visible) and a normal automated mail.

## Log
- **Was there already** (T-003): machine mail has one chat for each sender, in Automated.
- **Read receipts**: a mail is one when it is automated and its parts are a `message/disposition-notification` and at most a copy of the mail. Any other part, above all `message/delivery-status`, makes it a mail to show. The rule is `read_receipt` in `crates/core/src/chats.rs`, and the same in SQL in `crates/store/src/chats.rs`.
- A receipt alone makes no chat. In the thread of your own mail it changes no line, time, order, number of replies or unread state, and the thread pane of a chat leaves it out, so Reply never answers it. The normal folders and Classic show it as before.
- **No migration**: the store already keeps the types of the parts, so receipts in existing mailboxes are found too.
- **Checks**: `crates/store/src/tests/receipts.rs` (receipt, delivery failure and unclear reports, automated mail) 3 of 3, chat tests of the store 5 of 5, `no_mail_asks_for_a_read_receipt_or_is_one` in mime, `tst_ChatThread` passed. The app builds. No capture: nothing new to see.
- **Open**: a receipt shows in chats until its body is downloaded (new mail: at once; old mail: in the background), because the headers alone are not kept. A receipt still gives a notification. One that you did not open in a folder stays unread there.
- **To test at the end**: a real receipt and a real delivery failure (Outlook, Gmail, Apple Mail); the timeline and the pane of a thread with a receipt (no QML test has one); a signed or decorated receipt shows as a mail; the time of the first read of the chats with a large mailbox (T-015).
- **Final test, 2026-12-28**: on a store file, a receipt shows in no line, count or thread pane of a chat, and a delivery failure shows. First read of 100,000 messages 290 ms. Not tested: real receipts and failures of Outlook, Gmail and Apple Mail, a signed receipt.
