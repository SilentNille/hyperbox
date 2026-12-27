# T-001: Ticket folders and agent rules

- **Priority**: P0
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: none

## Goal
Agents and people see what is planned, in work and finished, and agents know the rules of this fork.

## Tasks
- [x] Make `tickets/backlog`, `tickets/doing`, `tickets/done`, `tickets/README.md` and `tickets/PRIORITY.md`.
- [x] Add a section for this fork on top of `CLAUDE.md`; leave the rest of the file as it is.
- [x] Add the `/ticket` command for Claude Code.
- [x] Write the design as `docs/adr/0031-chat-mode.md`.

## Done when
- [x] Each ticket is one file in one status folder.
- [x] `CLAUDE.md` says which rules of the original project do not apply here.

## Log
- 2026-12-27: Done. The rules of the original stay in `CLAUDE.md`; the new first section wins where they differ.
