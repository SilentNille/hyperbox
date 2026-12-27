# Tickets

One Markdown file per ticket. The folder is the status:

| Folder | Status |
| --- | --- |
| `backlog/` | Not started |
| `doing/` | In work now, one ticket per agent |
| `done/` | Merged into `main` |

Tickets are moved, never deleted. `PRIORITY.md` holds the order, importance and complexity.

## Work on a ticket
1. Take the first ticket in `PRIORITY.md` that is in `backlog/` and whose dependencies are in `done/`.
2. Make a branch `ticket/NNN-<name>` from `main`, then `git mv` the ticket to `doing/` and commit.
3. Do the tasks. Tick a box only when it is true. Write decisions, problems and test results in the ticket's **Log**.
4. Run the checks for what changed. Tick every **Done when** box, or say in the Log why one stays open.
5. `git mv` the ticket to `done/`, commit, merge the branch into `main` and push to `origin`.

Blocked? Write why in the Log, move the ticket back to `backlog/` and take the next one.

## Add a ticket
Copy the headings of any ticket, take the next free number, put the file in `backlog/` and add a row to `PRIORITY.md`. Extra work found on the way becomes a new ticket.
