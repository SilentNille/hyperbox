//! The Threads that chats show (docs/adr/0031).

use hyperbox_core::chats::ChatThread;
use hyperbox_core::contract::query::{Clause, FolderRef, Term};

use super::*;
use crate::chat_thread_in;

fn clean(role: FolderRole) -> Clause {
    Clause {
        negated: true,
        term: Term::In(FolderRef::Role(role)),
    }
}

/// The Threads as the demo reads them: with the `Store` contract only.
fn by_contract(store: &SqliteStore) -> Vec<ChatThread> {
    let query = Query {
        clauses: vec![clean(FolderRole::Trash), clean(FolderRole::Spam)],
    };
    let rows = store.threads(&query, ALL).unwrap();
    rows.iter()
        .filter_map(|row| {
            let messages = store.thread(row.id).unwrap();
            chat_thread_in(row, messages.iter().map(|(meta, _)| meta))
        })
        .collect()
}

fn sorted(mut threads: Vec<ChatThread>) -> Vec<ChatThread> {
    threads.sort_by_key(|t| t.id);
    threads
}

fn in_folder(account: AccountId, id: &str, folder: FolderId) -> MessageMeta {
    MessageMeta {
        folders: vec![folder],
        ..message(account, id)
    }
}

#[test]
fn a_thread_has_the_people_of_its_first_message_and_the_state_of_its_newest() {
    let mut f = fixture();
    f.add(&MessageMeta {
        cc: vec![person("Omar", "omar@example.org")],
        bcc: vec![person("Hidden", "hidden@example.net")],
        ..in_folder(f.account, "a", f.inbox)
    });
    f.add(&MessageMeta {
        from: person("Nour", "nour@example.net"),
        to: vec![person("Sam Lee", "sam@example.org")],
        date: 2_000,
        ..reply(f.account, "b", "a")
    });
    let threads = f.store.chat_threads(f.account).unwrap();
    assert_eq!(threads.len(), 1);
    let t = &threads[0];
    assert_eq!(t.from.email, "sam@example.org");
    let to: Vec<&str> = t.recipients.iter().map(|a| a.email.as_str()).collect();
    assert_eq!(to, ["me1@example.com", "omar@example.org"], "no Bcc");
    assert_eq!((t.date, t.snippet.as_str()), (2_000, "snippet b"));
    assert_eq!(t.last_from.email, "nour@example.net");
    assert!(t.unread);
}

#[test]
fn trash_spam_and_drafts_are_in_no_chat() {
    let mut f = fixture();
    let folders = f
        .store
        .set_folders(
            f.account,
            &[
                folder("INBOX", "Inbox", Some(FolderRole::Inbox)),
                folder("Archive", "Archive", Some(FolderRole::Archive)),
                folder("Trash", "Trash", Some(FolderRole::Trash)),
                folder("Spam", "Spam", Some(FolderRole::Spam)),
            ],
        )
        .unwrap();
    let (trash, spam) = (folders[2].id, folders[3].id);
    let draft = Flags {
        draft: true,
        ..Flags::default()
    };
    f.add(&in_folder(f.account, "inbox", folders[0].id));
    f.add(&in_folder(f.account, "archived", folders[1].id));
    f.add(&in_folder(f.account, "trashed", trash));
    f.add(&in_folder(f.account, "spam", spam));
    f.add(&MessageMeta {
        flags: draft,
        ..message(f.account, "draft")
    });
    // The first mail was deleted, a reply was not: the thread stays, with its people.
    f.add(&in_folder(f.account, "first", trash));
    f.add(&MessageMeta {
        from: person("Nour", "nour@example.net"),
        folders: vec![folders[0].id],
        date: 2_000,
        ..reply(f.account, "answer", "first")
    });

    let threads = sorted(f.store.chat_threads(f.account).unwrap());
    let ids: Vec<ThreadId> = threads.iter().map(|t| t.id).collect();
    assert_eq!(
        ids,
        [
            f.thread_of("inbox"),
            f.thread_of("archived"),
            f.thread_of("first")
        ]
    );
    assert_eq!(threads[2].from.email, "sam@example.org");
    assert_eq!(threads, sorted(by_contract(&f.store)), "the demo's way");
}

#[test]
fn a_read_has_the_threads_of_one_account() {
    let mut f = fixture();
    let second = f.store.add_account(&imap_account(2)).unwrap();
    f.add(&in_folder(f.account, "a", f.inbox));
    f.add(&message(second, "b"));
    let ids = |account| -> Vec<AccountId> {
        let threads = f.store.chat_threads(account).unwrap();
        threads.iter().map(|t| t.account).collect()
    };
    assert_eq!(ids(f.account), [f.account]);
    assert_eq!(ids(second), [second]);
}
