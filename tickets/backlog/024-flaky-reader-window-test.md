# T-024: Three flaky QML tests

- **Priority**: P2
- **Importance**: Low
- **Complexity**: S (small)
- **Depends on**: T-018

## Goal
`tst_ReaderWindow`, `tst_Updates` and `tst_SentView` pass each time on this Mac.

## Tasks
- [ ] `tst_ReaderWindow` step 7 (a row's menu has the entry): times out in about 1 of 4 runs, alone and on `main` too.
- [ ] `tst_Updates` step 11 (the More menu was still open at the quit): failed once in a full run, passed 6 of 6 alone.
- [ ] `tst_SentView` step 5 (View opens Sent with a skeleton row on top): times out in 4 of 20 runs, 5 at once. The same number on `main` before and after the fixes that followed T-007.

## Done when
- [ ] Each passes 20 of 20 runs.

## Log
