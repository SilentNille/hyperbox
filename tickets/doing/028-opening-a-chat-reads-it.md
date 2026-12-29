# T-028: Opening a chat clears its unread badge

- **Priority**: P1
- **Importance**: High
- **Complexity**: S (small)
- **Depends on**: T-027

## Goal
A click on a chat takes its unread badge away, as in other chat apps.

## What was seen
The badge stays until each thread is opened or Mark all as read is used. That is what ADR 0031 decided; the owner found it confusing.

## Tasks
- [ ] A chat that the person opened and that shows for a moment is read as a whole. A chat that opens by itself at the start is not.
- [ ] The dots of the new messages stay until the person leaves the chat.
- [ ] A setting in Settings › Appearance, only for Chat: when the chat opens (default), or when a message opens (as before).
- [ ] Check that unread drafts and unread mail in Trash or Spam do not keep a badge.
- [ ] Correct docs/adr/0031.

## Done when
- [ ] Tests cover the click, the start of the app, new mail while the chat is open, Mark as unread, and the setting.

## Log
