# T-017: No updates from the original

- **Priority**: P0
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-002

## Goal
This version never replaces itself with a release of the original project.

## Tasks
- [x] Find each path that looks for or installs an update.
- [x] Point it at this fork, or turn it off.
- [x] Use an own app profile or say clearly what is shared with an installed Hyperbox.

## Done when
- [x] A test checks that no update address of the original is used.

## Log
- 2026-12-27: Updates, the release list, the source link and problem reports go to this fork. "Star" still opens the original. A release build is the profile `Chat`: own app ID, folders and settings, and no usage analytics (only the original's release profile sends them).
- Passed: `own_updates` 1, `hyperbox` lib tests for update, report and install 52, `hyperbox-core` profile tests in release mode 2, `tst_Updates`.
- **Open, so not merged**: `tst_Settings` failed in all 3 runs on this branch, each time differently: step 38 (next to `tst_Updates`, so two windows shared the focus), step 26 (alone), then with the warning `SearchField.qml:333 QML Kbd: Cannot find member data` (alone). A run of `main`'s copy of the test against this tree passed steps 26 and 38 and stopped at the changed link, with the same warning. Not known: whether it passes on unchanged `main` on this Mac. Find out, then fix it or write down why it is not from this ticket.
