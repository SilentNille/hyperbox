# T-015: Speed with a large mailbox

- **Priority**: P1
- **Importance**: Medium
- **Complexity**: M (medium)
- **Depends on**: T-009

## Goal
Chat mode stays quick with 100,000 messages.

## Tasks
- [ ] Measure the first load, a chat change and an update after new mail on a made-up store.
- [ ] Fix what is slower than the limits.

## Done when
- [ ] Off the GUI thread: first load under 1 s, chat change under 50 ms, update under 50 ms. Results are in the log.

## Log
