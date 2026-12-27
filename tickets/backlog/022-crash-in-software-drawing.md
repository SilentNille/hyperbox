# T-022: Crash in software drawing when a sent card goes

- **Priority**: P2
- **Importance**: Low
- **Complexity**: S (small)
- **Depends on**: T-018

## Goal
Hyperbox does not crash where it draws with the processor (the graphics did not start).

## What was seen
Found in T-018. `HYPERBOX_CAPTURE_PLATFORM=offscreen HYPERBOX_CAPTURE_BACKEND=software python3 tools/hb.py qmltest tst_SentCard tst_SentCardRevisit` ends with signal 11 in every run (4 of 4 each) on this Mac, Qt 6.12.0. The stack: `QSGSoftwareRenderableNode::renderNode` → QtQuickShapes → `QQuickWindow::rendererInterface()` with no window. A `Shape` that already left its window is still drawn once. The app draws this way only when no graphics start; the two tests run in a real window (`// mac-window`), where the GPU draws and nothing crashes.

## Tasks
- [ ] Find the `Shape` (the sent card's) and hide it, or keep it, until the frame after it leaves.
- [ ] Remove `// mac-window` from both tests.

## Done when
- [ ] The command above passes 5 times in a row.

## Log
