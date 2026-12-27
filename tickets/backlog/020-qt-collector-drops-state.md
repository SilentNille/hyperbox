# T-020: Qt's garbage collector drops state of live controls

- **Priority**: P1
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-018

## Goal
No control in the running app loses its values because Qt collected them (QTBUG-152364, Qt 6.12.0).

## What was seen
Found in T-018 on this Mac. It is a fault of the running app, not of the tests. With Qt's default (a collection runs in slices of a few ms):
- `tst_Settings`: Settings › Appearance has no value for Style and Layout (10 of 12 runs).
- `tst_UsageDataSettings`: "What Hyperbox sends" does not open its list (9 of 13 runs).
- `tst_AiBackendSettings`: Advanced does not open (`Property 'updateReveal' of object Disclosure is not a function`), now and then, on `main` too.
- `tst_AiSettingsFlow`: the agent page has no words (`Property 'lastUse' of object AgentWords is not a function`), in 1 of 3 full runs.
- `NavStack`: the swipe back in Settings did nothing in a narrow window (every run). Fixed in T-018: its state is on an `Item` now.

With `QV4_GC_TIMELIMIT=0` (a collection runs in one go) none of them failed. Which object is hit changes with every change of the QML, so a fix of one place at a time does not end.

**On a Mac, `hyperbox-capture` runs the QML tests with `QV4_GC_TIMELIMIT=0`** (`Platform::capture_stage`), or every ticket would hit it in other tests. So the tests do not show this fault. To see it: `QV4_GC_TIMELIMIT=5 python3 tools/hb.py qmltest tst_Settings tst_UsageDataSettings`, a few times.

## Tasks
- [ ] Decide with the owner: the app sets `QV4_GC_TIMELIMIT=0` at start (measure how long one collection takes: a frame has 4 to 16 ms), or a Qt version with the fix, or place by place.
- [ ] Take `WHOLE_COLLECTIONS` out of `MacOS::capture_stage`, and `// env: QV4_GC_TIMELIMIT=0` out of `tst_KeyboardSettings` and `tst_HyperboxFileFirstStart`.

## Done when
- [ ] The five tests above pass 10 times in a row in the way the app runs.

## Log
