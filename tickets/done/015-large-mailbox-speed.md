# T-015: Speed with a large mailbox

- **Priority**: P1
- **Importance**: Medium
- **Complexity**: M (medium)
- **Depends on**: T-009

## Goal
Chat mode stays quick with 100,000 messages.

## Tasks
- [x] Measure the first load, a chat change and an update after new mail on a made-up store.
- [x] Fix what is slower than the limits.

## Done when
- [x] Off the GUI thread: first load under 1 s, chat change under 50 ms, update under 50 ms. Results are in the log.

## Log
- **Measurement**: `cargo test --release -p hyperbox-store --test speed chats_with -- --ignored --nocapture` (`HYPERBOX_SPEED_CHATS_DB=<file>` keeps the store). One made-up account, 100,000 messages, 5,600 chats, the largest with 1,955 threads; groups, 40 % automated threads, some read receipts and Trash. It calls the same store and grouping code as the app, without the JSON for QML and without Qt. Release build on this Mac. No other cargo process ran in the runs after the change; before the change two runs of this same test overlapped, except for the first load of 357 ms.
- **Before, after** (range of the runs): first load 357 to 368 ms, now 312 to 389 ms (limit 1 s). Chat change 35 ms measured with one read of the chat; the list reads it twice, so about 68 ms (calculated), now 15 to 20 ms with both reads. Update after a new mail 352 ms, now 35 to 44 ms, nearly all of it the grouping.
- **T-010 and T-011**: cleaning the lines is 115 ms of the first load; an update now cleans only the changed threads. The receipt filter was not measured alone: the whole read with it is 140 to 215 ms.
- **Changed**: the engine's store connection notes the threads it writes (`crates/store/src/changed.rs`, in memory, a SQLite hook), and the chats read only those again. More than 5,000 at once, a changed account or a folder that becomes Trash or goes: everything is read again. The book keeps the key of each thread's chat. A chat change or a filter does not group again. No index, no schema change.
- **GUI thread**: no store read or grouping runs there. It asks the book for one chat (about 0.5 ms, was 25 ms) and no longer waits while the chats are grouped. It can wait about 25 ms once, while a full read goes into the book.
- **Not in the numbers**: the pauses the app makes on purpose before an update (30 ms, and 200 ms between two).
- **Checks**: 25 core and store tests with the new one (partial read gives what a full read gives, after new mail, read, merge, move to Trash, delete, folder role), 35 app tests, `tst_ChatBook`, `tst_ChatList` passed; clippy of core and store clean.
- **To test at the end**: the app on a store file (the demo always reads everything, so the partial read ran only in the store test and the measurement): new mail, read, archive, delete and a new account show in the chats at once; Classic compare; the update time on the friend's slower computer, as 44 of 50 ms is a small margin.
- **Final test, 2026-12-28**: new test `the_chats_of_a_store_file_follow_every_change`: in the app's own path the chats are the same as after a full read, after new mail, read, archive, delete, Undo, Spam, merge, Separate, a new account and one that goes. Measured again with 100,000 messages: load 290 ms, chat change 17 ms, update 33 ms. A store, a draft, a queued mail and settings made by `main` open unchanged. Not tested: a slower computer.
