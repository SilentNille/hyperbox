# T-016: Linux build for the friend

- **Priority**: P1
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-010, T-017

## Goal
The friend can download and start this version on Linux.

## Tasks
- [x] Build the AppImage on GitHub's runners in this fork, without the original's private runners and keys.
- [x] Write a short install guide, with Gmail by app password.
- [ ] Run the Linux tests of the changed parts. (Ran: core, store, mime. Not on Linux: the app crate, render and QML; final test.)

## Done when
- [x] The file starts on a clean Linux system and opens the demo.
- [x] The guide names what does not work without own Google or Microsoft keys.

## Log
- **Built**: `.github/workflows/chat-linux.yml` (hosted runners, no secrets, `contents: read`), `packaging/appimage/start.sh`, the guide `docs/chat-linux.md`. It runs on a push to `chat-next` that changes the packaging, and by hand once it is on `main`.
- **Own names**: pack ID `HyperboxChat`, app ID `email.hyperbox.Hyperbox.Chat` in the package's desktop entry and icons, version `0.0.<run>`. The AppImage's update source named the original's releases for AppImage managers; it names this fork now. The updater is off in the build (`HYPERBOX_DISABLE_AUTOUPDATE=1`), so About says "built from source".
- **The original's workflows**: guards on `prepare` (`release.yml`: a pushed `v*` tag would start a release) and on `gate` and `ci-ok` (`ci.yml`: the night's run would wait for a private runner).
- **Run 1, green** (25 min, https://github.com/SilentNille/hyperbox/actions/runs/52326064051, commit 96726666): 372 tests of core, store and mime passed, 4 speed tests left out; in a clean Ubuntu 24.04 container all libraries were found and the demo came up in chat mode (looked at the screenshot).
- **Not tested**: a start through FUSE (the container unpacks the file), Wayland, a real graphics card, a real account, the launcher entry and its icon, the tray and the keyring.
- **Open, for the owner**: an artifact needs a GitHub login and ends after 90 days. A release or another place for the file is the owner's decision.
- **To test at the end**: run the workflow on the final code and give the friend that file; on a real Linux desktop go through the guide once, from the download to the removal, with a Gmail app password.
- **Final test, 2026-12-28**: not run again on the final code: start the workflow by hand after the merge. The Linux tests of the app crate, render and QML are still open.
