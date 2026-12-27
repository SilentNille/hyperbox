# T-006: Chat timeline

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-005

## Goal
The middle column shows the threads of the chosen chat as chat messages, oldest at the top.

## Tasks
- [ ] Let `ThreadListModel` list the threads of one chat.
- [ ] Show sender, time, subject, preview, files and the number of replies for each thread.
- [ ] Put your own mail on the right, and separate days.
- [ ] Start at the newest message and load older ones on scroll.

## Done when
- [ ] Rust tests cover the chat view of the model and its paging.
- [ ] A QML test opens a chat and loads older mail.
- [ ] Captures in both themes.

## Log
