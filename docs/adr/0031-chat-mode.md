# 0031: Chat mode

Date: 2026-12-27. Status: accepted (owner of this fork).

## Context
Some people want mail that works like a chat app: one entry per contact, and the replies to a mail as a thread, as in Discord or Element. The Classic view lists threads by subject. Chat mode must be a setting, and Classic must stay as it is.

## Decision
- **A setting, not a second app.** Settings › Appearance › Mail view is Classic (default) or Chat. Both read the same store. A change of the setting never changes mail.
- **Three columns.** The chat list takes the sidebar's place, the timeline takes the thread list's place, and the existing thread pane shows the replies. The person can always go to the normal folders; they show as in Classic.
- **A chat is one account and a set of people**: everyone on the thread's first message (From, To, Cc) without the account's own addresses and aliases. A Bcc recipient is left out: a new mail to the chat would show a hidden recipient to the others. A thread with nobody else is in the account's chat with no people. Two or more people are a group chat. A thread never changes its chat when a later message adds or removes a person. The same person in two accounts has two chats.
- **Sections**: People, Groups and Automated. A thread that is automated as a whole (CONTEXT.md, Automated Message) goes to the chat of its sender in Automated.
- **What a chat holds**: the threads in every folder but Trash and Spam, archived ones too. Threads that hold only drafts are left out. A thread whose first message was deleted keeps that message's people. The line and the time of a chat come from its newest message that was sent or received: an unsent draft changes neither.
- **The timeline lists threads, not messages**, ordered by the newest message of each. Each entry is the thread's first message with a plain preview and the number of replies. Replies show only in the thread pane.
- **Sending**: the box under the timeline starts a new thread to the chat's people, from the chat's account. A reply is written in the thread pane; in a group its main button answers everyone. A reply that is there already (open, closed or saved) keeps its mode and its people: R and the main button open it as it is, and a reply that is out of sight never gets more people. Drafts, undo send and the Outbox are the existing ones.
- **Who a mail from the box goes to**: the people of the chat, all in To, never an own address of any account. It is from the address of the account that the chat's newest thread names. The box shows both, and they stay as they are from the first letter of a text: a sync, a renamed or changed chat and a switch of chats never change the people of a written text. When the chat has other people by then, the box says so. A Reply-To that differs from From is not used: the chat shows the From address, and the mail goes to what the person sees. The box is off when nobody but the person is in the chat, and when every address is a no-reply one.
- **A sent mail shows in its chat at once**, with how far it is, until the server's copy takes its place. It never shows beside the copy.
- **A text in the box is a draft of its chat.** It is in one place: opened in the sheet or a window, it leaves the box; when the store on this device loses the draft (an agent discarded it), it leaves the box too. This does not cover another device: when another mail app sends or deletes the server's copy, the local draft stays, in the box and in Drafts, and can be sent again. The engine did this before chat mode.
- **A name never hides an address.** A sender writes their own name. Chat mode takes line breaks, direction marks and characters of no width out of it, and shows the address in place of a name that reads as an address or that two people of the chat have. The box shows the address of a person in full, before the name.
- **Reading**: a thread is read when it opens in the pane, as in Classic. A chat has Mark all as read.
- **Choices in Settings › Appearance**, only while Mail view is Chat: bubbles or flat rows, the spacing, a thread beside the chat or in its place, the section Automated, and what Enter does in the box. The defaults are bubbles, comfortable, beside, shown, and Enter adds a line. The section Automated is only left out of the list: Find a chat, a search and a notification still open its chats, and no mail changes. Where Enter sends, Shift Enter adds a line, Enter never sends while an input method composes or while the key is held down, and the keyboard stays in the box after a send, so that the next letters are not keys of the mail. Replies keep Ctrl Enter: their editor uses Enter for lists.
- **Read receipts**: Hyperbox never asks for one and never sends one. Incoming ones are not in chats. They stay in the normal folders. A mail is a receipt only when its parts say so and it has nothing else; a delivery failure and every unclear report show.

## How
- `hyperbox-store` reads the first message and the state of each thread (`chats.rs`), outside the `Store` contract, as `contacts.rs` does. The app groups them in memory (`crates/core/src/chats.rs`) and then reads only the threads that changed: the engine's event names only the account, so the store's connection notes the threads it writes, in memory (`changed.rs`).
- There is **no schema change and no contract change**. A store used by this fork still opens in the original Hyperbox, and a merge from upstream cannot collide with a migration of ours.
- `ThreadListModel` gets a view of one chat: a list of thread ids, read with the contract's `matching_thread_ids` and `thread_rows`. Paging, live updates, archive, delete and sending rows stay the same code.

## Consequences
- Grouping costs memory for each thread and one scan at the start (measured in ticket T-015).
- Chat mode depends on the thread list and the thread pane: a change there must be checked in both views.
