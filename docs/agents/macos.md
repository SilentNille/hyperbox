# macOS (docs/adr/0021)

## Build on a developer's Mac
- Qt 6.12.0 from Qt's own builds, with no Qt account: `uvx --from aqtinstall aqt install-qt mac desktop 6.12.0 clang_64 -m qtpdf qtpositioning qtmultimedia qtshadertools -O ~/Qt`. Also `brew install icu4c` and `cargo install sccache --locked`.
- Before `hb.py`: `export QMAKE=$HOME/Qt/6.12.0/macos/bin/qmake`.

## Build on the Mac mini
- `ssh mac-mini` (the `mac-mini` skill); `source ~/hyperbox-env.sh` sets the paths. Always source it before `hb.py`: without `QMAKE`, `hb.py` finds Homebrew's Qt and cleans the C++ packages.
- Qt 6.12.0 comes from Qt's own builds in `~/Qt` (`QMAKE=~/Qt/6.12.0/macos/bin/qmake`). Homebrew's Qt packages do not match each other and crash QML at load. Also `brew install icu4c dotnet@10`, and Rust from rustup. The source is an rsync copy in `~/code/hyperbox`.
- `tools/hb.py run` there makes the dev bundle (`target/debug/Hyperbox Devel.app`, signed ad hoc) and starts the binary inside it: macOS gives notifications, the Keychain's app name and the Dock icon only to a signed app bundle. `hb.py run` builds only a missing binary: after a Rust or `build.rs` change, run `hb.py build app` first.
- Qt's private headers (`qpa/`, `private/`) are inside each framework (`QtGui.framework/Headers/<version>`); `crates/app/build.rs` looks in both places.
- Apple's linker takes a dylib before an archive of the same name: `crates/ui/build.rs` links ICU from a folder with the archives only.
- `cargo check --target aarch64-apple-darwin -p hyperbox-desktop` type-checks the objc2 code from Linux (the auth crate's `ring` needs a Mac).
- Keep an `objc2` object out of an `async fn`'s awaited scope: `Retained<T>` is not `Send`, and the `Notifier` futures must be.

## Objective-C++
- The `.mm` files build with ARC (`-fobjc-arc` in `crates/app/build.rs`; each file has an `#error` guard). Without ARC, an autoreleased object (`statusItemWithLength:`) was freed and the app crashed.
- A crash report is in `~/Library/Logs/DiagnosticReports/hyperbox-*.ips`; `NSZombieEnabled=YES` turns a freed object into a clear error.
- Read a system state (Login Items, notifications) at start and follow it; never write a stored choice back over what the person changed in System Settings.

## Run and check on the Mac
- A shell over SSH is not in the GUI session. Run `screencapture`, `open` and the app through the GUI session (`launchctl asuser 501 …` with root, or `launchctl bootstrap gui/501` without). The Keychain answers "User interaction is not allowed" outside it.
- Never send a system key to the Mac in a test (Command Shift Q, Command Tab, Command Space, the screenshot keys): a test Command Shift Q logged the owner out. The keymap refuses these keys (`crates/keymap/src/system.rs`).
- Never drive the owner's pointer or use System Events (it asks for Accessibility).
- The system save and open panels run in another process: code in the app cannot press their buttons. Use a click over VNC, with the owner's permission.
- `macvnc.py` key names are `esc`, not `escape`: a wrong name wedges the session; only `pkill -f macvnc.py` and a new `start` recover it.

## QML tests
- Set no `HYPERBOX_CAPTURE_PLATFORM`: `hyperbox-capture` picks the platform (`Platform::capture_stage`). A test runs offscreen, drawn by the processor: no window opens, 8 run at once, and the desktop's focus and the Mac's settings do not matter. A capture opens a real window at the screen's scale.
- `// mac-window: <why>` gives a test a real window, for what only the GPU draws (shaders, full motion). Those run one at a time. The window draws one pixel per point (the Retina scale is taken out), so a check of pixels reads the same places as on Linux. The host keeps Qt's focus when another app takes the desktop's, and keeps a window drawing that another one covers (`keep_windows_active`): without it macOS stops its frames, and a step ends with "the layout never settled".
- Do not run the tests on Qt's null graphics device (`QSG_RHI_BACKEND=null`): every grab is empty there, so a test that compares two pictures always passes.
- Offscreen, the controls style is Fusion, as on Linux: the macOS style has no file dialog without Cocoa. So no test opens the system's own file dialog.
- The host sets `QV4_GC_TIMELIMIT=0`: QML's collector in slices drops properties of live objects (`docs/agents/qml.md`), in other tests each time. The app does the same. `QV4_GC_TIMELIMIT=5 hb.py qmltest tst_Name` runs a test with Qt's default.
- The offscreen run cannot find a fault of Cocoa's own: Tab that skips buttons while Keyboard navigation is off in System Settings, the title bar, the menu bar. `HYPERBOX_CAPTURE_PLATFORM=cocoa hb.py qmltest tst_Name` shows how a test does in a real window, and some fail there for that reason.
- The person's Mac is fast: a step can come before a 120 ms fade ends, and a menu that fades out still takes the keys. Wait for the popup to be gone (`!menuOpen`), not only for the next one to open.
- On macOS a click gives a button no focus (Qt gives buttons `Qt.TabFocus` there). A test that needs the focus on a button calls `forceActiveFocus()`; a screen must not hide the text field that keeps it.
- Key names differ (`⌘↵`, `⎋`): compare a description with `KeyLabel.text("Ctrl Enter")`.
- macOS has a menu bar item and content under the title bar. A test of the other case sets it: `main.runsInBackground = () => false`, `chrome.active = false`.

## Icons and the disk image
- The macOS icons come from `crates/desktop/data/icons/macos/build.py`. `ictool` (inside Xcode's Icon Composer.app) renders an `.icon` as macOS draws each look (Default, Dark, Clear, Tinted): design reviews use it, not mockups.
- `actool --app-icon` must equal the `.icon` file's name, or it compiles nothing and says nothing.
- The Finder draws a DMG's labels in black on a picture background, in Dark mode too: the background stays light.
- Detach a test disk image by its image path, never by its volume name: the owner's own Hyperbox DMG may be mounted.
- `slot.py` and `disk_clean.py` find busy worktrees with `lsof` and `ps` on macOS (no `/proc`).
