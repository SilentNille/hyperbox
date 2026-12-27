# T-010: Automated chats and read receipts

- **Priority**: P1
- **Importance**: High
- **Complexity**: M (medium)
- **Depends on**: T-005

## Goal
Machine mail stays apart, and read receipts never bother anyone.

## Tasks
- [ ] Give each automated sender one chat in the Automated section.
- [ ] Leave incoming read receipts out of chats; they stay in the normal folders.
- [ ] Add a test that fails if Hyperbox writes a read-receipt request or answer.

## Done when
- [ ] Tests cover a receipt, a delivery failure (must stay visible) and a normal automated mail.

## Log
