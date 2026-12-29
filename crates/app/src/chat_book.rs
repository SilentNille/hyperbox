//! `ChatBook`: the chats of the mail (docs/adr/0031) for the chat list. The app keeps one
//! [`Book`], read off the GUI thread; after that it reads only the Threads that changed. Nothing
//! is read before the first `ChatBook` is made, so Classic does not pay for it.
//!
//! `json`: `{ pinned, own, people, groups, automated }`, each `{ total, unread, chats: [Chat] }` with
//! at most `limit` chats, newest first (`hyperbox_core::chats::Chat`, with [`closed`] and what the
//! person chose for it). `own` is a list of these, with the `id`, `name` and `closed` of the
//! section. A chat is in one of them only.

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qproperty(QString, json, READ, NOTIFY)]
        // The first read is not in yet.
        #[qproperty(bool, loading, READ, NOTIFY)]
        // Why the chats did not load; empty when they did.
        #[qproperty(QString, error, READ, NOTIFY)]
        // Chosen chat (`current`) as JSON, also while the filter hides it; empty without one.
        #[qproperty(QString, current_json, READ, NOTIFY, cxx_name = "currentJson")]
        type ChatBook = super::ChatBookRust;

        /// What `json` shows: one Account or all (-1), the chats whose people match `filter`, and
        /// at most `limit` of each section.
        #[qinvokable]
        #[cxx_name = "setView"]
        fn set_view(self: Pin<&mut ChatBook>, account: f64, filter: &QString, limit: i32);

        /// The chat that `currentJson` shows.
        #[qinvokable]
        #[cxx_name = "setCurrent"]
        fn set_current(self: Pin<&mut ChatBook>, key: &QString);

        /// The key of the chat that holds the thread; empty when none does.
        #[qinvokable]
        #[cxx_name = "chatOf"]
        fn chat_of(self: &ChatBook, thread: f64) -> QString;

        /// The chat has mail of the thread.
        #[qinvokable]
        fn holds(self: &ChatBook, key: &QString, thread: f64) -> bool;

        /// The ids of the chat's unread Threads, as a JSON list.
        #[qinvokable]
        #[cxx_name = "unreadIn"]
        fn unread_in(self: &ChatBook, key: &QString) -> QString;

        /// The chat is there.
        #[qinvokable]
        fn has(self: &ChatBook, key: &QString) -> bool;

        /// The chats that the person merged, as the settings keep them (`hyperbox_core::merges`).
        #[qinvokable]
        #[cxx_name = "setMerges"]
        fn set_merges(self: &ChatBook, text: &QString);

        /// The key of the chat that has the mail of the chat `key`, which can be merged.
        #[qinvokable]
        fn resolve(self: &ChatBook, key: &QString) -> QString;

        /// The settings' text with two chats of one person each merged; as it is for any other two.
        #[qinvokable]
        fn merged(self: &ChatBook, one: &QString, other: &QString) -> QString;

        /// The settings' text with the merged chat `key` taken apart.
        #[qinvokable]
        fn separated(self: &ChatBook, key: &QString) -> QString;

        /// The settings' text with the one sender of the chat `key` marked as automated or as a
        /// person; as it is for a chat with more people.
        #[qinvokable]
        fn marked(self: &ChatBook, key: &QString, automated: bool) -> QString;

        /// The settings' text with the thread, which the chat `key` holds, in the chat `to` of its
        /// account, or in its own chat again (an empty `to`).
        #[qinvokable]
        fn moved(self: &ChatBook, key: &QString, thread: f64, to: &QString) -> QString;

        /// The person's pins, names and sections, as the settings have them
        /// (`hyperbox_core::arrange`). A book without them has the chats by kind.
        #[qinvokable]
        #[cxx_name = "setArrangement"]
        fn set_arrangement(self: Pin<&mut ChatBook>, text: &QString);

        /// The settings' text after a change (`hyperbox_core::arrange::Change` as JSON) of the chat
        /// `key`, or of a section.
        #[qinvokable]
        fn arranged(self: &ChatBook, key: &QString, change: &QString) -> QString;

        /// The person pinned the chat or put it in a section.
        #[qinvokable]
        fn placed(self: &ChatBook, key: &QString) -> bool;
    }

    impl cxx_qt::Initialize for ChatBook {}
    impl cxx_qt::Threading for ChatBook {}
}

use std::collections::HashMap;
use std::pin::Pin;
use std::sync::{
    Arc, Mutex, MutexGuard, OnceLock, PoisonError, RwLock, RwLockReadGuard, RwLockWriteGuard,
};

use cxx_qt::{CxxQtType, Threading};
use cxx_qt_lib::QString;
use hyperbox_core::arrange::{Arrangement, Choice};
use hyperbox_core::chats::{Book, Chat, ChatMessage, ChatThread, Opener, Section, people_in};
use hyperbox_core::contract::Result;
use hyperbox_core::contract::model::{
    Account, AccountId, Address, FolderId, FolderRole, MessageBody, MessageId, MessageMeta,
    ThreadId, ThreadRow,
};
use hyperbox_core::contract::query::{Query, Term};
use hyperbox_core::contract::store::{Page, Store};
use hyperbox_core::merges::{Kind, Merges};
use hyperbox_mcp::settings::account_key;
use hyperbox_store::{chat_thread_in, opener_in};
use hyperbox_sync::{Event, Part};
use serde_json::json;
use tokio::sync::broadcast::error::RecvError;
use tokio::sync::watch;

use crate::compose::sender::own_addresses;
use crate::service::{Service, service};

/// The state of the reads: how many are in, and why the last one failed.
#[derive(Debug, Clone, Default)]
pub(crate) struct Reads {
    done: u64,
    error: String,
}

struct Shared {
    /// A read-write lock: the GUI thread asks the book while another thread groups the chats.
    book: RwLock<Book>,
    reads: watch::Sender<Reads>,
    /// Taken after `book`, never before it.
    merges: Mutex<Merges>,
}

static SHARED: OnceLock<Shared> = OnceLock::new();

/// The book. The first call starts its reads.
fn shared() -> &'static Shared {
    SHARED.get_or_init(|| {
        service().spawn(keep_current(service()));
        Shared {
            book: RwLock::default(),
            reads: watch::Sender::default(),
            merges: Mutex::default(),
        }
    })
}

fn book() -> RwLockReadGuard<'static, Book> {
    let book = &shared().book;
    book.read().unwrap_or_else(PoisonError::into_inner)
}

fn change() -> RwLockWriteGuard<'static, Book> {
    let book = &shared().book;
    book.write().unwrap_or_else(PoisonError::into_inner)
}

fn merges() -> MutexGuard<'static, Merges> {
    let merges = &shared().merges;
    merges.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Gives the book the merges and the moved Threads of the accounts that are here. An id with another
/// address is another account.
fn apply<'a>(book: &mut Book, merges: &Merges, accounts: impl IntoIterator<Item = &'a Account>) {
    let accounts: Vec<_> = (accounts.into_iter())
        .map(|a| (a.id, account_key(a.id.0, &a.address)))
        .collect();
    book.set_merges(merges.groups(&accounts));
    book.set_moves(merges.moves(&accounts));
}

/// The account and the address of the key of a chat with one person; `None` for a group, a sender
/// of automated mail and mail to oneself.
fn one_person(key: &str) -> Option<(AccountId, &str)> {
    let (account, rest) = key.split_once('/')?;
    let email = rest.strip_prefix("p/")?;
    let account = AccountId(account.parse().ok()?);
    (!email.is_empty() && !email.contains(',')).then_some((account, email))
}

/// The account of the key of any chat.
fn account_of(key: &str) -> Option<AccountId> {
    key.split_once('/')?.0.parse().ok().map(AccountId)
}

/// The key of the account in the settings.
fn saved_key(account: AccountId) -> Option<String> {
    let accounts = service().watch_accounts();
    let address = accounts.borrow().get(&account)?.address.clone();
    Some(account_key(account.0, &address))
}

/// What the person chose for a chat, by the keys of the chats in it.
fn choice(
    arrangement: &Arrangement,
    accounts: &HashMap<AccountId, String>,
    keys: &[&str],
) -> Choice {
    arrangement.of(&saved(accounts, keys))
}

/// The keys of chats as the settings have them: the key of the account, and the rest. One of an
/// account that is not here is left out.
fn saved<'a>(
    accounts: &'a HashMap<AccountId, String>,
    keys: &[&'a str],
) -> Vec<(&'a str, &'a str)> {
    let saved = |key: &&'a str| {
        let account = accounts.get(&account_of(key)?)?;
        Some((account.as_str(), key.split_once('/')?.1))
    };
    keys.iter().filter_map(saved).collect()
}

/// The Threads of the chat `key`, newest first.
pub(crate) fn threads(key: &str) -> Vec<ThreadId> {
    book().threads(key)
}

/// Keeps those of the Threads that the chat `key` holds, each as a whole.
pub(crate) fn keep_in(key: &str, ids: &mut Vec<ThreadId>) {
    let book = book();
    ids.retain(|id| book.holds(key, *id) && !book.is_split(*id));
}

/// The chats that the Thread with these Messages is in: `Book::split`. Empty for a whole one, and
/// before the first `ChatBook` is made.
pub(crate) fn split(
    thread: ThreadId,
    messages: &[(MessageMeta, MessageBody)],
) -> Vec<(String, Vec<MessageId>)> {
    let (Some(shared), Some((first, _))) = (SHARED.get(), messages.first()) else {
        return Vec::new();
    };
    let mut found: Vec<ChatMessage> = (messages.iter())
        .map(|(m, _)| ChatMessage::of(m, &[]))
        .collect();
    found.sort_by_key(|m| (m.date, m.id));
    let book = shared.book.read().unwrap_or_else(PoisonError::into_inner);
    book.split(first.account, thread, &found)
}

/// Which of these Messages of one Thread the chat `key` has: `None` for all of them, also
/// without a chat (an empty key). A split Thread that the chat has nothing of gives an empty
/// list, so an action from there changes nothing.
pub(crate) fn only(
    key: &str,
    thread: ThreadId,
    messages: &[(MessageMeta, MessageBody)],
) -> Option<Vec<MessageId>> {
    if key.is_empty() {
        return None;
    }
    let parts = split(thread, messages);
    if parts.is_empty() {
        return None;
    }
    let book = book();
    let key = book.resolve(key);
    let theirs = parts.into_iter().find(|(chat, _)| chat == key);
    Some(theirs.map(|(_, ids)| ids).unwrap_or_default())
}

/// What an action on the Thread from the chat `key` changes. It goes by the mail that is there
/// now, not by the last read of the book.
pub(crate) async fn part(s: &Service, thread: ThreadId, key: String) -> Result<Part> {
    let only = if key.is_empty() {
        None
    } else {
        (s.engine)
            .read(move |store| Ok(only(&key, thread, &store.thread(thread)?)))
            .await?
    };
    Ok(Part { thread, only })
}

/// Makes the rows of the chat `key` say what the chat has of each Thread: no read receipts, and
/// of a Thread that unrelated people share only the chat's own Messages.
pub(crate) fn fit(store: &dyn Store, key: &str, rows: &mut [ThreadRow]) -> Result<()> {
    // The lock is not held over the reads.
    let shared: Vec<bool> = {
        let book = book();
        rows.iter().map(|r| book.is_split(r.id)).collect()
    };
    for (row, _) in rows.iter_mut().zip(shared).filter(|(_, shared)| *shared) {
        let messages = store.thread(row.id)?;
        if let Some(ids) = only(key, row.id, &messages) {
            let theirs = messages.iter().map(|(m, _)| m);
            narrow(row, theirs.filter(|m| ids.contains(&m.id)));
        }
    }
    book().leave_out_receipts(key, rows);
    Ok(())
}

/// The row of only these Messages (oldest first) of its Thread.
fn narrow<'a>(row: &mut ThreadRow, messages: impl Iterator<Item = &'a MessageMeta>) {
    let messages: Vec<_> = messages.collect();
    let (Some(first), Some(last)) = (messages.first(), messages.last()) else {
        return;
    };
    row.subject = first.subject.clone();
    row.snippet = last.snippet.clone();
    row.date = last.date;
    row.count = messages.len() as u32;
    row.unread = messages.iter().any(|m| !m.flags.seen);
    row.starred = messages.iter().any(|m| m.flags.starred);
    row.automated = messages.iter().all(|m| m.automated);
    row.has_attachments = (messages.iter()).any(|m| m.attachments.iter().any(|a| !a.inline));
    row.senders.clear();
    for m in messages.iter().rev() {
        let known = |s: &Address| s.email.eq_ignore_ascii_case(&m.from.email);
        if !row.senders.iter().any(known) {
            row.senders.push(m.from.clone());
        }
    }
}

/// Reads every Account once, then the Threads that changed.
async fn keep_current(s: &'static Service) {
    let mut events = s.engine.events();
    let mut accounts = s.watch_accounts();
    let mut all = true;
    loop {
        // The threads of a new Account wait for a read that knows it.
        all |= accounts.has_changed().unwrap_or(false);
        let known: Vec<_> = accounts.borrow_and_update().values().cloned().collect();
        let own = known
            .iter()
            .map(|a| (a.id, own_addresses(std::slice::from_ref(a))));
        {
            let mut book = change();
            book.set_accounts(own.collect::<Vec<_>>());
            apply(&mut book, &merges(), &known);
        }
        let mut error = String::new();
        // Also before a read of everything: what is written from here on is for the next one.
        let written = s.written_threads().await.filter(|_| !all);
        all = false;
        if let Some(ids) = written {
            match read_some(s, ids.clone()).await {
                Ok(threads) => change().update(&ids, threads),
                Err(e) => error = e.to_string(),
            }
        } else {
            for a in known {
                match read(s, a.id).await {
                    Ok(threads) => change().replace(a.id, threads),
                    Err(e) => error = e.to_string(),
                }
            }
        }
        if !error.is_empty() {
            log::warn!("the chats did not load: {error}");
            all = true;
        }
        shared().reads.send_modify(|r| {
            r.done += 1;
            r.error = error;
        });
        // A sync saves several pages a second: the changes during this pause are one read.
        tokio::time::sleep(Service::BUSY).await;
        loop {
            tokio::select! {
                update = accounts.changed() => {
                    if update.is_err() {
                        return;
                    }
                    all = true;
                    break;
                }
                event = events.recv() => match event {
                    Ok(Event::ThreadsChanged { .. }) | Err(RecvError::Lagged(_)) => break,
                    Ok(_) => {}
                    Err(RecvError::Closed) => return,
                }
            }
        }
        tokio::time::sleep(Service::SETTLE).await;
        // The next read has what these name.
        events = events.resubscribe();
    }
}

/// The Account's Threads that are in a chat: the store file's query, or in the demo, the same
/// from the engine's store.
async fn read(s: &Service, account: AccountId) -> Result<Vec<ChatThread>> {
    match s
        .store_read(move |store| store.chat_threads(account).map(clean))
        .await
    {
        Some(read) => read,
        None => {
            (s.engine)
                .read(move |store| read_contract(store, account).map(clean))
                .await
        }
    }
}

/// Those of the Threads that are in a chat, from the store file.
async fn read_some(s: &Service, ids: Vec<ThreadId>) -> Result<Vec<ChatThread>> {
    let read = s.store_read(move |store| store.chat_threads_of(&ids).map(clean));
    read.await.unwrap_or_else(|| Ok(Vec::new()))
}

/// Makes the lines ready to show. On the thread that read them: a large Account has many.
fn clean(mut threads: Vec<ChatThread>) -> Vec<ChatThread> {
    for thread in &mut threads {
        thread.snippet = hyperbox_mime::chat_line(&thread.snippet);
    }
    threads
}

/// `SqliteStore::chat_threads` with the `Store` contract only. For a small store: one page holds
/// it, and it reads every Message.
fn read_contract(store: &dyn Store, account: AccountId) -> Result<Vec<ChatThread>> {
    let hidden: Vec<FolderId> = store
        .folders(account)?
        .into_iter()
        .filter(|f| matches!(f.role, Some(FolderRole::Trash | FolderRole::Spam)))
        .map(|f| f.id)
        .collect();
    let page = Page {
        before: None,
        limit: 10_000,
    };
    let mut found = Vec::new();
    for row in store.threads(&Query::default().and(Term::Account(account)), page)? {
        let messages = store.thread(row.id)?;
        let messages: Vec<_> = messages.iter().map(|(meta, _)| meta).collect();
        found.extend(chat_thread_in(&row, &messages, &hidden));
    }
    Ok(found)
}

/// The first Message that the chat `key` has of each of these Threads.
pub(crate) async fn openers(s: &Service, key: &str, ids: Vec<ThreadId>) -> Result<Vec<Opener>> {
    let shared: Vec<ThreadId> = {
        let book = book();
        ids.iter().copied().filter(|t| book.is_split(*t)).collect()
    };
    let asked = ids.clone();
    let read = match s.store_read(move |store| store.openers(&asked)).await {
        Some(read) => read,
        None => {
            (s.engine)
                .read(move |store| {
                    let mut found = Vec::new();
                    for id in ids {
                        let messages = store.thread(id)?;
                        found.extend(opener_in(id, messages.iter().map(|(meta, _)| meta)));
                    }
                    Ok(found)
                })
                .await
        }
    };
    let mut openers = read?;
    if !shared.is_empty() {
        openers.retain(|o| !shared.contains(&o.thread));
        let key = key.to_owned();
        let theirs = s.read(move |store| {
            let mut found = Vec::new();
            for id in shared {
                let messages = store.thread(id)?;
                let only = only(&key, id, &messages);
                let has = |m: &&MessageMeta| only.as_ref().is_none_or(|ids| ids.contains(&m.id));
                let metas = messages.iter().map(|(meta, _)| meta);
                found.extend(opener_in(id, metas.filter(has)));
            }
            Ok(found)
        });
        openers.extend(theirs.await?);
    }
    for opener in &mut openers {
        opener.text = hyperbox_mime::chat_line(&opener.text);
    }
    Ok(openers)
}

/// A chat that `filter` (lower case) finds: a part of a name or an address.
fn matches(shown: &Shown, filter: &str) -> bool {
    let chat = shown.chat;
    filter.is_empty()
        || shown.title.to_lowercase().contains(filter)
        || (chat.people.iter())
            .chain(chat.addresses.iter().map(|w| &w.person))
            .any(|p| {
                p.name.to_lowercase().contains(filter) || p.email.to_lowercase().contains(filter)
            })
}

/// Why nobody can write to the chat: `self` (it has only the person's own addresses), `noReply`
/// (none of its addresses reads mail), or empty.
fn closed(chat: &Chat) -> &'static str {
    if chat.to.is_empty() {
        "self"
    } else if chat.to.iter().all(|p| hyperbox_mime::no_reply(&p.email)) {
        "noReply"
    } else {
        ""
    }
}

/// A chat as QML reads it.
#[derive(serde::Serialize)]
struct Shown<'a> {
    #[serde(flatten)]
    chat: &'a Chat,
    closed: &'static str,
    /// The person's own name for the chat; empty without one.
    title: String,
    pinned: bool,
    /// The person's own section; 0 for none.
    place: u32,
}

/// The person's choices, and the key of each account in the settings.
type Arranged<'a> = (&'a Arrangement, &'a HashMap<AccountId, String>);

impl<'a> Shown<'a> {
    fn new(chat: &'a Chat, (arrangement, accounts): Arranged) -> Self {
        let keys: Vec<&str> = if chat.keys.is_empty() {
            vec![&chat.key]
        } else {
            chat.keys.iter().map(String::as_str).collect()
        };
        let chosen = choice(arrangement, accounts, &keys);
        Self {
            chat,
            closed: closed(chat),
            title: chosen.name,
            pinned: chosen.pinned,
            place: chosen.section,
        }
    }
}

/// The chat has mail of the account: a merged one can have that of more than one.
fn is_in(chat: &Chat, account: AccountId) -> bool {
    chat.account == account || chat.keys.iter().any(|k| account_of(k) == Some(account))
}

/// `json` for the chats of `account` (all without one).
fn list(
    chats: &[Chat],
    arranged: Arranged,
    account: Option<AccountId>,
    filter: &str,
    limit: usize,
) -> String {
    let filter = filter.trim().to_lowercase();
    let chats: Vec<Shown> = (chats.iter())
        .filter(|c| account.is_none_or(|a| is_in(c, a)))
        .map(|c| Shown::new(c, arranged))
        .filter(|c| matches(c, &filter))
        .collect();
    let part = |has: &dyn Fn(&Shown) -> bool| {
        let found: Vec<&Shown> = chats.iter().filter(|c| has(c)).collect();
        json!({
            "total": found.len(),
            "unread": found.iter().map(|c| c.chat.unread).sum::<u32>(),
            "chats": found.iter().take(limit).collect::<Vec<_>>(),
        })
    };
    let kind = |s: Section| part(&|c| !c.pinned && c.place == 0 && c.chat.section == s);
    let own = arranged.0.sections().iter().map(|own| {
        let mut made = part(&|c| !c.pinned && c.place == own.id);
        made["id"] = json!(own.id);
        made["name"] = json!(own.name);
        made["closed"] = json!(own.closed);
        made
    });
    json!({
        "pinned": part(&|c| c.pinned),
        "own": own.collect::<Vec<_>>(),
        "people": kind(Section::People),
        "groups": kind(Section::Groups),
        "automated": kind(Section::Automated),
    })
    .to_string()
}

/// The key of each account in the settings.
fn saved_keys() -> HashMap<AccountId, String> {
    let accounts = service().watch_accounts();
    let accounts = accounts.borrow();
    (accounts.values())
        .map(|a| (a.id, account_key(a.id.0, &a.address)))
        .collect()
}

#[derive(Debug, Clone, Default)]
struct View {
    account: Option<AccountId>,
    filter: String,
    limit: usize,
    current: String,
    arrangement: Arrangement,
}

pub struct ChatBookRust {
    json: QString,
    loading: bool,
    error: QString,
    current_json: QString,
    view: watch::Sender<View>,
}

impl Default for ChatBookRust {
    fn default() -> Self {
        Self {
            json: QString::from(
                list(&[], (&Arrangement::default(), &HashMap::new()), None, "", 0).as_str(),
            ),
            loading: true,
            error: QString::default(),
            current_json: QString::default(),
            view: watch::Sender::default(),
        }
    }
}

impl cxx_qt::Initialize for qobject::ChatBook {
    fn initialize(self: Pin<&mut Self>) {
        let qt = self.qt_thread();
        let mut view = self.view.subscribe();
        let mut reads = shared().reads.subscribe();
        service().spawn(async move {
            // The chats of the last read: another view of them is only another list.
            let mut chats = Arc::new(Vec::new());
            let mut grouped = None;
            loop {
                let read = reads.borrow_and_update().clone();
                let shown = view.borrow_and_update().clone();
                // Grouping a large mailbox takes a while: never on the runtime's own threads.
                let last = (grouped == Some(read.done)).then(|| Arc::clone(&chats));
                let made = tokio::task::spawn_blocking(move || {
                    let chats = last.unwrap_or_else(|| Arc::new(book().chats()));
                    let key = book().resolve(&shown.current).to_owned();
                    let current = chats.iter().find(|c| c.key == key);
                    let accounts = saved_keys();
                    let arranged = (&shown.arrangement, &accounts);
                    let current = current
                        .map_or_else(String::new, |c| json!(Shown::new(c, arranged)).to_string());
                    let json = list(&chats, arranged, shown.account, &shown.filter, shown.limit);
                    (chats, json, current)
                });
                let Ok((made, json, current)) = made.await else {
                    return;
                };
                chats = made;
                grouped = Some(read.done);
                if qt
                    .queue(move |model| model.publish(&json, &current, &read))
                    .is_err()
                {
                    return;
                }
                tokio::select! {
                    changed = reads.changed() => if changed.is_err() { return; },
                    changed = view.changed() => if changed.is_err() { return; },
                }
            }
        });
    }
}

impl qobject::ChatBook {
    fn publish(mut self: Pin<&mut Self>, json: &str, current: &str, reads: &Reads) {
        let (json, current) = (QString::from(json), QString::from(current));
        let error = QString::from(reads.error.as_str());
        if self.json != json {
            self.as_mut().rust_mut().json = json;
            self.as_mut().json_changed();
        }
        if self.current_json != current {
            self.as_mut().rust_mut().current_json = current;
            self.as_mut().current_json_changed();
        }
        if self.error != error {
            self.as_mut().rust_mut().error = error;
            self.as_mut().error_changed();
        }
        let loading = reads.done == 0;
        if self.loading != loading {
            self.as_mut().rust_mut().loading = loading;
            self.loading_changed();
        }
    }

    fn set_view(self: Pin<&mut Self>, account: f64, filter: &QString, limit: i32) {
        self.view.send_modify(|v| {
            v.account = (account >= 0.0).then_some(AccountId(account as i64));
            v.filter = filter.to_string();
            v.limit = usize::try_from(limit).unwrap_or(0);
        });
    }

    fn set_current(self: Pin<&mut Self>, key: &QString) {
        self.view.send_modify(|v| v.current = key.to_string());
    }

    fn chat_of(&self, thread: f64) -> QString {
        let book = book();
        QString::from(book.chat_of(ThreadId(thread as i64)).unwrap_or_default())
    }

    fn holds(&self, key: &QString, thread: f64) -> bool {
        book().holds(&key.to_string(), ThreadId(thread as i64))
    }

    fn unread_in(&self, key: &QString) -> QString {
        let ids: Vec<i64> = book()
            .unread(&key.to_string())
            .iter()
            .map(|t| t.0)
            .collect();
        QString::from(json!(ids).to_string().as_str())
    }

    fn has(&self, key: &QString) -> bool {
        !book().threads(&key.to_string()).is_empty()
    }

    // The grouping is in memory, and the chats that QML asks for next are the merged ones.
    fn set_merges(&self, text: &QString) {
        let accounts = service().watch_accounts();
        {
            let mut book = change();
            let mut merges = merges();
            *merges = Merges::parse(&text.to_string());
            apply(&mut book, &merges, accounts.borrow().values());
        }
        // The first read is still to come: it has the merges too.
        shared().reads.send_if_modified(|r| {
            let read = r.done > 0;
            r.done += u64::from(read);
            read
        });
    }

    fn resolve(&self, key: &QString) -> QString {
        QString::from(book().resolve(&key.to_string()))
    }

    fn merged(&self, one: &QString, other: &QString) -> QString {
        let mut merges = merges().clone();
        let (one, other) = (one.to_string(), other.to_string());
        if let (Some((account, a)), Some((same, b))) = (one_person(&one), one_person(&other))
            && let Some((here, there)) = saved_key(account).zip(saved_key(same))
        {
            if account == same {
                merges.join(&here, a, b);
            } else {
                merges.join_across((&here, a), (&there, b));
            }
        }
        QString::from(merges.to_text().as_str())
    }

    fn separated(&self, key: &QString) -> QString {
        let mut merges = merges().clone();
        // Each address of the chat is alone again, in each account.
        for key in book().keys_of(&key.to_string()) {
            if let Some((account, email)) = one_person(key)
                && let Some(saved) = saved_key(account)
            {
                merges.separate(&saved, email);
            }
        }
        QString::from(merges.to_text().as_str())
    }

    fn marked(&self, key: &QString, automated: bool) -> QString {
        let mut merges = merges().clone();
        // An automated sender has a key like a person's, with another kind.
        let person = key.to_string().replacen("/a/", "/p/", 1);
        if let Some((account, email)) = one_person(&person)
            && let Some(saved) = saved_key(account)
        {
            let kind = if automated {
                Kind::Automated
            } else {
                Kind::Person
            };
            merges.mark(&saved, email, kind);
        }
        QString::from(merges.to_text().as_str())
    }

    fn moved(&self, key: &QString, thread: f64, to: &QString) -> QString {
        let mut merges = merges().clone();
        let (thread, to) = (ThreadId(thread as i64), to.to_string());
        let book = book();
        if let Some(home) = book.home(&key.to_string(), thread)
            && let Some(account) = account_of(&home)
            && let Some(saved) = saved_key(account)
            && (to.is_empty() || account_of(&to) == Some(account))
        {
            let to = to.split_once('/').map(|(_, to)| to);
            merges.move_thread(&saved, thread, people_in(&home), to);
        }
        QString::from(merges.to_text().as_str())
    }

    fn set_arrangement(self: Pin<&mut Self>, text: &QString) {
        let arrangement = Arrangement::parse(&text.to_string());
        self.view.send_if_modified(|v| {
            let new = v.arrangement != arrangement;
            v.arrangement = arrangement;
            new
        });
    }

    fn arranged(&self, key: &QString, change: &QString) -> QString {
        let mut arrangement = self.view.borrow().arrangement.clone();
        let key = key.to_string();
        let book = book();
        let accounts = saved_keys();
        match serde_json::from_str(&change.to_string()) {
            Ok(change) => arrangement.change(&saved(&accounts, &book.keys_of(&key)), change),
            Err(e) => log::warn!("a change of the chats was not read: {e}"),
        }
        QString::from(arrangement.to_text().as_str())
    }

    fn placed(&self, key: &QString) -> bool {
        let found = choice(
            &self.view.borrow().arrangement,
            &saved_keys(),
            &book().keys_of(&key.to_string()),
        );
        found.pinned || found.section > 0
    }
}

/// Changes after each read of the book.
pub(crate) fn changes() -> watch::Receiver<Reads> {
    shared().reads.subscribe()
}

#[cfg(test)]
mod tests {
    use hyperbox_core::chats::Person;

    use super::*;

    fn chat(account: i64, section: Section, name: &str, unread: u32) -> Chat {
        let email = format!("{}@example.com", name.to_lowercase());
        Chat {
            key: format!("{account}/{email}"),
            account: AccountId(account),
            section,
            people: vec![Person {
                name: name.into(),
                email: email.clone(),
            }],
            to: vec![Person {
                name: name.into(),
                email,
            }],
            from: String::new(),
            date: 1,
            unread,
            snippet: String::new(),
            own: false,
            last: String::new(),
            keys: Vec::new(),
            addresses: Vec::new(),
            moved: Vec::new(),
        }
    }

    #[test]
    fn the_list_has_sections_a_filter_and_a_limit() {
        let chats = [
            chat(1, Section::People, "Lina", 2),
            chat(1, Section::People, "Omar", 1),
            chat(2, Section::People, "Lina", 0),
            chat(1, Section::Automated, "Shop", 4),
        ];
        let made = |account, filter, limit| -> serde_json::Value {
            serde_json::from_str(&list(&chats, bare(), account, filter, limit)).unwrap()
        };
        let all = made(None, "", 2);
        assert_eq!(all["people"]["total"], 3);
        assert_eq!(all["people"]["unread"], 3);
        assert_eq!(all["people"]["chats"].as_array().unwrap().len(), 2);
        assert_eq!(all["groups"]["total"], 0);
        assert_eq!(all["automated"]["unread"], 4);
        let lina = made(Some(AccountId(1)), " LINA@ ", 9);
        assert_eq!(lina["people"]["total"], 1);
        assert_eq!(lina["people"]["chats"][0]["account"], 1);
        assert_eq!(lina["automated"]["total"], 0);
    }

    /// No choice of the person.
    fn bare() -> Arranged<'static> {
        static NONE: OnceLock<(Arrangement, HashMap<AccountId, String>)> = OnceLock::new();
        let (arrangement, accounts) = NONE.get_or_init(Default::default);
        (arrangement, accounts)
    }

    #[test]
    fn a_chat_is_in_the_place_the_person_gave_it_and_only_there() {
        let mut chats = [
            chat(1, Section::People, "Lina", 2),
            chat(1, Section::Groups, "Omar", 1),
            chat(2, Section::People, "Lina", 0),
            chat(1, Section::Automated, "Shop", 4),
        ];
        // Lina's chat has a second address merged in, and the choices are for that one.
        chats[0].keys = vec!["1/lina@example.com".into(), "1/lina@home.example".into()];
        let accounts = HashMap::from([
            (AccountId(1), "one".to_owned()),
            (AccountId(2), "two".to_owned()),
        ]);
        let mut arrangement = Arrangement::default();
        let mut change = |key: &str, change: &str| {
            let change = serde_json::from_str(change).unwrap();
            arrangement.change(&[("one", key)], change);
        };
        change("lina@home.example", r#"{"name":"Sister"}"#);
        change("lina@home.example", r#"{"pin":true}"#);
        change("omar@example.com", r#"{"add":"Work"}"#);
        change("shop@example.com", r#"{"add":"Work"}"#);
        // The mail of this one is gone.
        change("gone@example.com", r#"{"add":"Old"}"#);
        let made = |account, filter| -> serde_json::Value {
            let list = list(&chats, (&arrangement, &accounts), account, filter, 9);
            serde_json::from_str(&list).unwrap()
        };
        let all = made(None, "");
        assert_eq!(all["pinned"]["chats"][0]["title"], "Sister");
        assert_eq!(
            all["pinned"]["chats"][0]["people"][0]["email"],
            "lina@example.com"
        );
        assert_eq!(all["pinned"]["unread"], 2);
        assert_eq!(all["own"][0]["name"], "Work");
        assert_eq!(
            (&all["own"][0]["total"], &all["own"][0]["unread"]),
            (&json!(2), &json!(5))
        );
        assert_eq!(
            (&all["own"][1]["name"], &all["own"][1]["total"]),
            (&json!("Old"), &json!(0))
        );
        assert_eq!(all["people"]["total"], 1, "the other account's Lina");
        assert_eq!(all["people"]["chats"][0]["account"], 2);
        assert_eq!(
            (&all["groups"]["total"], &all["automated"]["total"]),
            (&json!(0), &json!(0))
        );
        assert_eq!(made(None, "SIST")["pinned"]["total"], 1, "by its own name");
        assert_eq!(
            made(None, "lina@")["pinned"]["total"],
            1,
            "and by its address"
        );
        assert_eq!(made(Some(AccountId(2)), "")["pinned"]["total"], 0);
    }

    #[test]
    fn a_chat_that_nobody_reads_is_closed() {
        let to = |emails: &[&str]| Chat {
            to: emails
                .iter()
                .map(|e| Person {
                    name: String::new(),
                    email: (*e).into(),
                })
                .collect(),
            ..chat(1, Section::Automated, "Shop", 0)
        };
        assert_eq!(closed(&to(&[])), "self");
        assert_eq!(closed(&to(&["No-Reply@shop.example.com"])), "noReply");
        assert_eq!(closed(&to(&["orders@shop.example.com"])), "");
        // One person in it reads mail: the box shows everyone it goes to.
        let mixed = to(&["noreply@shop.example.com", "lina@example.com"]);
        assert_eq!(closed(&mixed), "");
        let json: serde_json::Value =
            serde_json::from_str(&list(&[to(&["noreply@example.com"])], bare(), None, "", 9))
                .unwrap();
        assert_eq!(json["automated"]["chats"][0]["closed"], "noReply");
        assert_eq!(
            json["automated"]["chats"][0]["to"][0]["email"],
            "noreply@example.com"
        );
    }

    #[test]
    fn a_merge_is_of_two_people_in_an_account_that_is_here() {
        assert_eq!(one_person("1/p/a@x"), Some((AccountId(1), "a@x")));
        for key in ["", "none", "1/p/", "1/a/a@x", "1/p/a@x,b@x", "x/p/a@x"] {
            assert_eq!(one_person(key), None, "{key}");
        }
        let mut accounts = hyperbox_demo::demo_accounts();
        accounts[0].id = AccountId(1);
        let mut merges = Merges::default();
        merges.join(&account_key(1, &accounts[0].address), "a@x", "b@x");
        merges.move_thread(
            &account_key(1, &accounts[0].address),
            ThreadId(7),
            "c@x",
            Some("p/a@x"),
        );
        let applied = |accounts: &[Account]| {
            let mut book = Book::default();
            book.set_accounts([(AccountId(1), Vec::new())]);
            let of = |id, from: &str| {
                let from = Address {
                    name: None,
                    email: from.into(),
                };
                ChatThread {
                    id: ThreadId(id),
                    account: AccountId(1),
                    date: id,
                    unread: false,
                    receipts: 0,
                    automated: false,
                    snippet: String::new(),
                    last_from: from.clone(),
                    from,
                    recipients: Vec::new(),
                    messages: Vec::new(),
                }
            };
            book.replace(AccountId(1), vec![of(7, "c@x"), of(8, "b@x")]);
            apply(&mut book, &merges, accounts);
            ["a@x", "b@x", "c@x"].map(|email| {
                let own = book.chats().iter().any(|c| c.key == format!("1/p/{email}"));
                if own {
                    book.threads(&format!("1/p/{email}")).len()
                } else {
                    0
                }
            })
        };
        assert_eq!(applied(&accounts[..1]), [2, 0, 0]);
        // The id of an account that went, on another one.
        accounts[0].address = "new@example.com".into();
        assert_eq!(applied(&accounts[..1]), [0, 1, 1]);
    }

    #[test]
    fn a_chat_of_two_accounts_is_in_the_list_of_each() {
        let both = Chat {
            keys: vec!["1/p/a@x".into(), "2/p/a@x".into()],
            ..chat(1, Section::People, "Lina", 0)
        };
        for (account, total) in [(1, 1), (2, 1), (3, 0)] {
            let json = list(
                std::slice::from_ref(&both),
                bare(),
                Some(AccountId(account)),
                "",
                9,
            );
            let json: serde_json::Value = serde_json::from_str(&json).unwrap();
            assert_eq!(json["people"]["total"], total, "account {account}");
        }
    }

    /// Both ways to read the chats give the same ones, on the demo's mail.
    #[tokio::test]
    async fn the_demo_and_a_store_file_have_the_same_chats() {
        use hyperbox_core::contract::session::Session;
        use hyperbox_demo::{DemoSource, demo_accounts};
        use hyperbox_store::SqliteStore;
        use hyperbox_sync::Engine;
        use std::sync::Arc;
        use std::time::Duration;

        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("mail.sqlite");
        let store = Box::new(SqliteStore::open(&file).unwrap());
        let queue = dir.path().join("queue.sqlite");
        let engine = Engine::open(store, queue, Duration::ZERO).await.unwrap();
        let mut accounts = Vec::new();
        for account in demo_accounts() {
            let id = engine.add_account(account.clone()).await.unwrap();
            let source = Arc::new(DemoSource::new(account.tone));
            engine
                .start(id, Session::single(source), Duration::from_secs(3600))
                .unwrap();
            accounts.push((id, own_addresses(std::slice::from_ref(&account))));
        }
        let saved = SqliteStore::open(&file).unwrap();
        let ids: Vec<AccountId> = accounts.iter().map(|(id, _)| *id).collect();
        let mut book = Book::default();
        let mut contract = Book::default();
        const SECTIONS: [Section; 3] = [Section::People, Section::Groups, Section::Automated];
        for _ in 0..100 {
            book.set_accounts(accounts.clone());
            contract.set_accounts(accounts.clone());
            for &id in &ids {
                book.replace(id, saved.chat_threads(id).unwrap());
                contract.replace(
                    id,
                    engine.read(move |s| read_contract(s, id)).await.unwrap(),
                );
            }
            let chats = book.chats();
            let full = SECTIONS
                .iter()
                .all(|&section| chats.iter().any(|c| c.section == section));
            if full && chats == contract.chats() {
                break;
            }
            tokio::time::sleep(Duration::from_millis(50)).await;
        }
        let chats = book.chats();
        assert_eq!(chats, contract.chats());
        for section in SECTIONS {
            assert!(chats.iter().any(|c| c.section == section), "{section:?}");
        }
        for chat in &chats {
            assert_eq!(book.threads(&chat.key), contract.threads(&chat.key));
        }
    }

    /// A server that has mail to give, and keeps what it is told. The first has a long chat.
    fn server(tone: u8) -> hyperbox_core::contract::session::Session {
        let source = match tone {
            1 => hyperbox_demo::DemoSource::long_chat(),
            _ => hyperbox_demo::DemoSource::new(tone),
        };
        hyperbox_core::contract::session::Session::single(std::sync::Arc::new(source))
    }

    /// The chats and their Threads of a new book that reads every Account of the store file.
    async fn read_again(s: &Service) -> Book {
        let accounts: Vec<Account> = s.watch_accounts().borrow().values().cloned().collect();
        let mut book = Book::default();
        book.set_accounts(
            (accounts.iter()).map(|a| (a.id, own_addresses(std::slice::from_ref(a)))),
        );
        apply(&mut book, &merges(), &accounts);
        for a in accounts {
            book.replace(a.id, read(s, a.id).await.unwrap());
        }
        book
    }

    /// Waits until the app's book is what a full read of the store file gives, and `there` holds.
    async fn current(s: &Service, what: &str, there: impl Fn(&Book) -> bool) {
        let all = |b: &Book| -> Vec<(Chat, Vec<ThreadId>)> {
            let with = |c: Chat| (b.threads(&c.key), c);
            b.chats()
                .into_iter()
                .map(with)
                .map(|(t, c)| (c, t))
                .collect()
        };
        for _ in 0..200 {
            let fresh = read_again(s).await;
            if there(&fresh) && all(&book()) == all(&fresh) {
                return;
            }
            tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        }
        let (fresh, kept) = (all(&read_again(s).await), all(&book()));
        let old: Vec<_> = kept.iter().filter(|c| !fresh.contains(c)).collect();
        let missed: Vec<_> = fresh.iter().filter(|c| !kept.contains(c)).collect();
        panic!("{what}: the chats are not current.\nold: {old:#?}\nmissed: {missed:#?}");
    }

    /// The app on a store file reads only the Threads that changed. After each change its chats
    /// are those of a full read: mail that arrives, read, archive, delete and their Undo, a move
    /// to Spam, a merge, a new Account and one that goes.
    #[test]
    fn the_chats_of_a_store_file_follow_every_change() {
        use hyperbox_core::contract::model::FlagChanges;
        use hyperbox_demo::demo_accounts;
        // The app's one service is this test's own: nextest gives each test a process.
        if std::env::var_os("NEXTEST").is_none() {
            eprintln!("left out: it needs a process of its own (cargo nextest)");
            return;
        }
        let dir = tempfile::tempdir().unwrap();
        crate::service::set_mode(crate::service::Mode::Real {
            data: dir.path().to_owned(),
            offline: true,
        });
        let s = service();
        let run = tokio::runtime::Runtime::new().unwrap();
        run.block_on(async {
            shared();
            // New Accounts, and their first mail.
            let mut ids = Vec::new();
            for account in demo_accounts().into_iter().take(2) {
                let tone = account.tone;
                ids.push(crate::service::tests::add_synced(s, account, server(tone)).await);
                let n = ids.len();
                current(s, "a new account", |b| {
                    b.chats()
                        .iter()
                        .map(|c| c.account)
                        .collect::<std::collections::HashSet<_>>()
                        .len()
                        == n
                })
                .await;
            }
            let lina = "1/p/lina.haddad@example.com";
            current(s, "a long chat", |b| b.threads(lina).len() > 100).await;

            // Read and unread.
            let threads = book().threads(lina);
            let first = threads[0];
            let message = s
                .engine
                .read(move |st| Ok(st.thread(first)?[0].0.id))
                .await
                .unwrap();
            for seen in [false, true] {
                let to = FlagChanges {
                    seen: Some(seen),
                    ..FlagChanges::default()
                };
                s.engine.set_flags(message, to).await.unwrap();
                current(s, "read", |b| b.unread(lina).contains(&first) != seen).await;
            }

            // Archived mail stays in its chat, deleted mail leaves it, and Undo brings it back.
            s.engine.archive(first).await.unwrap();
            current(s, "archive", |b| b.threads(lina) == threads).await;
            s.engine.unarchive(first).await.unwrap();
            current(s, "Undo of archive", |b| b.threads(lina) == threads).await;
            let places = s
                .engine
                .read(move |st| {
                    Ok(st
                        .thread(first)?
                        .into_iter()
                        .map(|(m, _)| (m.id, m.folders))
                        .collect::<Vec<_>>())
                })
                .await
                .unwrap();
            s.engine.trash(first).await.unwrap();
            current(s, "delete", |b| b.threads(lina) == threads[1..]).await;
            s.engine.restore(places).await.unwrap();
            current(s, "Undo of delete", |b| b.threads(lina) == threads).await;

            // To Spam and back.
            let account = ids[0];
            let folders = s.engine.read(move |st| st.folders(account)).await.unwrap();
            let role = |r| folders.iter().find(|f| f.role == Some(r)).unwrap().id;
            let (inbox, spam) = (role(FolderRole::Inbox), role(FolderRole::Spam));
            s.engine
                .move_to(first, vec![spam], vec![inbox])
                .await
                .unwrap();
            current(s, "Spam", |b| b.threads(lina) == threads[1..]).await;
            s.engine
                .move_to(first, vec![inbox], vec![spam])
                .await
                .unwrap();
            current(s, "from Spam", |b| b.threads(lina) == threads).await;

            // Two chats in one: new changes show in the merged chat too.
            let other = (book().chats().into_iter())
                .find(|c| {
                    c.account == ids[0]
                        && c.section == Section::People
                        && c.people.len() == 1
                        && c.key != lina
                })
                .unwrap();
            let saved = saved_key(ids[0]).unwrap();
            let both = threads.len() + book().threads(&other.key).len();
            merges().join(&saved, "lina.haddad@example.com", &other.people[0].email);
            let known: Vec<Account> = s.watch_accounts().borrow().values().cloned().collect();
            apply(&mut change(), &merges(), &known);
            current(s, "merge", |b| b.threads(lina).len() == both).await;
            s.engine.trash(first).await.unwrap();
            current(s, "delete in a merged chat", |b| {
                b.threads(lina).len() == both - 1
            })
            .await;
            merges().separate(&saved, "lina.haddad@example.com");
            apply(&mut change(), &merges(), &known);
            current(s, "separate", |b| b.threads(lina) == threads[1..]).await;

            // A Thread in another chat stays there when its mail changes, and goes back.
            let (moved, to) = (threads[1], other.key.split_once('/').unwrap().1);
            merges().move_thread(&saved, moved, "lina.haddad@example.com", Some(to));
            apply(&mut change(), &merges(), &known);
            current(s, "move", |b| b.holds(&other.key, moved)).await;
            let message = (s.engine)
                .read(move |st| Ok(st.thread(moved)?[0].0.id))
                .await
                .unwrap();
            let unread = FlagChanges {
                seen: Some(false),
                ..FlagChanges::default()
            };
            s.engine.set_flags(message, unread).await.unwrap();
            current(s, "a change of a moved thread", |b| {
                b.unread(&other.key).contains(&moved) && !b.holds(lina, moved)
            })
            .await;
            merges().move_thread(&saved, moved, "lina.haddad@example.com", None);
            apply(&mut change(), &merges(), &known);
            current(s, "move back", |b| b.threads(lina) == threads[1..]).await;

            // An Account that goes takes its chats along; a new one with other mail comes.
            s.remove_account(ids[1]).await.unwrap();
            current(s, "an account went", |b| {
                b.chats().iter().all(|c| c.account == ids[0])
            })
            .await;
            let last = demo_accounts().remove(2);
            let tone = last.tone;
            let id = crate::service::tests::add_synced(s, last, server(tone)).await;
            current(s, "another account", |b| {
                b.chats().iter().any(|c| c.account == id)
            })
            .await;
        });
        run.block_on(s.engine.shutdown());
    }
}
