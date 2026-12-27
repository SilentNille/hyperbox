# T-003: Group mail into chats

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-002

## Goal
Hyperbox can list the chats of each account and the threads of each chat.

## Tasks
- [ ] Read the first message, state and newest message of each thread in `crates/store/src/chats.rs`, outside the `Store` contract, as `contacts.rs` does.
- [ ] Make the chat key from the account and the people on the thread's first message, without the account's own addresses and aliases.
- [ ] Sort each chat into People, Groups or Automated.
- [ ] Leave out threads that are only in Trash or Spam, and threads that hold only drafts.
- [ ] Read only changed threads again after a sync.

## Done when
- [ ] Tests cover: one person, a group, own alias, mail to oneself, no recipient, a reply that adds a person, automated mail, Trash and Spam, two accounts with the same contact.
- [ ] The demo store and a store file give the same chats.

## Log
