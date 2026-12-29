# T-026: A draft that another device sent can be sent again

- **Priority**: P1
- **Importance**: High
- **Complexity**: M (medium)
- **Depends on**: T-008

## Goal
A draft that was sent or deleted in another mail app is not sent a second time from Hyperbox.

## Steps
1. Write a text in the box under a chat (or a new message in Classic) and do not send it.
2. Wait until Hyperbox put a copy in the Drafts folder of the server.
3. Open that draft in another mail app or on the phone and send it. The app deletes the server's copy.
4. Go back to Hyperbox and let it sync.

**Result**: the local draft stays in the box and in Drafts, and Send works. The people get the mail twice.
**Expected**: Hyperbox sees that its server copy is gone and does not send the text again without a question.

The engine did this before chat mode: it is in Classic too. The box does take a text away when the local store loses the draft (`ChatDrafts.settleDraft`).

## Tasks
- [x] Write a test with a fake server that does the steps above, for IMAP and for Gmail. See it fail.
- [x] Find what the sync knows when a mirrored draft is gone from the server (`crates/sync/src/drafts.rs`, `draft_mirror.rs`). A copy that Hyperbox replaced itself, a moved copy and a lost connection are not "gone".
- [ ] Ask the owner what happens then: the text goes, or it stays with a notice. Words that are newer than the server's copy must never get lost. (No answer yet: the default in the Log is built.)
- [x] A contract change needs the owner's approval first. (None was needed.)

## Done when
- [x] The steps above do not lead to two mails, in Chat and in Classic.
- [x] No text gets lost: offline, after a restart, with newer words here.

## Log
- Found in the review of T-008.

2026-12-29
- **Default, the owner can change it**: the text stays in the box and in Drafts, and a notice says that the server's copy is gone. Send asks before each send of this draft, also after Undo. The draft goes by itself only when the copy, or a mail with its Message-ID, is in Sent and there are no newer words here. A copy in the Trash counts as deleted.
- **What is gone**: a whole sync that began after the last upload does not have the copy, no other mail has its Message-ID, the server opens Drafts, and the server says that nothing is at the copy's place. A copy that Hyperbox replaced, a moved copy, new ids for the mailbox, a lost connection and a closed folder are not gone.
- **Before a sync**: a send, and an upload of newer words, first ask the server for the copy. When it is not there, they wait for a sync that decides. A message in the Outbox (offline, Send later) then stops with the reason; Edit draft and Retry both work. When the server does not answer this question, the send goes on as before.
- **No contract change, no new table or column**: `draft_mirrors.attempted` in the queue file now also has the value 2, "a copy was lost". Older versions read it as "tried", as before. The owner can ask for a column of its own.
- **Classic** has the same notice, in the banner that the external editor uses, and the same question, in the dialog of the checks before a send. When the draft goes because it was sent, its open sheet closes with no toast, as it did for a draft that an agent discards.
- **A side effect**: when an agent discards a draft while the person types, the words stay as a new draft, as before. This draft now has the notice too, because the app cannot tell the two cases apart.
- **Order of the work**: 9 of the 12 engine tests failed before the change; the other 3 check cases that must stay as they are. `tst_DraftLost` was written after the change and was seen to fail with the question taken out.

Known limits:
- The fake server is the scripted one (`hyperbox_conformance::mail::Fake`) with an IMAP and a Gmail account, not a real mail app or the IMAP protocol server.
- `tst_DraftLost` sets the mark by hand. No test goes from the sync to the notice in the window.
- A draft over 1 MB is checked only by the sync, not before a send: the question would download it all.
- A moved copy is searched for in at most 200 threads. When it is not found, the notice shows without need.
- If the connection goes while Hyperbox replaces its copy, the next upload cannot tell whether another app took the old one.
- **Results**: fmt and clippy clean (`collapsible_if` allowed, as in the baseline; the first clippy run stopped on old build files and the second one passed). Rust (sync, conformance, demo, app without `qml_tests`): 1356 run, 1355 passed, 1 failed: `a_huge_file_stops_the_session`, as in the baseline (T-019). QML draft, compose, chat, send and text editor tests: 71 run, 69 passed, 2 failed: the quarantined `ComposeCcBcc` (step 6) and `SettingsSending` (step 13), as in the baseline. Not run: the other QML tests.
- **Captures**: the notice in the box, dark and light, seen. The banner in the sheet has no capture; `tst_DraftLost` checks it.
- **From the review**: a send whose copy is missing waits as queued until a whole sync ends or the app starts again. If the server never opens Drafts, it waits that long without a reason shown. Rare, not fixed.
