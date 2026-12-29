//! A draft whose server copy another mail app sent or deleted. Hyperbox must not send its text a
//! second time without a question, and no text goes that the server's copy did not have.
//!
//! - **Lost** is what a whole sync decides ([`Worker::settle_copies`]): the copy is not at its
//!   place and nowhere else in the store, the server opens Drafts, and it says that the copy is
//!   not there. A copy that Hyperbox replaced has a new place; one that was moved or got a new id
//!   has our Message-ID elsewhere.
//! - A lost draft stays, and says so until it is sent or discarded ([`LOST`], `lost` in its
//!   summary). In the Outbox it fails: the person edits or retries it.
//! - Our Message-ID in Sent proves the send: a draft with no newer words goes.
//! - Between two syncs, a send or a new upload first asks for the copy ([`Worker::doubted`]).
//!   When it is not there, they wait for a sync that decides.

use std::sync::PoisonError;

use hyperbox_core::contract::model::{AccountId, FolderId, FolderRole};
use hyperbox_core::contract::query::{FolderRef, Query, Term};
use hyperbox_core::contract::source::DraftMirror;
use hyperbox_core::contract::store::{Page, Store};
use hyperbox_core::contract::{Error, Result};
use rusqlite::{OptionalExtension, params};

use crate::account::Worker;
use crate::db::State;
use crate::drafts::{LARGE_DRAFT, stop_mirror};
use crate::queue::{Db, Queue};
use crate::{Event, OutboxId, OutboxState};

/// The value of `draft_mirrors.attempted` once a server copy of the draft was lost. An upload was
/// tried (1) before a copy can be lost, so every reader of the flag still reads "tried", and the
/// file needs no new column.
pub(crate) const LOST: i64 = 2;

/// Why a send of a lost draft stopped, for people.
const WHY: &str = "Its copy on the server is gone, so another app may have sent it. \
                   Look in Sent before you send it again.";

/// A send or an upload that found no copy tries again after this time (seconds) when no sync
/// decided.
const RETRY: i64 = 30;
const DAY: i64 = 24 * 60 * 60;
/// How many Threads a search for a lost copy reads at most.
const SEARCHED: u32 = 200;

/// Where the server's copy of a draft is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Place {
    /// Where the last upload put it.
    Kept,
    /// Moved, or with a new id.
    Elsewhere,
    /// The copy itself is in Sent (`sent`) or in the Trash now.
    Taken { sent: bool },
    /// Not in the store. `sent`: a mail with its Message-ID is in Sent.
    Missing { sent: bool },
}

fn place(
    store: &dyn Store,
    account: AccountId,
    key: &str,
    location: &str,
    (written, uploaded): (i64, i64),
) -> Result<Place> {
    let folders = store.folders(account)?;
    let is = |ids: &[FolderId], role| {
        (folders.iter()).any(|f| f.role == Some(role) && ids.contains(&f.id))
    };
    let sent = |ids: &[FolderId]| is(ids, FolderRole::Sent) && !is(ids, FolderRole::Drafts);
    let trash = |ids: &[FolderId]| is(ids, FolderRole::Trash) && !is(ids, FolderRole::Drafts);
    if let Some((_, ids)) = store.message_state(account, location)? {
        return Ok(if sent(&ids) || trash(&ids) {
            Place::Taken { sent: sent(&ids) }
        } else {
            Place::Kept
        });
    }
    let ours = DraftMirror::message_id_of(key);
    if (store.draft_headers(Some(account), u32::MAX)?.iter())
        .any(|d| d.message_id.as_deref() == Some(ours.as_str()))
    {
        return Ok(Place::Elsewhere);
    }
    // A mail that was sent is new in Sent. One that was moved has the time of its words, which can
    // wait for their upload.
    let first = written.min(uploaded) - DAY;
    let since = |query: Query| query.and(Term::Account(account)).and(Term::After(first));
    let searches = [
        since(Query::default().and(Term::In(FolderRef::Role(FolderRole::Sent)))),
        since(Query::default().and(Term::Before(uploaded + DAY))),
    ];
    for query in searches {
        let page = Page {
            before: None,
            limit: SEARCHED,
        };
        for row in store.threads(&query, page)? {
            for (meta, _) in store.thread(row.id)? {
                if meta.account != account || meta.message_id.as_deref() != Some(ours.as_str()) {
                    continue;
                }
                if sent(&meta.folders) {
                    return Ok(Place::Missing { sent: true });
                }
                if !trash(&meta.folders) {
                    return Ok(Place::Elsewhere);
                }
            }
        }
    }
    Ok(Place::Missing { sent: false })
}

/// Marks the draft `key` as lost if its copy is still the one at `location`. Gives its Outbox
/// Message when a send stopped, `None` when the draft changed in between.
fn mark(
    queue: &mut Queue,
    account: AccountId,
    key: &str,
    location: &str,
    sent: bool,
) -> Result<Option<Option<OutboxId>>> {
    let tx = queue.conn.transaction().db()?;
    let row: Option<(i64, Option<i64>, bool)> = tx
        .query_row(
            // The mail in Sent can be of an earlier copy, once one was lost.
            "SELECT d.revision, d.outbox, m.location_revision IS d.revision AND m.attempted != ?
             FROM draft_mirrors m
             JOIN local_drafts d ON d.key = m.key AND d.account = m.account
             WHERE m.account = ? AND m.key = ? AND m.location = ? AND NOT m.deleted",
            params![LOST, account.0, key, location],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .optional()
        .db()?;
    let Some((revision, outbox, same)) = row else {
        return Ok(None);
    };
    tx.execute(
        "UPDATE draft_mirrors SET attempted = ?, location = NULL, location_revision = NULL
         WHERE account = ? AND key = ?",
        params![LOST, account.0, key],
    )
    .db()?;
    let mut stopped = None;
    if let Some(id) = outbox {
        stopped = tx
            .query_row(
                "UPDATE outbox SET state = 'failed', error = ?, held_ms = NULL
                 WHERE id = ? AND state = 'queued' RETURNING id",
                params![WHY, id],
                |r| r.get(0).map(OutboxId),
            )
            .optional()
            .db()?;
    } else if sent && same {
        // With this revision and not a later one: an edit on its way to the store stays.
        stop_mirror(&tx, account.0, key, revision)?;
        tx.execute("DELETE FROM local_drafts WHERE key = ?", [key])
            .db()?;
    }
    tx.commit().db()?;
    Ok(Some(stopped))
}

impl Queue {
    /// Before an upload that replaces the copy: when its answer gets lost, the copy can have a
    /// new place, and only its signature or a sync can tell.
    pub(crate) fn replacing(&self, account: AccountId, key: &str, now: i64) -> Result<()> {
        self.conn
            .execute(
                "UPDATE draft_mirrors SET location_revision = NULL, uploaded_at = ?
                 WHERE account = ? AND key = ? AND location IS NOT NULL",
                params![now, account.0, key],
            )
            .db()?;
        Ok(())
    }

    /// The place of the draft's server copy, when only another app can have changed it. Not of a
    /// large draft: the server is asked for the whole copy, so its loss shows at the next sync.
    fn sure_copy(&self, account: AccountId, key: &str) -> Result<Option<String>> {
        self.conn
            .query_row(
                "SELECT location FROM draft_mirrors WHERE account = ? AND key = ? AND NOT deleted
                 AND location IS NOT NULL AND location_revision IS NOT NULL
                 AND uploaded_bytes <= ?",
                params![account.0, key, LARGE_DRAFT],
                |r| r.get(0),
            )
            .optional()
            .db()
    }

    /// The drafts that the Outbox sends now (`now` in ms).
    fn drafts_leaving(&self, account: AccountId, now: i64) -> Result<Vec<String>> {
        self.conn
            .prepare_cached(
                "SELECT d.key FROM outbox o JOIN local_drafts d ON d.outbox = o.id
                 WHERE o.account = ? AND o.state = 'queued' AND o.held_ms IS NULL
                     AND o.send_at <= ?",
            )
            .db()?
            .query_map(params![account.0, now], |r| r.get(0))
            .db()?
            .collect::<rusqlite::Result<_>>()
            .db()
    }

    /// The send and the upload of the draft wait for a sync. A restart ends the wait
    /// ([`Queue::open`]), and the next try asks again.
    fn hold_draft(&self, account: AccountId, key: &str, now: i64) -> Result<()> {
        self.conn
            .execute(
                "UPDATE outbox SET held_ms = 0 WHERE state = 'queued'
                 AND id = (SELECT outbox FROM local_drafts WHERE key = ?)",
                [key],
            )
            .db()?;
        self.conn
            .execute(
                "UPDATE draft_mirrors SET due = ? WHERE account = ? AND key = ?",
                params![now / 1000 + RETRY, account.0, key],
            )
            .db()?;
        Ok(())
    }

    /// Ends [`Queue::hold_draft`] of a draft that is not lost: its copy has another place.
    fn release_draft(&self, account: AccountId, key: &str, now: i64) -> Result<()> {
        self.conn
            .execute(
                "UPDATE outbox SET held_ms = NULL, send_at = ? WHERE state = 'queued'
                 AND held_ms = 0 AND id = (SELECT outbox FROM local_drafts WHERE key = ?)",
                params![now, key],
            )
            .db()?;
        self.conn
            .execute(
                "UPDATE draft_mirrors SET due = 0, location_revision = NULL
                 WHERE account = ? AND key = ?",
                params![account.0, key],
            )
            .db()?;
        Ok(())
    }
}

impl Worker {
    fn doubts(&self) -> std::sync::MutexGuard<'_, std::collections::HashMap<String, i64>> {
        self.doubted.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Asks the server for the draft's copy. True when it is not there: the draft then waits for
    /// a sync, which this starts.
    pub(crate) async fn copy_in_doubt(&self, key: &str) -> Result<bool> {
        let account = self.account;
        let lookup = key.to_owned();
        let copy = self
            .db
            .call(move |s| s.queue.sure_copy(account, &lookup))
            .await?;
        let Some(location) = copy else {
            return Ok(false);
        };
        match self.source.body(&location).await {
            Err(Error::NotFound(_)) => {}
            Err(e) => return Err(e),
            Ok(_) => return Ok(false),
        }
        let now = self.clock.now_ms();
        let held = key.to_owned();
        self.db
            .call(move |s| s.queue.hold_draft(account, &held, now))
            .await?;
        self.doubts().insert(key.to_owned(), now);
        self.signals.wake.notify_one();
        Ok(true)
    }

    /// Before the Outbox sends: a draft whose copy is not on the server any more does not leave
    /// yet. A server that does not answer stops no send.
    pub(crate) async fn check_leaving(&self) -> Result<()> {
        let (account, now) = (self.account, self.clock.now_ms());
        let leaving = self
            .db
            .call(move |s| s.queue.drafts_leaving(account, now))
            .await?;
        for key in leaving {
            if let Err(e) = self.copy_in_doubt(&key).await {
                log::info!("account {}: the copy of a draft to send: {e}", account.0);
            }
        }
        Ok(())
    }

    /// After a whole sync that began at `started` (ms): finds the drafts whose server copy is
    /// lost, and lets the ones go on that waited for it.
    pub(crate) async fn settle_copies(&self, started: i64) -> Result<()> {
        let account = self.account;
        let places = self
            .db
            .call(move |s| {
                let State { store, queue } = s;
                let rows: Vec<(String, String, (i64, i64))> = queue
                    .conn
                    // A copy that went up after the sync began can be missing in it.
                    .prepare_cached(
                        "SELECT m.key, m.location, d.updated, m.uploaded_at FROM draft_mirrors m
                         JOIN local_drafts d ON d.key = m.key AND d.account = m.account
                         WHERE m.account = ? AND NOT m.deleted AND m.location IS NOT NULL
                             AND m.uploaded_at < ?",
                    )
                    .db()?
                    .query_map(params![account.0, started / 1000], |r| {
                        Ok((r.get(0)?, r.get(1)?, (r.get(2)?, r.get(3)?)))
                    })
                    .db()?
                    .collect::<rusqlite::Result<_>>()
                    .db()?;
                rows.into_iter()
                    .map(|(key, location, times)| {
                        let place = place(store.as_ref(), account, &key, &location, times)?;
                        Ok((key, location, place))
                    })
                    .collect::<Result<Vec<_>>>()
            })
            .await?;
        let mut undecided = Vec::new();
        for (key, location, place) in places {
            let sent = match place {
                Place::Kept => continue,
                Place::Elsewhere => {
                    let now = self.clock.now_ms();
                    self.db
                        .call(move |s| s.queue.release_draft(account, &key, now))
                        .await?;
                    continue;
                }
                Place::Missing { sent } => match self.is_gone(&location).await {
                    Ok(true) => sent,
                    Ok(false) => continue,
                    Err(e) => {
                        log::info!("account {}: the copy of a draft: {e}", account.0);
                        undecided.push(key);
                        continue;
                    }
                },
                Place::Taken { sent } => sent,
            };
            let marked = self
                .db
                .call(move |s| mark(&mut s.queue, account, &key, &location, sent))
                .await?;
            let Some(stopped) = marked else { continue };
            log::info!(
                "account {}: the server's copy of a draft is gone",
                account.0
            );
            self.emit(Event::DraftsChanged { account });
            if let Some(id) = stopped {
                self.send_failed(id, &Error::Invalid(WHY.into()), false);
                self.outbox_event(id, OutboxState::Failed(WHY.into()));
            }
        }
        let decided: Vec<String> = {
            let mut doubts = self.doubts();
            (doubts.extract_if(|key, at| *at <= started && !undecided.contains(key)))
                .map(|(key, _)| key)
                .collect()
        };
        if decided.is_empty() {
            return Ok(());
        }
        let now = self.clock.now_ms();
        self.db
            .call(move |s| {
                (decided.iter()).try_for_each(|key| s.queue.release_draft(account, key, now))
            })
            .await?;
        self.signals.kick();
        Ok(())
    }

    /// Whether the server says that no message is at `location`. IMAP says so for a folder that
    /// it does not open, too: Drafts must open.
    async fn is_gone(&self, location: &str) -> Result<bool> {
        let account = self.account;
        let drafts = self
            .db
            .call(move |s| {
                Ok((s.store.folders(account)?.into_iter())
                    .find(|f| f.role == Some(FolderRole::Drafts)))
            })
            .await?;
        if let Some(drafts) = drafts {
            self.source.folder_page(&drafts.remote_id, None, 1).await?;
        }
        match self.source.body(location).await {
            Ok(_) => Ok(false),
            Err(Error::NotFound(_)) => Ok(true),
            Err(e) => Err(e),
        }
    }
}
