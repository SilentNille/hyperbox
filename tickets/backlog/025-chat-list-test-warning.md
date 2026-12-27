# T-025: Flaky warning in tst_ChatList

- **Priority**: P2
- **Importance**: Low
- **Complexity**: S (small)
- **Depends on**: T-005

## Goal
`tst_ChatList` passes each time.

## Tasks
- [ ] The change from Chat to Classic prints `DelegateModel::cancel: index out range 19 14` in some runs (8 of 90 with the code of T-005), and a warning fails the test. Find the list that shrinks while it still makes a row.

## Done when
- [ ] It passes 60 of 60 runs.

## Log
- From T-007: it comes each time in this order: a chat of 50 loaded rows, then a chat with one thread, then that thread is deleted (`index out range 31 0`). The list that shrinks is a view of the thread model that still makes a row of the long chat.
