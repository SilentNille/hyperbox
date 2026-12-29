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
- [ ] Write a test with a fake server that does the steps above, for IMAP and for Gmail. See it fail.
- [ ] Find what the sync knows when a mirrored draft is gone from the server (`crates/sync/src/drafts.rs`, `draft_mirror.rs`). A copy that Hyperbox replaced itself, a moved copy and a lost connection are not "gone".
- [ ] Ask the owner what happens then: the text goes, or it stays with a notice. Words that are newer than the server's copy must never get lost.
- [ ] A contract change needs the owner's approval first.

## Done when
- [ ] The steps above do not lead to two mails, in Chat and in Classic.
- [ ] No text gets lost: offline, after a restart, with newer words here.

## Log
- Found in the review of T-008.
