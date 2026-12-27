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
