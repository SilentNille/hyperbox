# T-008: Send from chat

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-007

## Goal
The box under the chat sends a new email to the chat's people from the chat's account.

## Tasks
- [ ] Add the box: optional subject, text, Send, and a button for the full composer.
- [ ] Use the first line as the subject when the subject is empty.
- [ ] Show the recipients before sending.
- [ ] In a group, the thread's main reply answers everyone.
- [ ] Use the existing drafts, undo send and Outbox. Keep the text when sending fails or the chat changes.
- [ ] Turn the box off for no-reply senders.

## Done when
- [ ] Tests check the exact From, To, Cc and subject for a person, a group and an alias.
- [ ] A failed send loses no text.
- [ ] The demo sends and undoes a message.

## Log
