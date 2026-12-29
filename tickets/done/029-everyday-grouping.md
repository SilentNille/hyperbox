# T-029: Pin, rename and own sections

- **Priority**: P1
- **Importance**: High
- **Complexity**: M (medium)
- **Depends on**: T-027

## Goal
A person orders the chat list their own way with a right click.

## Tasks
- [x] A menu on a chat in the list, by right click and by keyboard, with Pin, Rename and Move to section.
- [x] Pinned chats on top.
- [x] A name of the person's own for a chat; the address still shows in the head and the box.
- [x] Own sections: make, rename, order, fold, delete. A deleted section gives its chats back to People or Groups.
- [x] Keep all of it in the settings, as `appearance/chatMerges` does. Mail never changes.

## Done when
- [x] Tests cover each action, a restart, a merged chat, and a chat whose mail is gone.

## Log

2026-12-29
- **Menu of a chat** (right click, Menu key, Shift F10): Pin or Unpin, Rename…, Move to section…. The last one opens a picker with the sections, the chat's own kind (People, Groups or Automated) and New section; a name typed there makes the section at once.
- **Menu of an own section**: Rename…, Move up, Move down, Delete section, with Undo. A click on its head folds it, and the fold is kept.
- **Where a chat shows**: Pinned, own sections, People, Groups, Automated; in one place only. A move to a section takes the pin off, so the person sees where the chat went.
- **Own name**: the head and the box still show the address; a group's head lists the addresses of its people. A name that reads as an address is refused.
- **Kept in** `appearance/chatArrangement` (`crates/core/src/arrange.rs`). No contract or schema change.
- **Hyperbox file**: carries the setting. What is here wins over the file.
- **Not in the settings of agents** (`crates/mcp`): the setting holds the addresses of people, and an agent with the Appearance box could read them, or give a chat a name that misleads. `chatMerges` is not there either.
- **No row in Settings**: every choice is made in the list. The closed part of Settings › Appearance is T-030.
- **Icon**: `pin` (Lucide) is new in `icons.js`.
- **Tests**: `tst_ChatArrange` (each action, mouse and keys, restart, merged and separated chat, mail that is gone and comes back, hidden Automated), five tests in `arrange.rs` for the choices and one for the join, one in `chat_book.rs`, one in the Hyperbox file. Eight breaks in the QML and six in `arrange.rs` were each caught. The tests in `chat_book.rs` and of the Hyperbox file were not seen to fail.
- **Results**: fmt and clippy clean (`collapsible_if` allowed). Rust (core, tokens, ui, app without `qml_tests`): 833 run, 832 passed, 1 failed: `a_huge_file_stops_the_session`, as in the baseline (T-019). QML (chat, settings, menus, dialogs): 36 run, 35 passed, 1 failed: the quarantined `SettingsSending`. The full QML set was not run.
- **Classic**: the captures in both themes differ from the baseline only in one row that the mouse pointer was over. The rest has the same pixels.
- **Captures**: list, menu of a chat, rename, picker and menu of a section, dark and light. `arranged` needed a second try ("the layout never settled").

Known limits:
- The choices belong to the exact people of a chat. When a new own address of the account changes who the people are, the chat has a new key and starts without them.
- Two chats can get the same own name. The list then shows it twice; the tooltip, the head and the box show the addresses.
- The head of a named group shows at most two lines of addresses. The box can show everyone.
- "Merge with…" finds a chat by address and the sender's name, not by the own name.
- Undo of a deleted section puts back the choices from before it, so a change made while the toast is open is lost.
- The fold of Pinned, People, Groups and Automated is still not kept after a restart.
- There is no button for the menu: a person has to try the right click.
