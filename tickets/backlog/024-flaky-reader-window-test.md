# T-024: Two flaky QML tests

- **Priority**: P2
- **Importance**: Low
- **Complexity**: S (small)
- **Depends on**: T-018

## Goal
`tst_ReaderWindow` and `tst_Updates` pass each time on this Mac.

## Tasks
- [ ] `tst_ReaderWindow` step 7 (a row's menu has the entry): times out in about 1 of 4 runs, alone and on `main` too.
- [ ] `tst_Updates` step 11 (the More menu was still open at the quit): failed once in a full run, passed 6 of 6 alone.

## Done when
- [ ] Each passes 20 of 20 runs.

## Log
