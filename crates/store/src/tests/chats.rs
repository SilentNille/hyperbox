//! The Threads that chats show (docs/adr/0031).

use std::collections::BTreeMap;

use hyperbox_core::chats::{Book, ChatThread};
use hyperbox_core::contract::query::Term;

use super::*;
use crate::{chat_thread_in, opener_in};

/// The Threads as the demo reads them: with the `Store` contract only.
fn by_contract(store: &SqliteStore, account: AccountId, hidden: &[FolderId]) -> Vec<ChatThread> {
    let query = Query::default().and(Term::Account(account));
    let rows = store.threads(&query, ALL).unwrap();
    rows.iter()
        .filter_map(|row| {
            let messages = store.thread(row.id).unwrap();
            let messages: Vec<_> = messages.iter().map(|(meta, _)| meta).collect();
            chat_thread_in(row, &messages, hidden)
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
    // A draft dated before the first mail does not choose the people.
    f.add(&MessageMeta {
        from: person("Me", "me1@example.com"),
        to: vec![person("Nour", "nour@example.net")],
        flags: Flags {
            draft: true,
            seen: true,
            ..Flags::default()
        },
        date: 500,
        ..reply(f.account, "draft", "a")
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
    // A draft of an answer does not bring a deleted mail back.
    f.add(&in_folder(f.account, "gone", trash));
    f.add(&MessageMeta {
        flags: draft,
        date: 2_000,
        ..reply(f.account, "unsent", "gone")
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
    let demo = by_contract(&f.store, f.account, &[trash, spam]);
    assert_eq!(threads, sorted(demo), "the demo's way");
}

#[test]
fn an_unsent_answer_and_a_deleted_mail_are_not_the_last_word() {
    let mut f = fixture();
    let folders = f
        .store
        .set_folders(
            f.account,
            &[
                folder("INBOX", "Inbox", Some(FolderRole::Inbox)),
                folder("Trash", "Trash", Some(FolderRole::Trash)),
            ],
        )
        .unwrap();
    f.add(&in_folder(f.account, "a", folders[0].id));
    f.add(&MessageMeta {
        from: person("Nour", "nour@example.net"),
        folders: vec![folders[0].id],
        date: 2_000,
        ..reply(f.account, "b", "a")
    });
    f.add(&MessageMeta {
        folders: vec![folders[1].id],
        date: 3_000,
        ..reply(f.account, "deleted", "a")
    });
    f.add(&MessageMeta {
        from: person("Me", "me1@example.com"),
        flags: Flags {
            draft: true,
            seen: true,
            ..Flags::default()
        },
        date: 4_000,
        ..reply(f.account, "unsent", "a")
    });
    let threads = f.store.chat_threads(f.account).unwrap();
    assert_eq!(threads.len(), 1);
    let t = &threads[0];
    assert_eq!((t.date, t.snippet.as_str()), (2_000, "snippet b"));
    assert_eq!(t.last_from.email, "nour@example.net");
    let demo = by_contract(&f.store, f.account, &[folders[1].id]);
    assert_eq!(threads, demo, "the demo's way");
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

#[test]
fn the_opener_is_the_first_message_that_is_no_draft() {
    let mut f = fixture();
    f.add(&MessageMeta {
        flags: Flags {
            draft: true,
            ..Flags::default()
        },
        date: 500,
        ..reply(f.account, "draft", "a")
    });
    let file = |name: &str, inline| AttachmentInfo {
        name: name.into(),
        mime_type: "application/pdf".into(),
        size: 9,
        part: "2".into(),
        inline,
    };
    f.add(&MessageMeta {
        attachments: vec![file("plan.pdf", false), file("logo.png", true)],
        ..in_folder(f.account, "a", f.inbox)
    });
    f.add(&MessageMeta {
        date: 2_000,
        attachments: vec![file("reply.pdf", false)],
        ..reply(f.account, "b", "a")
    });
    let thread = f.thread_of("a");
    let openers = f.store.openers(&[thread]).unwrap();
    assert_eq!(openers.len(), 1);
    assert_eq!(openers[0].text, "snippet a");
    assert_eq!((openers[0].thread, openers[0].date), (thread, 1_000));
    let files: Vec<_> = openers[0].files.iter().map(|f| f.name.as_str()).collect();
    assert_eq!(files, ["plan.pdf"], "its own files, no image of its text");
    let messages = f.store.thread(thread).unwrap();
    let demo = opener_in(thread, messages.iter().map(|(meta, _)| meta));
    assert_eq!(demo.as_ref(), openers.first());
}

/// The chats keep the Threads in memory and read only those that `changed_threads` names: after
/// each kind of write that must give what a read of the whole Account gives.
#[test]
fn reading_the_changed_threads_gives_what_a_full_read_gives() {
    let mut f = fixture();
    let folders = [
        folder("INBOX", "Inbox", Some(FolderRole::Inbox)),
        folder("Bin", "Bin", None),
        folder("Trash", "Trash", Some(FolderRole::Trash)),
    ];
    let ids = f.store.set_folders(f.account, &folders).unwrap();
    let (account, trash) = (f.account, ids[2].id);
    let changed = f.store.changed_threads().unwrap();
    assert!(changed.take().is_none(), "the first read is of everything");
    let mut kept: BTreeMap<ThreadId, ChatThread> = BTreeMap::new();
    let mut check = |store: &SqliteStore, step: &str, names: bool| {
        let written = changed.take();
        assert_eq!(written.is_some(), names, "{step}");
        let found = if let Some(ids) = written {
            assert!(!ids.is_empty(), "{step}");
            kept.retain(|id, _| !ids.contains(id));
            let ids: Vec<_> = ids.into_iter().collect();
            store.chat_threads_of(&ids).unwrap()
        } else {
            kept.clear();
            store.chat_threads(account).unwrap()
        };
        kept.extend(found.into_iter().map(|t| (t.id, t)));
        let full = sorted(store.chat_threads(account).unwrap());
        assert_eq!(kept.values().cloned().collect::<Vec<_>>(), full, "{step}");
        full.len()
    };
    f.add(&in_folder(account, "a", ids[0].id));
    f.add(&in_folder(account, "b", ids[0].id));
    f.add(&in_folder(account, "c", ids[1].id));
    assert_eq!(check(&f.store, "new mail", true), 3);
    let seen = Flags {
        seen: true,
        ..Flags::default()
    };
    f.store.set_flags(account, "a", seen).unwrap();
    check(&f.store, "read", true);
    let mut both = reply(account, "d", "a");
    both.references = vec!["a@example.com".into(), "b@example.com".into()];
    f.add(&both);
    assert_eq!(check(&f.store, "two threads are one", true), 2);
    f.store.set_message_folders(account, "d", &[trash]).unwrap();
    check(&f.store, "to Trash", true);
    f.store.set_folders(account, &folders).unwrap();
    f.store.set_flags(account, "a", Flags::default()).unwrap();
    check(&f.store, "the same folders name nothing", true);
    f.store.delete_message(account, "d").unwrap();
    check(&f.store, "deleted", true);
    let bin = [
        folders[0].clone(),
        folder("Bin", "Bin", Some(FolderRole::Trash)),
        folders[2].clone(),
    ];
    f.store.set_folders(account, &bin).unwrap();
    assert_eq!(check(&f.store, "a folder is Trash now", false), 1);
}

/// Two people who have nothing to do with each other: a header, or the provider, says that the mail
/// of the second one answers the first one's.
#[test]
fn unrelated_people_that_a_header_joins_have_a_chat_each() {
    for provider in [false, true] {
        let mut f = fixture();
        let thread = provider.then(|| "t1".to_owned());
        f.add(&MessageMeta {
            provider_thread: thread.clone(),
            ..in_folder(f.account, "friend", f.inbox)
        });
        let customer = person("Customer", "customer@example.net");
        f.add(&MessageMeta {
            from: customer.clone(),
            date: 2_000,
            folders: vec![f.inbox],
            provider_thread: thread,
            ..if provider {
                message(f.account, "customer")
            } else {
                reply(f.account, "customer", "friend")
            }
        });
        assert_eq!(f.thread_count(), 1, "the store has them in one thread");
        let threads = f.store.chat_threads(f.account).unwrap();
        assert_eq!(
            threads,
            by_contract(&f.store, f.account, &[]),
            "the demo's way"
        );
        let mut book = Book::default();
        book.set_accounts([(f.account, vec!["me1@example.com".into()])]);
        book.replace(f.account, threads);
        let people: Vec<Vec<String>> = (book.chats().iter())
            .map(|c| c.to.iter().map(|p| p.email.clone()).collect())
            .collect();
        assert_eq!(people, [["customer@example.net"], ["sam@example.org"]]);
    }
}

/// What makes a chat unread is what it shows: no draft, nothing in Trash or Spam.
#[test]
fn unread_drafts_and_deleted_mail_leave_no_badge() {
    let mut f = fixture();
    let folders = f
        .store
        .set_folders(
            f.account,
            &[
                folder("INBOX", "Inbox", Some(FolderRole::Inbox)),
                folder("Trash", "Trash", Some(FolderRole::Trash)),
                folder("Spam", "Spam", Some(FolderRole::Spam)),
            ],
        )
        .unwrap();
    let (inbox, trash, spam) = (folders[0].id, folders[1].id, folders[2].id);
    let seen = Flags {
        seen: true,
        ..Flags::default()
    };
    for (id, folder, draft, unread) in [
        ("draft", inbox, true, false),
        ("trashed", trash, false, false),
        ("junk", spam, false, false),
        ("new", inbox, false, true),
    ] {
        let first = format!("first-{id}");
        f.add(&MessageMeta {
            flags: seen,
            ..in_folder(f.account, &first, inbox)
        });
        f.add(&MessageMeta {
            folders: vec![folder],
            date: 2_000,
            flags: Flags {
                draft,
                ..Flags::default()
            },
            ..reply(f.account, id, &first)
        });
        let threads = f.store.chat_threads_of(&[f.thread_of(id)]).unwrap();
        assert_eq!(threads[0].unread, unread, "{id}");
    }
    let threads = sorted(f.store.chat_threads(f.account).unwrap());
    let demo = by_contract(&f.store, f.account, &[trash, spam]);
    assert_eq!(threads, sorted(demo), "the demo's way");
}
