# T-008: Send from chat

- **Priority**: P0
- **Importance**: High
- **Complexity**: L (large)
- **Depends on**: T-007

## Goal
The box under the chat sends a new email to the chat's people from the chat's account.

## Tasks
- [x] Add the box: optional subject, text, Send, and a button for the full composer.
- [x] Use the first line as the subject when the subject is empty.
- [x] Show the recipients before sending.
- [x] In a group, the thread's main reply answers everyone.
- [x] Use the existing drafts, undo send and Outbox. Keep the text when sending fails or the chat changes.
- [x] Turn the box off for no-reply senders.

## Done when
- [x] Tests check the exact From, To, Cc and subject for a person, a group and an alias.
- [x] A failed send loses no text.
- [x] The demo sends and undoes a message.

## Log
**What it does**
- `ChatBox.qml` is the box, `ChatDrafts.qml` holds its texts: one composition for each chat. The box shows that composition and Send sends it, so there is no second copy that can differ.
- The people (all in To, never Cc or Bcc) and the account are taken at the first letter and stay. A sync, a renamed or changed chat, a switch of chats or a double Send changes nothing. When the chat has other people by then, or the address it is from is gone, the box says so.
- Drafts, undo send, the Outbox and the checks before a send are the ones of the composer. Undo and Edit put the text back in the box of its own chat, from any chat; over a newer text it opens in the sheet.
- In a group's chat the reply buttons and R answer everyone. Classic, the folders and a chat with one person keep the setting.
- Toasts in a chat sit above the box. Before, the pill could hide the people of the next mail.

**Decisions**
- **Ctrl/Cmd+Enter sends, Enter is a line break**, as in the composer (`compose.send`), so no mail leaves by accident. After Send the keys go to the messages: Z takes the mail back.
- Opening a chat does not put the keyboard in the box.
- **Own addresses of every account are never recipients.** A chat with only own addresses is off.
- **Off for no-reply** only when all addresses are no-reply ones. A group with one person who reads mail stays on, and the box shows everyone.
- **Reply-To is not used.** The mail goes to the From address that the chat shows, never to an address the person did not see.
- The mail is from the account's address that the newest thread of the chat names, else the account's own address.
- No subject: the first line with text, at most 78 characters. The box shows it before Send. Undo gives the subject field back as it was.
- A box text is a normal draft that names its chat (`chat`). Opened in the sheet or a window it leaves the box. When the store on this device loses it (an agent discarded it) it leaves the box; words written since then stay as a new draft. A draft that another device sent stays here and can be sent again: T-026.
- A chat that is gone leaves its text in Drafts, with a toast that opens it. When the account goes, the text on show opens in the sheet with no From.

**Faults found by the tests**
- `no_reply` in `hyperbox-mime` expected lower case: the box stayed on for `No-Reply@`. Repaired there.
- The deliberate breaks showed that no test wrote more letters after the chat's people changed. Added.

**Checks**
- New tests: `tst_ChatSend` (the From, To, Cc and subject of 7 mails read back from the server's copy: person, group, list, alias, other account, line breaks in the subject and the text), `tst_ChatDrafts`, `tst_ChatSendOffline`, `tst_ChatSendRefused`, `tst_ChatSendSignedOut`, `a_mail_from_a_chat_goes_to_its_people_and_nobody_else` in `compose_send.rs` (the bytes that leave: names with commas, quotes, umlauts and a hidden `Bcc:`, a Reply-To that differs, own addresses, a subject with line breaks), 4 in `core/chats.rs`, 1 in `chat_book.rs`.
- Break tests: 18 in QML and 4 in Rust. 21 seen to fail. The last one (own addresses left in the chat's people) changes no mail, because `to` leaves them out a second time.
- fmt passed. clippy on core, mime and hyperbox (all targets) passed with T-019's `collapsible_if` allowed.
- Rust, core, mime and hyperbox: 845 run, 844 passed, 1 failed (`a_huge_file_stops_the_session`, T-019). The QML runner was left out. keymap: 69 of 69 passed.
- QML, full run: 380 run, 377 passed, 3 failed: the quarantined `ComposeCcBcc`, `SettingsSending` and `ThreadFold`, at the steps that T-018 names.
- Classic, `LayoutsApp` at 1440x900 against `target/chat-baseline`: the files are equal, dark and light.
- Captures looked at in dark and light, wide and narrow (`.agent/captures/008/`, not in git): empty, writing, long text, group, 24 people, changed people, no-reply, sending, offline, refused.
- The demo app (`hb.py run`) started with Chat on and stopped cleanly. Nobody clicked in it: no tool on this Mac can do that without taking the owner's keyboard. The demo's mail is sent and undone with real clicks and keys on the app's window by `tst_ChatDrafts`.

**Open**
- A sent mail shows in the chat only when the server's copy is there. Until then the pill and the Outbox show it (T-009).
- The To line of a group names the people; a click opens the list with every address. Names that only look alike (a Cyrillic letter in a Latin name) are not found: the list shows the addresses.
- Two chats with two people of the same name have the same name in the chat list. The head and the box show the address.
- Two chats with the same person in two accounts look alike but for the account line and the From in the box.
- `notifications@`, `postmaster@` and `bounces@` count as no-reply, as in the rule for automated mail.
- When an account goes, the texts of its other chats go with its drafts, as other drafts do.
- A thread in its own window keeps the reply setting, in a group too.
- The box has no files, formats, spelling or Send later. The button beside Send opens the full composer with the same text and people.

**Review: "do not merge yet", five findings**
1. *A private reply came back as a reply to all.* In Chat, R and the main reply button now open the reply that is there (open, closed or saved) with its own mode and people (`ComposeFlow.heldReply`, `heldTo`). Any other way (Shift+R, a message's Reply all, a thread in its own window) opens a hidden reply as it is when the new mode has more people (`reopened`); fewer people is allowed, so Shift+R still makes a reply to all private. On the open box, Reply all of a message and the mode switch add people, and the box shows them. No key takes an open text to another message (`answered`). The palette has no reply command. Classic switches as before. Test: `tst_ChatReply` (open, Esc, saved, restart, another message, a forward, full view, Send and Undo, a thread in its own window, Classic). It failed at 8 places before the fix.
   - Found by it: a compose window did not save a change of the mode or of the people alone, so a reply made private there and closed came back to everyone. The sheet and the reply box did save it. One line, for Classic too.
2. *A name could hide the address.* `core/names.rs` takes control characters, line breaks, direction marks and characters of no width out of names. It is used for chats, recipients, suggestions and message views; names without such characters stay as they are in Classic. Chat mode shows the address in place of a name that has "@", "<" or ">", or that two people have (`Book`, `Format.whoLabels`): in the box, its list of all people, the hint, the head, the chat list, the reply chips and the line of a closed reply. In the box the address of one person comes first and wraps, never cut; the name takes the room that is left. In a group the addresses come before the names. Names in a list lose their commas. Tests: `tst_ChatNames` at 1440, 700 and the smallest width, 3 in `names.rs`, 2 in `chats.rs`, 4 in the app crate.
3. *Text.* The ADR, the comment and this log said that a draft sent on another device leaves the box. Corrected; T-026 has the steps.
4. *Undo crossed chats.* The fields forget their undo steps when the chat or the mail changes. Test: `tst_ChatDrafts` (both empty, one empty, both with a text, after Send, body and subject). 25 checks failed before the fix.
5. *Test gap.* `a_new_mail_is_from_an_address_of_the_account_of_the_chat` fails when `from` takes any account's address.

Decision for the owner to know: a name such as "Kevin @ Linear" shows as the address in chats.

Checks after the fixes:
- fmt passed. clippy passed on the workspace with T-019's `collapsible_if` allowed and without its broken example.
- Rust, the workspace without the QML runner: 3435 run, 3431 passed, 4 failed. All four are in T-019.
- QML, full run: 382 run, 378 passed, 4 failed: the quarantined `ComposeCcBcc`, `SettingsSending` and `ThreadFold` (T-018), and `ReaderWindow` at step 7, the flaky step in T-024. It failed 3 of 6 runs alone.
- Classic, `LayoutsApp`: byte-equal, dark and light.
- 22 deliberate breaks in QML: 21 seen to fail. The last one only changes where a long line breaks.
- Capture looked at: a disguised name in the narrowest window, light (`.agent/captures/008/disguise-light-classic-640x700.png`, not in git).
