# T-027: Mail of unrelated people never shares a chat

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-009, T-013

## Goal
A chat shows only mail with its own people. Everyone who wrote has a chat in the list. The person always sees who a mail goes to.

## What was seen
The owner, on Linux with real mail: the chat of one contact also showed mail of a second, unrelated contact, who had no chat of their own. It was not a group and nobody was in Cc.

## What is known
- Read in the code, not yet reproduced: `crates/store/src/threading.rs` joins messages by Message-ID, In-Reply-To, References or the provider's thread, and never compares people. `Book::place` (`crates/core/src/chats.rs`) then puts the whole thread in the chat of its first message. One wrong or reused header is enough. Reply in the thread pane answers the newest message, which can be the other person's.
- Ruled out by reading: reused thread ids (AUTOINCREMENT), an IMAP `remote_id` given to another mail (it has the path and UIDVALIDITY), late rows of the chat before (`generation`).
- Not ruled out for the owner's case: two chats merged by mistake (T-013). The head of the chat then shows two addresses, and Separate undoes it.

## Rules
- Messages of a thread belong together in chat mode when they share a person other than the account, directly or through other messages of the thread. Addresses that the person merged count as one.
- Parts of a thread with no such person in common are separate entries, each in the chat of its own first message. A reply that adds a person to the same conversation stays where it is.
- Classic, the store's threads, the contract and the database schema do not change.
- Lines, unread counts, the opener, the thread pane, Reply, notifications and sent mail use only the part that the chat holds.
- An action in a chat (archive, delete, read) never touches the mail of the other part. If the existing actions cannot do that, stop and report.

## Tasks
- [ ] First a failing test: two unrelated people joined by a References header, and by a provider thread. It shows the wrong chat and the missing one.
- [ ] Split such threads for chats, in the full and the partial read, and in the demo's way to read.
- [ ] Use the part everywhere the rules name.
- [ ] Show the recipient's address at a reply in a chat before it is sent.
- [ ] Correct docs/adr/0031.

## Done when
- [ ] Tests cover: the two unrelated people, a forward that the second person answers, a reply that adds a person, a group, a merged contact, automated mail.
- [ ] Tests check the exact To and Cc of the box and of Reply in both chats: never the other person.
- [ ] Tests check that archive, delete and read in one chat leave the other part alone.

## Log
