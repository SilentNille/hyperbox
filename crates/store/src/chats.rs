//! What the chats need of each Thread (docs/adr/0031). An app read on the store file, not part of
//! the `Store` contract.

use std::collections::HashMap;

use hyperbox_core::chats::{ChatMessage, ChatThread, Opener, read_receipt};
use hyperbox_core::contract::Result;
use hyperbox_core::contract::model::{
    AccountId, Address, AttachmentInfo, FolderId, MessageId, MessageMeta, ThreadId, ThreadRow,
};
use rusqlite::{Row, ToSql};

use crate::codec::{Json, json};
use crate::{Db, SqliteStore};

/// `hyperbox_core::chats::read_receipt` of the row `$m` of `messages`.
macro_rules! receipt {
    ($m:literal) => {
        concat!(
            "(",
            $m,
            ".automated = 1 AND instr(",
            $m,
            ".attachments, '\"mime_type\":\"message/disposition-notification\"') > 0
             AND NOT EXISTS (SELECT 1 FROM json_each(",
            $m,
            ".attachments) a WHERE json_extract(a.value, '$.mime_type') NOT IN (
                'message/disposition-notification', 'message/rfc822', 'message/global',
                'message/global-headers', 'text/rfc822-headers')))"
        )
    };
}

/// A Thread is in a chat when one of its Messages is no draft, no read receipt and in neither
/// Trash nor Spam. Its newest such Message gives the line and the time: an unsent answer or a
/// deleted mail is not the last word of a chat. Its people come from its first Message that is no
/// draft and no receipt, also when that one was deleted: the Thread stays in its chat.
const THREADS: &str = concat!(
    "SELECT t.id, t.account, n.date,
        t.unread AND EXISTS (SELECT 1 FROM messages u
            WHERE u.thread = t.id AND u.seen = 0 AND u.draft = 0 AND NOT ",
    receipt!("u"),
    " AND NOT EXISTS (
                SELECT 1 FROM message_folders mf JOIN folders d ON d.id = mf.folder
                WHERE mf.message = u.id AND d.role IN ('trash', 'spam'))), t.automated, n.snippet, n.sender, m.sender, m.to_list, m.cc_list,
        (SELECT count(*) FROM messages r WHERE r.thread = t.id AND ",
    receipt!("r"),
    ")
    FROM threads t JOIN messages m ON m.id = (
        SELECT f.id FROM messages f WHERE f.thread = t.id AND f.draft = 0 AND NOT ",
    receipt!("f"),
    " ORDER BY f.date, f.id LIMIT 1)
    JOIN messages n ON n.id = (
        SELECT k.id FROM messages k WHERE k.thread = t.id AND k.draft = 0 AND NOT ",
    receipt!("k"),
    " AND NOT EXISTS (
            SELECT 1 FROM message_folders mf JOIN folders d ON d.id = mf.folder
            WHERE mf.message = k.id AND d.role IN ('trash', 'spam'))
        ORDER BY k.date DESC, k.id DESC LIMIT 1)
    WHERE "
);

/// The Messages of the Threads that have more than one.
const MESSAGES: &str = concat!(
    "SELECT m.thread, m.id, m.date, m.seen, m.draft, m.automated, ",
    receipt!("m"),
    ", m.automated = 1 AND instr(m.attachments, '\"mime_type\":\"message/delivery-status\"') > 0
        , EXISTS (SELECT 1 FROM message_folders mf JOIN folders d ON d.id = mf.folder
            WHERE mf.message = m.id AND d.role IN ('trash', 'spam')),
        m.snippet, m.sender, m.to_list, m.cc_list
    FROM threads t JOIN messages m ON m.thread = t.id
    WHERE t.count > 1 AND "
);
const OLDEST_FIRST: &str = " ORDER BY m.date, m.id";

impl SqliteStore {
    /// The Account's Threads that are in a chat.
    pub fn chat_threads(&self, account: AccountId) -> Result<Vec<ChatThread>> {
        self.chat_threads_where("t.account = ?", account.0)
    }

    /// Those of these Threads that are in a chat, of any Account.
    pub fn chat_threads_of(&self, threads: &[ThreadId]) -> Result<Vec<ChatThread>> {
        self.chat_threads_where("t.id IN (SELECT value FROM json_each(?))", json(threads)?)
    }

    fn chat_threads_where(&self, filter: &str, value: impl ToSql) -> Result<Vec<ChatThread>> {
        let sql = format!("{THREADS}{filter}");
        let mut stmt = self.conn.prepare_cached(&sql).db()?;
        let mut threads: Vec<ChatThread> = stmt
            .query_map([&value], chat_thread)
            .db()?
            .collect::<rusqlite::Result<_>>()
            .db()?;
        let sql = format!("{MESSAGES}{filter}{OLDEST_FIRST}");
        let mut stmt = self.conn.prepare_cached(&sql).db()?;
        let mut messages: HashMap<ThreadId, Vec<ChatMessage>> = HashMap::new();
        let mut rows = stmt.query([&value]).db()?;
        while let Some(r) = rows.next().db()? {
            let message = chat_message(r).db()?;
            let thread = ThreadId(r.get(0).db()?);
            messages.entry(thread).or_default().push(message);
        }
        for t in &mut threads {
            t.messages = messages.remove(&t.id).unwrap_or_default();
        }
        Ok(threads)
    }

    /// The first Message of each of these Threads that is no draft and no read receipt.
    pub fn openers(&self, threads: &[ThreadId]) -> Result<Vec<Opener>> {
        let mut stmt = self
            .conn
            .prepare_cached(concat!(
                "SELECT t.value, m.sender, m.date, m.snippet, m.attachments
                 FROM json_each(?) t JOIN messages m ON m.id = (
                     SELECT f.id FROM messages f WHERE f.thread = t.value AND f.draft = 0
                     AND NOT ",
                receipt!("f"),
                " ORDER BY f.date, f.id LIMIT 1)",
            ))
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

fn chat_message(r: &Row) -> rusqlite::Result<ChatMessage> {
    let mut recipients: Vec<Address> = r.get::<_, Json<_>>(11)?.0;
    recipients.extend(r.get::<_, Json<Vec<Address>>>(12)?.0);
    Ok(ChatMessage {
        id: MessageId(r.get(1)?),
        date: r.get(2)?,
        seen: r.get(3)?,
        draft: r.get(4)?,
        automated: r.get(5)?,
        receipt: r.get(6)?,
        failure: r.get(7)?,
        hidden: r.get(8)?,
        snippet: r.get(9)?,
        from: r.get::<_, Json<_>>(10)?.0,
        recipients,
    })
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
        receipts: r.get(10)?,
        automated: r.get(4)?,
        snippet: r.get(5)?,
        last_from: r.get::<_, Json<_>>(6)?.0,
        from,
        recipients,
        messages: Vec::new(),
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
    let mut found: Vec<ChatMessage> = (messages.iter())
        .map(|m| ChatMessage::of(m, hidden))
        .collect();
    found.sort_by_key(|m| (m.date, m.id));
    let mut thread = ChatThread::of(row.id, row.account, &found.iter().collect::<Vec<_>>())?;
    if found.len() > 1 {
        thread.messages = found;
    }
    Some(thread)
}

fn first_of<'a>(messages: impl IntoIterator<Item = &'a MessageMeta>) -> Option<&'a MessageMeta> {
    messages
        .into_iter()
        .filter(|m| !m.flags.draft && !read_receipt(m))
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
