# T-030: Advanced grouping

- **Priority**: P2
- **Importance**: Medium
- **Complexity**: L (large)
- **Depends on**: T-029

## Goal
More control over grouping for those who look for it, out of the way for everyone else.

## Tasks
- [x] Rules: everyone from a domain goes to a section.
- [x] Merge one person across accounts. The box names the account that it sends from.
- [x] Move one thread to another chat, and back.
- [x] Mark a sender as automated or as a person.
- [x] Put these in a closed part of Settings › Appearance, with a switch that shows a grouping button over the chat list.
- [x] A Hyperbox file carries the merged chats too, as it does `appearance/chatArrangement`.

## Done when
- [x] Tests cover each one, a restart, and who a mail goes to after it.

## Log

2026-12-29
- **Switch**: Settings › Appearance › Grouping (closed), `appearance/chatTools`, off at first. It shows the grouping button over the chats (the menu of the open chat) and the further choices in the menus. Choices stay in effect when it is off. Settings lists rules and marks, each with a remove button.
- **Mark**: Mark as automated or Mark as a person, in the menu of a chat with one sender.
- **Rule**: Everyone from a domain…, when all people of the chat are from it. A place chosen by hand for one chat wins.
- **Merge across accounts**: Merge with… lists the other accounts too. The box names the address, the own address and the account.
- **Move a thread**: Move to another chat… and Move back to its chat in the menu of a thread, with Undo. Chats of the same account only. The entry says which chat it is from.
- **Who gets the mail**: a new mail goes to one address of a merged chat, from the account of that address. The people of a moved thread are never recipients of the chat that it shows in. A reply goes to the people of its own thread, from the account of its mail. The tests read this from the server's copies, before and after each action, after a restart and after the way back.
- **Kept in** `appearance/chatMerges` (merges, marks, moves) and `appearance/chatArrangement` (rules). No contract or schema change. A Hyperbox file carries all but the moves: a thread has another id on another computer.
- **Found on the way**: a thread moved right after a reply stayed on the old chat's timeline, because the send was still known there. Fixed in `thread_list_model.rs`.
- **Tests**: new `tst_ChatTools`, `tst_ChatAcross`, `tst_ChatMove`, `tst_ChatGrouping`; `tst_ChatSplit` moves one part of a shared thread; new tests in `merges.rs`, `chats.rs`, `arrange.rs`, `chat_book.rs` and the Hyperbox file. Each rule was broken once and a test failed.
- **Results**: fmt and clippy clean (`collapsible_if` allowed). Rust (core and app without `qml_tests`): 777 run, 776 passed, 1 failed: `a_huge_file_stops_the_session`, as in the baseline (T-019). QML (chat, and the related settings, menu, reply and import tests): 44 run, 43 passed, 1 failed: `tst_ChatList` with the warning of T-025; it passed 6 of 6 runs after that. The full QML set and the Rust tests of other crates were not run. Classic: the captures in both themes are the same as the baseline, byte for byte
- **Captures** (`.agent/captures/030/`, not in the repo): the menu, the rule picker, a chat of two accounts, both pickers, a moved thread and Settings, dark and light.

Known limits:
- A moved thread goes back to its own chat when new mail changes who it is with. The person has to move it again.
- A thread cannot move to a chat of another account, to the chat of mail to oneself, or to one whose address is in quotes.
- A rule is for exactly one domain, not for the domains under it, and for every account.
- Settings does not list merges and moved threads. They are undone in their chats.
- Undo of a move puts back the choices from before it, so a merge or a mark made while the toast is open is lost.
- The grouping button is about the open chat. Merge with… is in the menu at the top of the chat, not in the button's menu.
- When the store is made anew, a thread id can name another thread. A move then counts for it only if it is with the same people.

## Final test of T-026 to T-030 (2026-12-29, merge `a6104f85`)
- fmt and clippy clean (`collapsible_if` allowed; without the `probe` example, which is for Linux).
- Rust, all crates but core and app: 2586 run, 2582 passed, 4 failed. Three are in the baseline (T-019). `run_models_cli_does_not_retry_on_timeout` passed alone. `hyperbox-graph`: 129 of 129.
- Rust, core and app: the run of T-030 above. The core tests and those of `chat_book.rs` ran again: 93 of 93.
- QML, all: 397 tests. Failed: the three in quarantine. Passed alone after a failure: `tst_MailRefresh`, `tst_SettingsNavigation` (T-024).
- Search speed with 100,000 mails (limit 20 ms): 2 of 3 runs passed. In the third the first search of a rare word took 30 ms, with a median below 1 ms. First load of the chats: 564 to 643 ms (limit 1 s).
- Classic: both themes are the same as the baseline, byte for byte. The first light capture differed, a new one did not.
- Not checked: Linux and real accounts.
