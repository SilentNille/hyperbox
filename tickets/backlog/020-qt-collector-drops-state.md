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
- `tst_UsageDataSettings`: "What Hyperbox sends" does not open its list (7 of 9 runs).
- `tst_AiBackendSettings`: Advanced does not open (`Property 'updateReveal' of object Disclosure is not a function`), now and then, on `main` too.
- `tst_AiSettingsFlow`: the agent page has no words (`Property 'lastUse' of object AgentWords is not a function`), in 1 of 3 full runs.
- `NavStack`: the swipe back in Settings did nothing in a narrow window (every run). Fixed in T-018: its state is on an `Item` now.

With `QV4_GC_TIMELIMIT=0` (a collection runs in one go) none of them failed. Which object is hit changes with every change of the QML, so a fix of one place at a time does not end.

**On a Mac, `hyperbox-capture` runs the QML tests with `QV4_GC_TIMELIMIT=0`** (`Platform::capture_stage`), or every ticket would hit it in other tests. So the tests do not show this fault. To see it: `QV4_GC_TIMELIMIT=5 python3 tools/hb.py qmltest tst_Settings tst_UsageDataSettings`, a few times.

## Tasks
- [x] Decide with the owner: the app sets `QV4_GC_TIMELIMIT=0` at start (measure how long one collection takes: a frame has 4 to 16 ms), or a Qt version with the fix, or place by place.
- [ ] With Qt 6.12.2: take the limit out of `platform::configure_qt`, `WHOLE_COLLECTIONS` out of `MacOS::capture_stage`, and `// env: QV4_GC_TIMELIMIT=0` out of `tst_KeyboardSettings` and `tst_HyperboxFileFirstStart`.

## Done when
- [x] The five tests above pass 10 times in a row in the way the app runs.

## Log
- 2026-12-29, **blocked: a decision for the owner**. No code changed.
- The fault, with `QV4_GC_TIMELIMIT=5`, 3 runs: `tst_Settings` failed 3 of 3, `tst_UsageDataSettings` 2 of 3.
- The Linux build uses Qt 6.12.0 too (`packaging/appimage/Dockerfile`), so it has the fault.
- Qt's bug report names 6.12.2 as the first 6.12 version with the fix (planned for 2027-01-14). 6.12.1 is not in its list.
- How long a collection takes in one go (`QV4_GC_TIMELIMIT=0`). Demo with the long chat, a real window at 120 Hz on this Mac, about 50 s of scrolling, changing chats and opening Settings. The times are the steps that Qt logs (`QT_LOGGING_RULES="qt.qml.gc.*=true"`), added up per collection. One run each. "Later" is after the first 5 s.

| Run | Collections | Median, all | Median, later | Worst | Longer than 4.17 ms | Longer than 16.7 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Long chat | 16 | 16.1 ms | 27.9 ms | 28.6 ms | 11 | 7 |
| Long chat, 10,000 rows | 17 | 14.6 ms | 29.4 ms | 31.6 ms | 12 | 8 |
| Long chat, Settings never opened | 13 | 7.6 ms | 19.6 ms | 27.4 ms | 8 | 4 |

- So a collection does not fit in a frame at 60 Hz: it costs about two frames, once in about 8 s of constant use (9 to 13 s without Settings).
- Frames of the same session without the log, of 5508 (one run each, so small differences mean nothing):

| Run | Limit | Longer than 20 ms | Longer than 33 ms | Worst while scrolling |
| --- | --- | ---: | ---: | ---: |
| 10,000 rows | Qt's default | 65 | 31 | 104 ms |
| 10,000 rows | 0 | 62 | 30 | 143 ms |
| Long chat | Qt's default | 32 | 9 | 28 ms |

  With 10,000 rows, one go shows no more slow frames than Qt's default: other work causes most of them. Opening Settings takes 235 to 250 ms with both.
- Options:
  1. **Recommended**: set the limit to 0 at the app's start for Qt 6.12.0 and 6.12.1, and take it out with Qt 6.12.2. A pause of two frames now and then is a smaller fault than a setting without a value or a button that does nothing.
  2. Wait for Qt 6.12.2, and its WebEngine build. The fault stays in the app until then.
  3. Repair place by place. It does not end: each change of the QML moves the fault.
- Not run: the five tests 10 times, fmt, clippy, Rust tests and the full QML run, because nothing changed in the app.
- 2026-12-29, the owner chose option 1. `platform::configure_qt` sets `QV4_GC_TIMELIMIT=0` at the app's start on every system; a value set by hand wins. In the demo each collection now ends within 1 to 16 ms of its start; with Qt's default (5) the same took up to 143 ms, with other work between the slices.
- `tst_Settings`, `tst_UsageDataSettings`, `tst_AiBackendSettings`, `tst_AiSettingsFlow` and `tst_NavStackSwipe` passed 10 of 10 runs each with the limit that the app has now. clippy and fmt clean. Not checked on Linux.
- **Open**: the way back with Qt 6.12.2 (planned for 2027-01-14). The ticket stays in the backlog for it.
