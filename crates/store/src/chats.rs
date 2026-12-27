//! What the chats need of each Thread (docs/adr/0031). An app read on the store file, not part of
//! the `Store` contract.

use hyperbox_core::chats::{ChatThread, Opener};
use hyperbox_core::contract::Result;
use hyperbox_core::contract::model::{
    AccountId, Address, AttachmentInfo, FolderId, MessageMeta, ThreadId, ThreadRow,
};
use rusqlite::Row;

use crate::codec::{Json, json};
use crate::{Db, SqliteStore};

/// A Thread is in a chat when one of its Messages is no draft and in neither Trash nor Spam. Its
/// newest such Message gives the line and the time: an unsent answer or a deleted mail is not the
/// last word of a chat. Its people come from its first Message that is no draft, also when that
/// one was deleted: the Thread stays in its chat.
const THREADS: &str = "SELECT t.id, t.account, n.date, t.unread, t.automated, n.snippet, n.sender,
        m.sender, m.to_list, m.cc_list
    FROM threads t JOIN messages m ON m.id = (
        SELECT f.id FROM messages f WHERE f.thread = t.id AND f.draft = 0
        ORDER BY f.date, f.id LIMIT 1)
    JOIN messages n ON n.id = (
        SELECT k.id FROM messages k WHERE k.thread = t.id AND k.draft = 0 AND NOT EXISTS (
            SELECT 1 FROM message_folders mf JOIN folders d ON d.id = mf.folder
            WHERE mf.message = k.id AND d.role IN ('trash', 'spam'))
        ORDER BY k.date DESC, k.id DESC LIMIT 1)
    WHERE t.account = ?";

impl SqliteStore {
    /// The Account's Threads that are in a chat.
    pub fn chat_threads(&self, account: AccountId) -> Result<Vec<ChatThread>> {
        let mut stmt = self.conn.prepare_cached(THREADS).db()?;
        stmt.query_map([account.0], chat_thread)
            .db()?
            .collect::<rusqlite::Result<_>>()
            .db()
    }

    /// The first Message of each of these Threads that is not a draft.
    pub fn openers(&self, threads: &[ThreadId]) -> Result<Vec<Opener>> {
        let mut stmt = self
            .conn
            .prepare_cached(
                "SELECT t.value, m.sender, m.date, m.snippet, m.attachments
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
                files: files(r.get::<_, Json<_>>(4)?.0),
            })
        })
        .db()?
        .collect::<rusqlite::Result<_>>()
        .db()
    }
}

fn chat_thread(r: &Row) -> rusqlite::Result<ChatThread> {
    let from: Address = r.get::<_, Json<_>>(7)?.0;
    let mut recipients: Vec<Address> = r.get::<_, Json<_>>(8)?.0;
    recipients.extend(r.get::<_, Json<Vec<Address>>>(9)?.0);
    Ok(ChatThread {
        id: ThreadId(r.get(0)?),
        account: AccountId(r.get(1)?),
        date: r.get(2)?,
        unread: r.get(3)?,
        automated: r.get(4)?,
        snippet: r.get(5)?,
        last_from: r.get::<_, Json<_>>(6)?.0,
        from,
        recipients,
    })
}

/// [`SqliteStore::chat_threads`] of one Thread the caller read, for a store that is not a file
/// (the demo's is in the engine). `hidden` is the Account's Trash and Spam. `None` when no chat
/// holds the Thread.
pub fn chat_thread_in(
    row: &ThreadRow,
    messages: &[&MessageMeta],
    hidden: &[FolderId],
) -> Option<ChatThread> {
    let shown = |m: &&MessageMeta| !m.flags.draft && !m.folders.iter().any(|f| hidden.contains(f));
    let newest = messages
        .iter()
        .copied()
        .filter(shown)
        .max_by_key(|m| (m.date, m.id))?;
    let first = first_of(messages.iter().copied())?;
    Some(ChatThread {
        id: row.id,
        account: row.account,
        date: newest.date,
        unread: row.unread,
        automated: row.automated,
        snippet: newest.snippet.clone(),
        last_from: newest.from.clone(),
        from: first.from.clone(),
        recipients: first.to.iter().chain(&first.cc).cloned().collect(),
    })
}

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
        files: files(m.attachments.clone()),
    })
}

fn files(mut attachments: Vec<AttachmentInfo>) -> Vec<AttachmentInfo> {
    attachments.retain(|a| !a.inline);
    attachments
}
