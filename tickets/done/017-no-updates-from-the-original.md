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
- `tst_Settings` is not from this ticket. 20 runs each, one at a time: unchanged `main` 14 failed, 6 passed; this branch 7 failed, 13 passed; same errors (`Classic is the default style`, `Right is the default layout`, `SearchField.qml:333 QML Kbd: Cannot find member data`, the macOS TSM line). The step timeouts of the first session (steps 23, 26, 38) did not come back in these 40 runs. T-018.
- `own_updates` checked: with the original's address put back in `updater.rs` it fails, then passes again.
- QML, 232 tests that use the change, one at a time with `--retry`: 49 failed (and 3 quarantined), 180 passed or were flaky. Not passed: the failures of this Mac.
  - The 49 on unchanged `main`: 25 failed there too.
  - The other 24 failed only on the branch in that run. `tst_Settings` see above. Of the other 23, alone on the branch: 14 passed on the first try, 5 more on the second. The last 4 (`tst_OriginalWindow`, `tst_SearchOnServerSettings`, `tst_SignatureWindow`, `tst_UsageDataSettings`) also failed on `main` in two tries (`tst_SearchOnServerSettings` 1 of 2). No test fails on the branch only. Known list: T-018.
- Rust: `fmt` passed. clippy passed except one warning in `hyperbox-desktop` (`macos.rs:388`) and the `hyperbox-graph` probe example, which does not compile; both files are as on `main`. 3273 tests (without that example): 3268 passed, 5 failed. 4 of the 5 also fail on `main`; the fifth (`run_models_cli_does_not_retry_on_timeout`) passed alone. T-019.
- Classic captures of the thread view in dark and light are byte-identical to `target/chat-baseline`. No capture of the About page: only its link text changed, and `tst_Settings` clicks it.
