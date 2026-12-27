from pathlib import Path
def sub(p, pairs):
    p=Path(p); s=p.read_text()
    for a,b in pairs:
        assert s.count(a)==1, (str(p), s.count(a), a[:90])
        s=s.replace(a,b)
    p.write_text(s)

sub("crates/core/src/chats.rs",[('''#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Section {''','''/// The first Message of a Thread that is not a draft: what the chat shows for the Thread.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Opener {
    pub thread: ThreadId,
    pub from: Address,
    pub date: Timestamp,
    pub text: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Section {''')])

sub("crates/store/src/chats.rs",[
('use hyperbox_core::chats::ChatThread;','use hyperbox_core::chats::{ChatThread, Opener};'),
('use crate::codec::Json;','use crate::codec::{Json, json};'),
('''            .collect::<rusqlite::Result<_>>()
            .db()
    }
}
''','''            .collect::<rusqlite::Result<_>>()
            .db()
    }

    /// The first Message of each of these Threads that is not a draft.
    pub fn openers(&self, threads: &[ThreadId]) -> Result<Vec<Opener>> {
        let mut stmt = self
            .conn
            .prepare_cached(
                "SELECT t.value, m.sender, m.date, m.snippet
                 FROM json_each(?) t JOIN messages m ON m.id = (
                     SELECT f.id FROM messages f WHERE f.thread = t.value AND f.draft = 0
                     ORDER BY f.date, f.id LIMIT 1)",
            )
            .db()?;
        stmt.query_map([json(threads)?], |r| {
            Ok(Opener {
                thread: ThreadId(r.get(0)?),
                from: r.get::<_, Json<_>>(1)?.0,
                date: r.get(2)?,
                text: r.get(3)?,
            })
        })
        .db()?
        .collect::<rusqlite::Result<_>>()
        .db()
    }
}
'''),
('''    let first = messages
        .into_iter()
        .filter(|m| !m.flags.draft)
        .min_by_key(|m| (m.date, m.id))?;
''','''    let first = first_of(messages)?;
'''),
])
p=Path("crates/store/src/chats.rs"); p.write_text(p.read_text()+'''
fn first_of<'a>(messages: impl IntoIterator<Item = &'a MessageMeta>) -> Option<&'a MessageMeta> {
    messages
        .into_iter()
        .filter(|m| !m.flags.draft)
        .min_by_key(|m| (m.date, m.id))
}

/// [`SqliteStore::openers`] of one Thread the caller read.
pub fn opener_in<'a>(
    thread: ThreadId,
    messages: impl IntoIterator<Item = &'a MessageMeta>,
) -> Option<Opener> {
    first_of(messages).map(|m| Opener {
        thread,
        from: m.from.clone(),
        date: m.date,
        text: m.snippet.clone(),
    })
}
''')
sub("crates/store/src/lib.rs",[("pub use chats::chat_thread_in;","pub use chats::{chat_thread_in, opener_in};")])

p=Path("crates/store/src/tests/chats.rs"); s=p.read_text()
s=s.replace("use crate::chat_thread_in;","use crate::{chat_thread_in, opener_in};")
s+='''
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
    f.add(&in_folder(f.account, "a", f.inbox));
    f.add(&MessageMeta {
        date: 2_000,
        ..reply(f.account, "b", "a")
    });
    let thread = f.thread_of("a");
    let openers = f.store.openers(&[thread]).unwrap();
    assert_eq!(openers.len(), 1);
    assert_eq!(openers[0].text, "snippet a");
    assert_eq!((openers[0].thread, openers[0].date), (thread, 1_000));
    let messages = f.store.thread(thread).unwrap();
    let demo = opener_in(thread, messages.iter().map(|(meta, _)| meta));
    assert_eq!(demo.as_ref(), openers.first());
}
'''
p.write_text(s)

p=Path("crates/app/src/chat_book.rs"); s=p.read_text()
s=s.replace("use hyperbox_core::chats::{Book, Chat, ChatThread, Section};","use hyperbox_core::chats::{Book, Chat, ChatThread, Opener, Section};")
s=s.replace("use hyperbox_store::chat_thread_in;","use hyperbox_store::{chat_thread_in, opener_in};")
s=s.replace('''/// A chat that `filter` (lower case) finds''','''/// The first Message of each of these Threads.
pub(crate) async fn openers(s: &Service, ids: Vec<ThreadId>) -> Result<Vec<Opener>> {
    let asked = ids.clone();
    if let Some(read) = s.store_read(move |store| store.openers(&asked)).await {
        return read;
    }
    s.engine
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

/// A chat that `filter` (lower case) finds''')
p.write_text(s)

sub("crates/app/src/lib.rs",[("pub mod commands;","pub mod chat_book;\npub mod commands;")])
sub("crates/app/build.rs",[('                "src/clock.rs",\n','                "src/chat_book.rs",\n                "src/clock.rs",\n'),
 ('                    "qml/MailNavigation.qml",\n','                    "qml/ChatList.qml",\n                    "qml/ChatPane.qml",\n                    "qml/MailNavigation.qml",\n')])

sub("crates/app/src/thread_list_model/rows.rs",[
("    NoReply,\n}\n","    NoReply,\n    OpenerFrom,\n    OpenerEmail,\n    OpenerDate,\n    OpenerText,\n    OpenerOwn,\n}\n"),
("[Role; 17]","[Role; 22]"),
("        Role::NoReply,\n    ];","        Role::NoReply,\n        Role::OpenerFrom,\n        Role::OpenerEmail,\n        Role::OpenerDate,\n        Role::OpenerText,\n        Role::OpenerOwn,\n    ];"),
('            Role::NoReply => "noReply",\n','            Role::NoReply => "noReply",\n            Role::OpenerFrom => "openerFrom",\n            Role::OpenerEmail => "openerEmail",\n            Role::OpenerDate => "openerDate",\n            Role::OpenerText => "openerText",\n            Role::OpenerOwn => "openerOwn",\n'),
("            Role::NoReply => QVariant::from(&row.no_reply),\n",'''            Role::NoReply => QVariant::from(&row.no_reply),
            Role::OpenerFrom => opener(row, |o| QVariant::from(&QString::from(o.from.as_str()))),
            Role::OpenerEmail => opener(row, |o| QVariant::from(&QString::from(o.email.as_str()))),
            Role::OpenerDate => opener(row, |o| QVariant::from(&(o.date as f64))),
            Role::OpenerText => opener(row, |o| QVariant::from(&QString::from(o.text.as_str()))),
            Role::OpenerOwn => opener(row, |o| QVariant::from(&o.own)),
'''),
('''    pub(super) no_reply: bool,
}
''','''    pub(super) no_reply: bool,
    /// In a chat (docs/adr/0031): the Thread's first Message.
    pub(super) opener: Option<Opener>,
}

/// The first Message of a Thread, as a chat shows it.
#[derive(Clone, PartialEq)]
pub(super) struct Opener {
    pub(super) from: String,
    pub(super) email: String,
    pub(super) date: i64,
    pub(super) text: String,
    /// The person wrote it.
    pub(super) own: bool,
}

fn opener(row: &Row, value: impl Fn(&Opener) -> QVariant) -> QVariant {
    row.opener.as_ref().map_or_else(QVariant::default, value)
}

/// Gives the rows of a chat their Threads' first Messages.
pub(super) async fn add_openers(s: &Service, rows: &mut [Row]) -> Result<()> {
    let ids = rows.iter().map(|r| r.thread.id).collect();
    let accounts = s.accounts();
    let openers = crate::chat_book::openers(s, ids).await?;
    let mut by_thread: HashMap<ThreadId, _> = openers.into_iter().map(|o| (o.thread, o)).collect();
    for row in rows {
        let account = accounts.iter().find(|a| a.id == row.thread.account);
        row.opener = by_thread.remove(&row.thread.id).map(|o| {
            let own = account.is_some_and(|a| {
                let aliases = a.identities.iter().map(|i| &i.address.email);
                std::iter::once(&a.address)
                    .chain(aliases)
                    .any(|own| own.trim().eq_ignore_ascii_case(o.from.email.trim()))
            });
            Opener {
                from: if own { "You".into() } else { view::display_name(&o.from) },
                email: o.from.email,
                date: o.date,
                text: o.text,
                own,
            }
        });
    }
    Ok(())
}
'''),
("                no_reply: false,\n            }\n        })\n        .collect()\n}\n\n/// The selection","                no_reply: false,\n                opener: None,\n            }\n        })\n        .collect()\n}\n\n/// The selection"),
])

M="crates/app/src/thread_list_model.rs"
sub(M,[
('''    /// "Show only" (View options).
    only: display::Filters,
}
''','''    /// "Show only" (View options).
    only: display::Filters,
    /// The chat whose Threads the list shows in place of the mailbox (docs/adr/0031), by key.
    chat: Option<String>,
}
'''),
('''impl View {
    fn folders(''','''impl View {
    /// The chat on show. A search covers all mail, also from a chat.
    fn chat(&self) -> Option<&str> {
        self.chat.as_deref().filter(|_| self.search.is_none())
    }

    /// The page of Threads of this view (`query` is [`View::query`]).
    fn threads(
        &self,
        store: &dyn Store,
        query: &Query,
        page: Page,
    ) -> hyperbox_core::contract::Result<Vec<ThreadRow>> {
        if self.chat().is_none() {
            return store.threads(query, page);
        }
        let mut rows = self.chat_rows(store, query)?;
        if let Some(before) = page.before {
            rows.retain(|r| (r.date, r.id) < before);
        }
        rows.truncate(page.limit as usize);
        Ok(rows)
    }

    fn count(&self, store: &dyn Store, query: &Query) -> hyperbox_core::contract::Result<Count> {
        if self.chat().is_none() {
            return store.count(query);
        }
        let rows = self.chat_rows(store, query)?;
        Ok(Count {
            threads: rows.len() as u32,
            unread: rows.iter().filter(|r| r.unread).count() as u32,
        })
    }

    /// Every Thread of the chat that `query` holds, newest first.
    // ponytail: reads all rows of the chat for each page; page by id if one chat gets very long.
    fn chat_rows(
        &self,
        store: &dyn Store,
        query: &Query,
    ) -> hyperbox_core::contract::Result<Vec<ThreadRow>> {
        let ids = self.chat().map(crate::chat_book::threads).unwrap_or_default();
        store.thread_rows(&store.matching_thread_ids(query, &ids)?)
    }

    fn folders('''),
('''        let mut result = Vec::new();
        if self.search.is_some() {''','''        let mut result = Vec::new();
        if self.search.is_some() || self.chat.is_some() {'''),
('''    fn query_all(&self, store: &dyn Store) -> hyperbox_core::contract::Result<Query> {
''','''    fn query_all(&self, store: &dyn Store) -> hyperbox_core::contract::Result<Query> {
        if self.chat().is_some() {
            return Ok(outside_trash_and_spam(Query::default()));
        }
'''),
('''    if view.mailbox != Mailbox::Inbox || view.search.is_some() || view.only.any() {''',
 '''    if view.mailbox != Mailbox::Inbox
        || view.search.is_some()
        || view.chat.is_some()
        || view.only.any()
    {'''),
('''    use hyperbox_core::contract::model::FolderRole;
    use hyperbox_core::contract::query::{Clause, FolderRef, Term};
    let mut query = hyperbox_core::contract::query::parse_search(text)?;
    if !query.clauses.iter().any(|c| matches!(c.term, Term::In(_))) {
        for role in [FolderRole::Trash, FolderRole::Spam] {
            query.clauses.push(Clause {
                negated: true,
                term: Term::In(FolderRef::Role(role)),
            });
        }
    }
    Ok(query)
}
''','''    let query = hyperbox_core::contract::query::parse_search(text)?;
    if query.clauses.iter().any(|c| matches!(c.term, Term::In(_))) {
        return Ok(query);
    }
    Ok(outside_trash_and_spam(query))
}

pub(crate) fn outside_trash_and_spam(mut query: Query) -> Query {
    use hyperbox_core::contract::model::FolderRole;
    use hyperbox_core::contract::query::{Clause, FolderRef};
    for role in [FolderRole::Trash, FolderRole::Spam] {
        query.clauses.push(Clause {
            negated: true,
            term: Term::In(FolderRef::Role(role)),
        });
    }
    query
}
'''),
('''                    let mut threads = store.threads(&query, page)?;
                    let matches = store.count(&query)?;
''','''                    let mut threads = view.threads(store, &query, page)?;
                    let matches = view.count(store, &query)?;
'''),
('''                    let total = store.count(&all)?;
''','''                    let total = view.count(store, &all)?;
'''),
('''        let sending = self.sending_ids();
        let number = self.started + 1;
''','''        let sending = self.sending_ids();
        let in_chat = view.chat().is_some();
        let number = self.started + 1;
'''),
('''                    for row in &mut rows {
                        row.no_reply = pinned_ids.contains(&row.thread.id);
                    }
''','''                    for row in &mut rows {
                        row.no_reply = pinned_ids.contains(&row.thread.id);
                    }
                    if in_chat && let Err(e) = rows::add_openers(s, &mut rows).await {
                        log::warn!("the first messages of a chat did not load: {e}");
                    }
'''),
('''        let mut ids: Vec<ThreadId> = self.sending.iter().map(|s| s.thread).collect();
''','''        let mut ids: Vec<ThreadId> = self.sending.iter().map(|s| s.thread).collect();
        if let Some(chat) = self.view.chat() {
            let held: HashSet<ThreadId> = crate::chat_book::threads(chat).into_iter().collect();
            ids.retain(|id| held.contains(id));
        }
'''),
('''    fn archive(self: Pin<&mut Self>, thread: f64) {
        self.act(''','''    fn archive(self: Pin<&mut Self>, thread: f64) {
        if self.view.chat().is_some() {
            return self.act_in_place(thread, |s, id| async move {
                crate::commands::archive(&s.engine, id).await.map(drop)
            });
        }
        self.act('''),
('''        let remove = (source > 0.0 && source != destination).then_some(FolderId(source as i64));
''','''        let remove = (source > 0.0 && source != destination).then_some(FolderId(source as i64));
        if self.view.chat().is_some() {
            return self.act_in_place(thread, move |s, id| async move {
                crate::commands::move_to(&s.engine, id, vec![target], remove.into_iter().collect())
                    .await
                    .map(drop)
            });
        }
'''),
('''    fn query_problem(&self, text: &QString) -> QString {''','''    /// Runs `action` with the row in its place: a chat holds the Threads of every folder. A
    /// Thread that went to Trash or Spam leaves with the next reload.
    fn act_in_place<F, Fut>(self: Pin<&mut Self>, thread: f64, action: F)
    where
        F: FnOnce(&'static Service, ThreadId) -> Fut + Send + 'static,
        Fut: std::future::Future<Output = hyperbox_core::contract::Result<()>> + Send + 'static,
    {
        if thread < 0.0 {
            return;
        }
        let qt = self.qt_thread();
        let s = service();
        s.spawn_change(async move {
            if let Err(e) = action(s, ThreadId(thread as i64)).await {
                let text = e.to_string();
                let _ = qt.queue(move |model| model.notice(QString::from(text.as_str())));
            }
        });
    }

    fn query_problem(&self, text: &QString) -> QString {'''),
('''    /// Makes `view` the one the list shows; true when''','''    fn set_chat(mut self: Pin<&mut Self>, key: &QString) {
        let key = key.to_string();
        let chat = (!key.is_empty()).then_some(key);
        if chat.is_some() && !self.follows_chats {
            self.as_mut().rust_mut().follows_chats = true;
            self.as_mut().follow_chats();
        }
        let view = View {
            chat,
            ..self.view.clone()
        };
        self.as_mut().rust_mut().mailbox_return_limit = 0;
        if self.as_mut().show(view) {
            self.reload();
        }
    }

    /// Reads the chat on show again after each read of the chats: a new Thread is in its chat
    /// only then.
    fn follow_chats(self: Pin<&mut Self>) {
        let qt = self.qt_thread();
        let mut reads = crate::chat_book::changes();
        service().spawn(async move {
            while reads.changed().await.is_ok() {
                let shown = qt.queue(|model| {
                    if model.view.chat.is_some() {
                        model.reload();
                    }
                });
                if shown.is_err() {
                    return;
                }
            }
        });
    }

    /// Makes `view` the one the list shows; true when'''),
('''    held_since: Option<Instant>,
}

/// A reload's answer''','''    held_since: Option<Instant>,
    /// The list reloads after each read of the chats: it showed one.
    follows_chats: bool,
}

/// A reload's answer'''),
('''        /// Why `text` is not a query (the parser's message)''','''        /// Shows the Threads of a chat (`ChatBook` key) in place of the mailbox; empty shows the
        /// mailbox again.
        #[qinvokable]
        #[cxx_name = "setChat"]
        fn set_chat(self: Pin<&mut ThreadListModel>, key: &QString);
        /// Why `text` is not a query (the parser's message)'''),
])
sub("crates/app/src/thread_list_model/paging.rs",[
('''                .list_read(move |store| store.threads(&view.query(store)?, page))
                .await;
            let page = read.map(|threads| rows(s, threads));
''','''                .list_read(move |store| view.threads(store, &view.query(store)?, page))
                .await;
            let mut page = read.map(|threads| rows(s, threads));
            if in_chat
                && let Ok(rows) = &mut page
                && let Err(e) = super::rows::add_openers(s, rows).await
            {
                log::warn!("the first messages of a chat did not load: {e}");
            }
'''),
('''        let view = self.view.clone();
        let generation = self.generation;
        self.as_mut().rust_mut().fetching = true;
''','''        let view = self.view.clone();
        let in_chat = view.chat().is_some();
        let generation = self.generation;
        self.as_mut().rust_mut().fetching = true;
'''),
])
p=Path("crates/app/src/chat_book.rs"); s=p.read_text()
a=s.index("            let mut query = Query::default().and(Term::Account(account));"); b=s.index("            // The demo's store is small")
s=s[:a]+'''            let query = Query::default().and(Term::Account(account));
            let query = crate::thread_list_model::outside_trash_and_spam(query);
'''+s[b:]
s=s.replace("use hyperbox_core::contract::model::{AccountId, FolderRole, ThreadId};","use hyperbox_core::contract::model::{AccountId, ThreadId};").replace("use hyperbox_core::contract::query::{Clause, FolderRef, Query, Term};","use hyperbox_core::contract::query::{Query, Term};")
p.write_text(s)
print("patched")
