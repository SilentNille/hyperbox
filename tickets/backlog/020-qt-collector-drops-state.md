# T-020: Qt's garbage collector drops state of live controls

- **Priority**: P1
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-018

## Goal
No control in the running app loses its values because Qt collected them (QTBUG-152364, Qt 6.12.0).

## What was seen
Found in T-018 on this Mac. The app itself has the fault, not only the tests:
- `tst_Settings`, without its `env` line: Settings › Appearance has no value for Style and Layout (5 of 6 runs, once the warning `SearchField.qml:333 QML Kbd: Cannot find member data` was gone 5 of 6 too). With `QV4_GC_TIMELIMIT=0` it passes 4 of 4.
- `tst_UsageDataSettings`, without its `env` line: "What Hyperbox sends" does not open its list (4 of 5 runs). With `QV4_GC_TIMELIMIT=0` it passes 9 of 9.
- `tst_AiBackendSettings`, without its `env` line: Advanced does not open, `Property 'updateReveal' of object Disclosure is not a function` (now and then, on `main` too).
- `NavStack`: the swipe back in Settings did nothing in a narrow window (7 of 7 runs). Fixed in T-018: its state is on an `Item` now.
- Which object is hit changes with every change of the QML, so to fix one place at a time does not end.

## Tasks
- [ ] Decide with the owner: the app sets `QV4_GC_TIMELIMIT=0` at start (a collection then runs in one go; measure how long, one frame is 4 to 16 ms), or a Qt version with the fix, or place by place.
- [ ] Remove `// env: QV4_GC_TIMELIMIT=0` from `tst_Settings`, `tst_UsageDataSettings`, `tst_AiBackendSettings`, `tst_KeyboardSettings` and `tst_HyperboxFileFirstStart`.

## Done when
- [ ] The five tests pass 10 times in a row without the line.

## Log
