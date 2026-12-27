//! What the chats need of each Thread (docs/adr/0031). An app read on the store file, not part of
//! the `Store` contract.

use hyperbox_core::chats::ChatThread;
use hyperbox_core::contract::Result;
use hyperbox_core::contract::model::{AccountId, Address, MessageMeta, ThreadId, ThreadRow};
use rusqlite::Row;

use crate::codec::Json;
use crate::{Db, SqliteStore};

/// A Thread is in a chat when one of its Messages is no draft and in neither Trash nor Spam. Its
/// people come from its first Message that is no draft, also when that one was deleted: the
/// Thread stays in its chat.
const THREADS: &str = "SELECT t.id, t.account, t.date, t.unread, t.automated, t.snippet, t.senders,
        m.sender, m.to_list, m.cc_list
    FROM threads t JOIN messages m ON m.id = (
        SELECT f.id FROM messages f WHERE f.thread = t.id AND f.draft = 0
        ORDER BY f.date, f.id LIMIT 1)
    WHERE t.account = ? AND EXISTS (
        SELECT 1 FROM messages k WHERE k.thread = t.id AND k.draft = 0 AND NOT EXISTS (
            SELECT 1 FROM message_folders mf JOIN folders d ON d.id = mf.folder
            WHERE mf.message = k.id AND d.role IN ('trash', 'spam')))";

impl SqliteStore {
    /// The Account's Threads that are in a chat.
    pub fn chat_threads(&self, account: AccountId) -> Result<Vec<ChatThread>> {
        let mut stmt = self.conn.prepare_cached(THREADS).db()?;
        stmt.query_map([account.0], chat_thread)
            .db()?
            .collect::<rusqlite::Result<_>>()
            .db()
    }
}

fn chat_thread(r: &Row) -> rusqlite::Result<ChatThread> {
    let from: Address = r.get::<_, Json<_>>(7)?.0;
    let mut recipients: Vec<Address> = r.get::<_, Json<_>>(8)?.0;
    recipients.extend(r.get::<_, Json<Vec<Address>>>(9)?.0);
    let senders: Vec<Address> = r.get::<_, Json<_>>(6)?.0;
    Ok(ChatThread {
        id: ThreadId(r.get(0)?),
        account: AccountId(r.get(1)?),
        date: r.get(2)?,
        unread: r.get(3)?,
        automated: r.get(4)?,
        snippet: r.get(5)?,
        last_from: senders.into_iter().next().unwrap_or_else(|| from.clone()),
        from,
        recipients,
    })
}

/// [`SqliteStore::chat_threads`] of one Thread the caller read, for a store that is not a file
/// (the demo's is in the engine). `None` when it holds only drafts. The caller leaves out Trash
/// and Spam with its query.
pub fn chat_thread_in<'a>(
    row: &ThreadRow,
    messages: impl IntoIterator<Item = &'a MessageMeta>,
) -> Option<ChatThread> {
    let first = messages
        .into_iter()
        .filter(|m| !m.flags.draft)
        .min_by_key(|m| (m.date, m.id))?;
    Some(ChatThread {
        id: row.id,
        account: row.account,
        date: row.date,
        unread: row.unread,
        automated: row.automated,
        snippet: row.snippet.clone(),
        last_from: row.senders.first().unwrap_or(&first.from).clone(),
        from: first.from.clone(),
        recipients: first.to.iter().chain(&first.cc).cloned().collect(),
    })
}
